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
      port = mkOption {
        type = types.port;
        description = "Port Number";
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
          MD5-hashed password for Bazarr web UI login (`auth.type = "basic"` or `"form"`).
          Nixflix does not hash this value; supply the MD5 hex digest directly (without a trailing newline).

          You can generate a hash with:

          ```bash
          printf '%s' 'plain-text-password-here' | md5sum | cut -d' ' -f1
          ```
        '';
      };
    };
  };
  secretRefs = secrets.collectSecretRefsRec [ ] cfg.settings;
  needsStartWrapper = secretRefs != [ ];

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

    bindAddress = network.mkBindAddressOption "Address Bazarr listens on.";

    connectionAddress = network.mkConnectionAddressOption cfg.bindAddress;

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
        ExecStart =
          if needsStartWrapper then
            pkgs.writeShellScript "bazarr-start" ''
              set -euo pipefail
              ${concatStrings secretEnvVars}
              exec ${getExe cfg.package} ${
                cli.toCommandLineShellGNU { } {
                  config = cfg.dataDir;
                  no-update = true;
                }
              }
            ''
          else
            "${getExe cfg.package} ${
              cli.toCommandLineShellGNU { } {
                config = cfg.dataDir;
                no-update = true;
              }
            }";
        Restart = "on-failure";
        KillSignal = "SIGINT";
        SuccessExitStatus = "0 156";
      }
      // optionalAttrs needsStartWrapper {
        LoadCredential = map (ref: "${toCredName ref.path}:${ref.file}") secretRefs;
      };

      environment = mkBazarrSettingsEnvVars cfg.settings // {
        "DYNACONF_general__ip" = "@json ${toJSON cfg.bindAddress}";
      };
    };
  };
}
