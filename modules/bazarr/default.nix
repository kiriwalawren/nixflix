{
  config,
  pkgs,
  lib,
  ...
}:

with lib;
let
  secrets = import ../../lib/secrets { inherit lib; };
  network = import ../../lib/network.nix {
    inherit lib config;
    app = "bazarr";
    name = "Bazarr";
  };
  cfg = config.nixflix.bazarr;
  ready = import ../../lib/readyTargets.nix { app = "bazarr"; };
  isSecretRef = x: x != null && secrets.isSecretRef x;
  toEnvVarName = path: "DYNACONF_${toCredName path}";
  toCredName = path: concatMapStringsSep "__" toString path;
  mkBazarrSettingsEnvVars =
    settings:
    pipe settings [
      (mapAttrsRecursiveCond (value: !(isSecretRef value)) (
        path: value:
        # skips secrets or list containing secrets
        optionalAttrs (secrets.collectSecretRefsRec [ ] value == [ ]) {
          name = toEnvVarName path;
          value = "@json ${toJSON value}";
        }
      ))
      (collect (x: isString x.name or false && isString x.value or false))
      listToAttrs
    ];
  settingsOptions = {
    general = {
      ip = network.mkBindAddressOption "Bind address for Bazarr Web UI.";
      port = mkOption {
        type = types.port;
        description = "Port Number";
        default = 6767;
      };
    };
    auth = {
      type = mkOption {
        type = types.nullOr (
          types.enum [
            "basic"
            "form"
            "oidc"
          ]
        );
        default = null;
        description = ''
          How Bazarr's web UI asks users to log in:

          - `null`: no login. Anyone who can reach the web UI can use it, and
            the page also gives them the API key.
          - `"basic"`: HTTP basic authentication (the browser's login prompt).
          - `"form"`: Bazarr's own login page.
          - `"oidc"`: single sign-on through an OpenID Connect provider,
            configured with the `auth.oidc_*` settings.

          `"basic"` and `"form"` need `auth.username` and `auth.password`.
          Bazarr only enforces this when settings are saved in its web UI, not
          at startup, so without them nobody can log in.

          The API always requires `auth.apikey`, whatever this is set to.
        '';
      };
      apikey = secrets.mkSecretOption {
        default = null;
        description = ''
          API key for Bazarr. Can be created by running:

          ```bash
          openssl rand -hex 16
          ```
        '';
      };
      username = secrets.mkSecretOption {
        default = null;
        nullable = true;
        description = "Username for Bazarr";
      };
      password = secrets.mkSecretOption {
        default = null;
        nullable = true;
        description = ''
          Password hash for Bazarr web UI login.
          Nixflix does not hash this value; supply a salted PBKDF2 hash in the
          format Bazarr stores (`pbkdf2:sha256:600000$<salt>$<hash>`).

          You can generate a hash with:
          ```bash
          nix run nixpkgs#python3 -- -c 'import getpass, hashlib, secrets; pw = getpass.getpass().encode(); salt = secrets.token_hex(8); print("pbkdf2:sha256:600000$" + salt + "$" + hashlib.pbkdf2_hmac("sha256", pw, salt.encode(), 600000).hex())'
          ```

          Or set the password once in Bazarr's web UI and copy `auth.password`
          from `config.yaml`.
        '';
      };
    };
  };
  secretRefs = secrets.collectSecretRefsRec [ ] cfg.settings;
  needsStartWrapper = secretRefs != [ ];

  # Bazarr resets settings that fail validation to their defaults and only
  # logs it, so the start script runs this first to fail on a bad Nix value.
  # It is Bazarr's own wrapper running check-settings.py instead of bazarr.py,
  # so it gets the same Python, PYTHONPATH and PATH (ffmpeg, unrar).
  checkSettings = pkgs.runCommand "bazarr-check-settings" { } ''
    install -Dm755 ${getExe cfg.package} $out/bin/bazarr-check-settings
    substituteInPlace $out/bin/bazarr-check-settings \
      --replace-fail ${cfg.package}/lib/bazarr/bazarr.py \
        "${./check-settings.py} ${cfg.package}/lib/bazarr"
  '';

  # path of setting up to its first index
  envPathOf = path: take (lists.findFirstIndex isInt (length path) path) path;

  mkSecretEnvVar =
    refs:
    let
      envPath = envPathOf (head refs).path;
      template = secrets.stripSecretRefs (getAttrFromPath envPath cfg.settings);
      rawfile = ref: ''--rawfile ${toCredName ref.path} "$CREDENTIALS_DIRECTORY/${toCredName ref.path}"'';
      fill =
        ref:
        ''setpath(${toJSON (drop (length envPath) ref.path)}; $ARGS.named[${toJSON (toCredName ref.path)}] | sub("\n+$"; ""))'';
    in
    ''
      ${toEnvVarName envPath}="@json $(${getExe pkgs.jq} --compact-output \
        ${concatMapStringsSep " " rawfile refs} \
        ${escapeShellArg (concatMapStringsSep " | " fill refs)} \
        <<<${escapeShellArg (toJSON template)})"
      export ${toEnvVarName envPath}
    '';

  secretEnvVars = map mkSecretEnvVar (
    attrValues (groupBy (ref: toCredName (envPathOf ref.path)) secretRefs)
  );
in
{
  options.nixflix.bazarr = {
    enable = mkEnableOption "Bazarr";
    package = mkPackageOption pkgs "bazarr" { };

    user = mkOption {
      type = types.str;
      default = "bazarr";
      description = "User under which Bazarr runs.";
    };

    group = mkOption {
      type = types.str;
      default = "media";
      description = "Group under which Bazarr runs.";
    };

    dataDir = mkOption {
      type = types.path;
      default = "${config.nixflix.stateDir}/bazarr";
      defaultText = literalExpression ''"''${nixflix.stateDir}/bazarr"'';
      description = "Directory containing Bazarr state.";
    };

    connectionAddress = network.mkConnectionAddressOption cfg.settings.general.ip;

    settings = mkOption {
      type = types.submodule {
        freeformType = (pkgs.formats.yaml { }).type;
        options = settingsOptions;
      };
      description = ''
        See https://github.com/morpheus65535/bazarr/blob/master/bazarr/app/config.py
      '';
      default = { };
    };
  };

  config = mkIf (config.nixflix.enable && cfg.enable) {
    users.users.${cfg.user} = {
      inherit (cfg) group;
      isSystemUser = true;
      home = cfg.dataDir;
    }
    // optionalAttrs (config.nixflix.globals.uids ? ${cfg.user}) {
      uid = mkForce config.nixflix.globals.uids.${cfg.user};
    };
    users.groups.${cfg.group} = optionalAttrs (config.nixflix.globals.gids ? ${cfg.group}) {
      gid = mkForce config.nixflix.globals.gids.${cfg.group};
    };

    systemd.tmpfiles.settings."10-bazarr" = {
      "${cfg.dataDir}".d = {
        inherit (cfg) user group;
        mode = "0700";
      };
    };

    systemd.targets = ready.mkTargets "Bazarr";

    systemd.services.bazarr = {
      enable = true;
      after = [
        "network.target"
        "nixflix-setup-dirs.service"
      ]
      ++ config.nixflix.serviceDependencies;
      requires = [ "nixflix-setup-dirs.service" ] ++ config.nixflix.serviceDependencies;
      wantedBy = [ "multi-user.target" ];

      serviceConfig = {
        Type = "simple";
        User = cfg.user;
        Group = cfg.group;
        ExecStart = pkgs.writeShellScript "bazarr-start" ''
          set -euo pipefail
          ${concatStrings secretEnvVars}
          ${checkSettings}/bin/bazarr-check-settings
          exec ${getExe cfg.package} ${
            cli.toCommandLineShellGNU { } {
              config = cfg.dataDir;
              no-update = true;
            }
          }
        '';
        ExecStartPost = import ../../lib/mkWaitForApi.nix { inherit pkgs; } {
          app = "bazarr";
          name = "Bazarr";
          url = "http://${cfg.connectionAddress}:${toString cfg.settings.general.port}${
            removeSuffix "/" (cfg.settings.general.base_url or "")
          }/api/system/ping";
        };
        TimeoutStartSec = 180;
        Restart = "on-failure";
        KillSignal = "SIGINT";
        SuccessExitStatus = "0 156";

        # Hardening
        CapabilityBoundingSet = "";
        LockPersonality = true;
        NoNewPrivileges = true;
        PrivateDevices = true;
        PrivateIPC = true;
        PrivateTmp = "disconnected";
        PrivateUsers = true;
        ProcSubset = "pid";
        ProtectClock = true;
        ProtectControlGroups = "strict";
        ProtectHome = true;
        ProtectHostname = true;
        ProtectKernelLogs = true;
        ProtectKernelModules = true;
        ProtectKernelTunables = true;
        ProtectProc = "invisible";
        ProtectSystem = "full";
        RemoveIPC = true;
        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
          "AF_UNIX"
        ];
        RestrictNamespaces = true;
        RestrictRealtime = true;
        RestrictSUIDSGID = true;
        SystemCallArchitectures = "native";
        SystemCallErrorNumber = "EPERM";
        SystemCallFilter = [
          "@system-service"
          "~@privileged"
          "~@resources"
        ];
      }
      // optionalAttrs needsStartWrapper {
        LoadCredential = map (ref: "${toCredName ref.path}:${ref.file}") secretRefs;
      };

      environment = mkBazarrSettingsEnvVars cfg.settings;
      unitConfig.RequiresMountsFor = [ cfg.dataDir ];
    };
  };
}
