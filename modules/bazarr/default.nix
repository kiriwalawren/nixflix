{
  config,
  pkgs,
  lib,
  ...
}:

with lib;
let
  secrets = import ../../lib/secrets { inherit lib; };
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
  secretRefs = secrets.collectSecretRefsRec [ ] finalSettings;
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
      template = secrets.stripSecretRefs (getAttrFromPath envPath finalSettings);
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

  languageMappings = import ./languageMappingType.nix { inherit lib; };
  finalSettings = recursiveUpdate cfg.settings {
    general.language_equals = languageMappings.toSetting cfg.settings.general.language_equals;
  };
in
{
  imports = [
    ./options.nix
    ./languages
    ./notificationProviders.nix
  ];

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
          url = "http://${cfg.connectionAddress}:${toString finalSettings.general.port}${
            removeSuffix "/" (finalSettings.general.base_url or "")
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

      environment = mkBazarrSettingsEnvVars finalSettings;
      unitConfig.RequiresMountsFor = [ cfg.dataDir ];
    };
  };
}
