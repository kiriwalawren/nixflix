{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  secrets = import ../../lib/secrets { inherit lib; };
  inherit (import ../../lib/mkVirtualHosts.nix { inherit lib config; }) mkVirtualHost;
  cfg = config.nixflix.seerr;
  hostname = "${cfg.subdomain}.${config.nixflix.reverseProxy.domain}";
  pgCfg = config.nixflix.postgres;
  isLocalDb = pgCfg.host == null;
  dbPassword = if pgCfg.enable && !isLocalDb then cfg.postgres.password else null;
  needsEnvFile = cfg.apiKey != null || dbPassword != null;
  psqlConnArgs =
    if isLocalDb then
      "-h /run/postgresql"
    else
      "-h ${escapeShellArg pgCfg.host} -p ${toString pgCfg.port} -U ${escapeShellArg cfg.user}";
  waitForApiScript = pkgs.writeShellScript "seerr-wait-for-api" ''
    echo "Waiting for Seerr's API..."
    for _ in {1..240}; do
      if ${pkgs.curl}/bin/curl -sf --max-time 10 -o /dev/null "http://${cfg.connectionAddress}:${toString cfg.port}/api/v1/settings/public"; then
        exit 0
      fi
      sleep 1
    done
    echo "Timeout waiting for Seerr's API" >&2
    exit 1
  '';
in
{
  imports = [
    ./jellyfin
    ./librarySyncService.nix
    ./network
    ./options.nix
    ./radarr
    ./setupService.nix
    ./sonarr
    ./users
  ];

  config = mkIf (config.nixflix.enable && cfg.enable) (mkMerge [
    (mkVirtualHost {
      inherit hostname;
      inherit (cfg.reverseProxy) expose;
      inherit (cfg) port;
      upstreamHost = cfg.connectionAddress;
      themeParkService = "overseerr";
      overwriteForwardedFor = true;
    })
    {
      assertions =
        let
          radarrDefaults = filter (r: r.isDefault) (attrValues cfg.radarr);
          radarrDefaultCount = length radarrDefaults;
          radarrDefault4k = filter (r: r.is4k) radarrDefaults;
          radarrDefaultNon4k = filter (r: !r.is4k) radarrDefaults;

          sonarrDefaults = filter (s: s.isDefault) (attrValues cfg.sonarr);
          sonarrDefaultCount = length sonarrDefaults;
          sonarrDefault4k = filter (s: s.is4k) sonarrDefaults;
          sonarrDefaultNon4k = filter (s: !s.is4k) sonarrDefaults;
        in
        [
          {
            assertion = (pgCfg.enable && !isLocalDb) -> cfg.postgres.password != null;
            message = "`nixflix.postgres.host` is set, so Seerr needs a database password. Set `nixflix.seerr.postgres.password`.";
          }
          {
            assertion = versionAtLeast cfg.package.version "3.5.0";
            message = "nixflix.seerr requires Seerr 3.5.0 or newer, but the Seerr package in use is ${cfg.package.version}. `nixflix.seerr.package` defaults to `pkgs.seerr` from your own nixpkgs rather than the nixpkgs nixflix pins. Update your nixpkgs, or set `nixflix.seerr.package` to a 3.5.0+ build.";
          }
          {
            assertion = cfg.jellyfin.adminUsername != null && cfg.jellyfin.adminPassword != null;
            message = "Seerr requires Jellyfin admin credentials. Either enable `nixflix.jellyfin` with an admin user, or set `nixflix.seerr.jellyfin.adminUsername` and `nixflix.seerr.jellyfin.adminPassword`.";
          }
          {
            assertion = cfg.settings.network.proxy.enabled -> cfg.settings.network.proxy.hostname != "";
            message = "`nixflix.seerr.settings.network.proxy.enabled` is true, but no proxy server is set. Set `nixflix.seerr.settings.network.proxy.hostname`.";
          }
          {
            assertion = radarrDefaultCount <= 2;
            message = "Cannot have more than 2 default Radarr instances in seerr.radarr. Found ${toString radarrDefaultCount} instances with isDefault = true.";
          }
          {
            assertion =
              radarrDefaultCount != 2 || (length radarrDefault4k == 1 && length radarrDefaultNon4k == 1);
            message = "When there are 2 default Radarr instances, one must be 4K (is4k = true) and one must be non-4K (is4k = false).";
          }
          {
            assertion = sonarrDefaultCount <= 2;
            message = "Cannot have more than 2 default Sonarr instances in seerr.sonarr. Found ${toString sonarrDefaultCount} instances with isDefault = true.";
          }
          {
            assertion =
              sonarrDefaultCount != 2 || (length sonarrDefault4k == 1 && length sonarrDefaultNon4k == 1);
            message = "When there are 2 default Sonarr instances, one must be 4K (is4k = true) and one must be non-4K (is4k = false).";
          }
          {
            assertion =
              (cfg.vpn.enable && config.nixflix.jellyfin.enable) -> config.nixflix.jellyfin.vpn.enable;
            message = "Seerr is VPN-confined but Jellyfin is not. Services inside the VPN namespace cannot reach services outside it. Set `nixflix.jellyfin.vpn.enable = true` or disable VPN for Seerr.";
          }
          {
            assertion = (cfg.vpn.enable && config.nixflix.radarr.enable) -> config.nixflix.radarr.vpn.enable;
            message = "Seerr is VPN-confined but Radarr is not. Services inside the VPN namespace cannot reach services outside it. Set `nixflix.radarr.vpn.enable = true` or disable VPN for Seerr.";
          }
          {
            assertion =
              (cfg.vpn.enable && config.nixflix.radarr-anime.enable) -> config.nixflix.radarr-anime.vpn.enable;
            message = "Seerr is VPN-confined but Radarr Anime is not. Services inside the VPN namespace cannot reach services outside it. Set `nixflix.radarr-anime.vpn.enable = true` or disable VPN for Seerr.";
          }
          {
            assertion = (cfg.vpn.enable && config.nixflix.sonarr.enable) -> config.nixflix.sonarr.vpn.enable;
            message = "Seerr is VPN-confined but Sonarr is not. Services inside the VPN namespace cannot reach services outside it. Set `nixflix.sonarr.vpn.enable = true` or disable VPN for Seerr.";
          }
          {
            assertion =
              (cfg.vpn.enable && config.nixflix.sonarr-anime.enable) -> config.nixflix.sonarr-anime.vpn.enable;
            message = "Seerr is VPN-confined but Sonarr Anime is not. Services inside the VPN namespace cannot reach services outside it. Set `nixflix.sonarr-anime.vpn.enable = true` or disable VPN for Seerr.";
          }
        ];

      users = {
        groups.${cfg.group} = {
          gid = mkForce config.nixflix.globals.gids.seerr;
        };

        users.${cfg.user} = {
          inherit (cfg) group;
          home = cfg.dataDir;
          isSystemUser = true;
        }
        // optionalAttrs (config.nixflix.globals.uids ? ${cfg.user}) {
          uid = mkForce config.nixflix.globals.uids.${cfg.user};
        };
      };

      systemd.tmpfiles.settings."10-seerr" = {
        "/run/seerr".d = {
          mode = "0755";
          inherit (cfg) user group;
        };
        # 0700: config/settings.json holds the Jellyfin and *arr API keys.
        ${cfg.dataDir}.d = {
          mode = "0700";
          inherit (cfg) user group;
        };
      };

      services.postgresql = mkIf (pgCfg.enable && isLocalDb) {
        ensureDatabases = [ cfg.user ];
        ensureUsers = [
          {
            name = cfg.user;
            ensureDBOwnership = true;
          }
        ];
      };

      systemd.services = {
        seerr-env = mkIf needsEnvFile {
          description = "Setup Seerr environment file";
          wantedBy = [ "seerr.service" ];
          before = [ "seerr.service" ];

          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
          };

          script = ''
            mkdir -p /run/seerr
            rm -f /run/seerr/env
            umask 077
            : > /run/seerr/env
            ${optionalString (cfg.apiKey != null) ''
              echo "API_KEY=${secrets.toShellValue cfg.apiKey}" >> /run/seerr/env
            ''}
            ${optionalString (dbPassword != null) ''
              echo "DB_PASS=${secrets.toShellValue dbPassword}" >> /run/seerr/env
            ''}
            chown ${cfg.user}:${cfg.group} /run/seerr/env
            chmod 0400 /run/seerr/env
          '';
        };

        seerr-wait-for-db = mkIf config.nixflix.postgres.enable {
          description = "Wait for Seerr PostgreSQL database to be ready";
          after =
            if isLocalDb then
              [
                "postgresql.service"
                "postgresql-setup.service"
              ]
            else
              [
                "network-online.target"
                "seerr-env.service"
              ];
          wants = optional (!isLocalDb) "network-online.target";
          requires = optional (!isLocalDb) "seerr-env.service";
          before = [ "postgresql-ready.target" ];
          requiredBy = [ "postgresql-ready.target" ];

          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            TimeoutStartSec = "5min";
            User = cfg.user;
            Group = cfg.group;
          }
          // optionalAttrs (!isLocalDb) { EnvironmentFile = "/run/seerr/env"; };

          script = ''
            ${optionalString (!isLocalDb) ''export PGPASSWORD="$DB_PASS"''}
            while true; do
              if ${pkgs.postgresql}/bin/psql ${psqlConnArgs} -d ${escapeShellArg cfg.user} -c "SELECT 1" > /dev/null 2>&1; then
                echo "Seerr PostgreSQL database is ready"
                exit 0
              fi
              echo "Waiting for PostgreSQL role seerr..."
              sleep 1
            done
          '';
        };

        seerr = {
          description = "Seerr media request manager";

          after = [
            "network-online.target"
            "nixflix-setup-dirs.service"
          ]
          ++ optional needsEnvFile "seerr-env.service"
          ++ optional config.nixflix.jellyfin.enable "jellyfin-setup-wizard.service"
          ++ optional config.nixflix.jellyfin.enable "jellyfin-plugins.service"
          ++ optional config.nixflix.postgres.enable "postgresql-ready.target"
          ++ optional config.nixflix.recyclarr.enable "recyclarr.service"
          ++ optional (
            config.nixflix.recyclarr.enable && config.nixflix.recyclarr.cleanupUnmanagedProfiles.enable
          ) "recyclarr-cleanup-profiles.service";

          wants = [ "network-online.target" ] ++ optional config.nixflix.recyclarr.enable "recyclarr.service";

          requires = [
            "nixflix-setup-dirs.service"
          ]
          ++ optional config.nixflix.jellyfin.enable "jellyfin-setup-wizard.service"
          ++ optional config.nixflix.jellyfin.enable "jellyfin-plugins.service"
          ++ optional needsEnvFile "seerr-env.service"
          ++ optional config.nixflix.postgres.enable "postgresql-ready.target"
          ++ optional (
            config.nixflix.recyclarr.enable && config.nixflix.recyclarr.cleanupUnmanagedProfiles.enable
          ) "recyclarr-cleanup-profiles.service";

          wantedBy = [ "multi-user.target" ];

          environment = {
            HOST = cfg.bindAddress;
            PORT = toString cfg.port;
            CONFIG_DIRECTORY = cfg.dataDir;
          }
          // optionalAttrs config.nixflix.postgres.enable { DB_TYPE = "postgres"; }
          // optionalAttrs (config.nixflix.postgres.enable && isLocalDb) {
            DB_SOCKET_PATH = "/run/postgresql";
          }
          // optionalAttrs (config.nixflix.postgres.enable && !isLocalDb) {
            DB_HOST = pgCfg.host;
            DB_PORT = toString pgCfg.port;
          }
          // optionalAttrs config.nixflix.postgres.enable {
            DB_USER = cfg.user;
            DB_NAME = cfg.user;
            DB_LOG_QUERIES = "false";
          };

          serviceConfig = {
            Type = "simple";
            User = cfg.user;
            Group = cfg.group;
            WorkingDirectory = cfg.dataDir;
            Restart = "on-failure";
            TimeoutStartSec = 300;

            ExecStart = "${getExe cfg.package}";
            ExecStartPost = waitForApiScript;

            # Security hardening
            NoNewPrivileges = true;
            PrivateTmp = true;
            PrivateDevices = true;
            ProtectSystem = "strict";
            ProtectHome = true;
            ReadWritePaths = cfg.dataDir;
            RestrictAddressFamilies = [
              "AF_UNIX"
              "AF_INET"
              "AF_INET6"
            ];
            LockPersonality = true;
            ProtectControlGroups = true;
            ProtectKernelLogs = true;
            ProtectKernelModules = true;
            ProtectKernelTunables = true;
            RestrictNamespaces = true;
            RestrictRealtime = true;
            RestrictSUIDSGID = true;
            SystemCallArchitectures = "native";
            SystemCallFilter = [
              "~@clock"
              "~@debug"
              "~@module"
              "~@mount"
              "~@reboot"
              "~@swap"
              "~@privileged"
              "~@resources"
            ];
          }
          // optionalAttrs needsEnvFile { EnvironmentFile = "/run/seerr/env"; };
        };
      };

      networking.firewall = mkIf cfg.openFirewall { allowedTCPPorts = [ cfg.port ]; };

    }
    (mkIf (config.nixflix.vpn.enable && cfg.vpn.enable) {
      systemd.services.seerr.vpnConfinement = {
        enable = true;
        vpnNamespace = cfg.vpn.namespace;
      };
      vpnNamespaces.${cfg.vpn.namespace}.portMappings = [
        {
          from = cfg.port;
          to = cfg.port;
          protocol = "tcp";
        }
      ];
    })
  ]);
}
