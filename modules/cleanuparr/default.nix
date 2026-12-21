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
  network = import ../../lib/network.nix {
    inherit lib config;
    app = "cleanuparr";
    name = "Cleanuparr";
  };
  ready = import ../../lib/readyTargets.nix {
    app = "cleanuparr";
    inherit (config.nixflix) serviceDependencies;
  };
  cfg = config.nixflix.cleanuparr;
  hostname = "${cfg.subdomain}.${config.nixflix.reverseProxy.domain}";
  pgCfg = config.nixflix.postgres;
  isLocalDb = pgCfg.host == null;
  apiKeyIsSecretRef = secrets.isSecretRef cfg.apiKey;
  dbPassword = if pgCfg.enable && !isLocalDb then cfg.postgres.password else null;

  reaches = [
    "lidarr"
    "radarr"
    "radarr-anime"
    "sonarr"
    "sonarr-anime"
    "torrentClients.qbittorrent"
    "usenetClients.sabnzbd"
  ];
in
{
  imports = [
    ./account.nix
    ./arrs.nix
    ./blacklistSync.nix
    ./downloadCleaner.nix
    ./downloadClients.nix
    ./general.nix
    ./malwareBlocker.nix
    ./queueCleaner.nix
    ./seeker.nix
  ];

  options.nixflix.cleanuparr = {
    enable = mkEnableOption "Cleanuparr, which removes stalled, failed and unwanted downloads";

    package = mkPackageOption pkgs "cleanuparr" { };

    username = secrets.mkSecretOption {
      default = "admin";
      description = ''
        Username of Cleanuparr's account. Nixflix creates the account when Cleanuparr has none.

        Cleanuparr has a single account, which Nixflix never changes or deletes once it exists. To change
        the username or password later, change it in Cleanuparr's UI.
      '';
    };

    password = secrets.mkSecretOption {
      description = "Password of Cleanuparr's account, at least 8 characters. See `nixflix.cleanuparr.username`.";
    };

    apiKey = secrets.mkSecretOption {
      description = ''
        API key of Cleanuparr, which Nixflix uses to apply the settings. It must be 64 hexadecimal
        characters, for example from `openssl rand -hex 32`.
      '';
    };

    postgres.password = secrets.mkSecretOption {
      nullable = true;
      default = null;
      description = ''
        Password Cleanuparr uses to connect to the external PostgreSQL server set in
        `nixflix.postgres.host`. Required when that option is set, ignored for
        the local server. Cleanuparr connects as the role `nixflix.cleanuparr.user` to a
        database of the same name, which must already exist (see
        `nixflix.postgres.host`).
      '';
    };

    user = mkOption {
      type = types.str;
      default = "cleanuparr";
      description = "User under which Cleanuparr runs.";
    };

    group = mkOption {
      type = types.str;
      default = "media";
      description = ''
        Group under which Cleanuparr runs. It needs write access to `nixflix.downloadsDir` to delete
        unlinked and orphaned downloads.
      '';
    };

    dataDir = mkOption {
      type = types.path;
      default = "${config.nixflix.stateDir}/cleanuparr";
      defaultText = literalExpression ''"''${nixflix.stateDir}/cleanuparr"'';
      description = "Directory containing Cleanuparr's configuration, SQLite database and logs.";
    };

    port = mkOption {
      type = types.port;
      default = 11011;
      description = "Port on which Cleanuparr listens.";
    };

    bindAddress = network.mkBindAddressOption "Address Cleanuparr listens on.";

    openFirewall = mkOption {
      type = types.bool;
      default = false;
      description = "Open the Cleanuparr port in the firewall. Also makes Cleanuparr listen on all interfaces unless `bindAddress` is set.";
    };

    subdomain = mkOption {
      type = types.str;
      default = "cleanuparr";
      description = "Subdomain prefix for reverse proxy routing.";
    };

    reverseProxy = {
      expose = mkOption {
        type = types.bool;
        default = true;
        description = "Whether to expose Cleanuparr via the reverse proxy.";
      };
    };

    vpn = network.mkVpnOptions { };

    connectionAddress = network.mkConnectionAddressOption cfg.bindAddress;
  };

  config = mkIf (config.nixflix.enable && cfg.enable) (mkMerge [
    (mkVirtualHost {
      inherit hostname;
      inherit (cfg.reverseProxy) expose;
      inherit (cfg) port;
      upstreamHost = cfg.connectionAddress;
    })
    {
      assertions = [
        {
          assertion = versionAtLeast cfg.package.version "2.11.4";
          message = "nixflix.cleanuparr needs Cleanuparr 2.11.4 or later to set its API key, but `nixflix.cleanuparr.package` is ${cfg.package.version}.";
        }
        {
          assertion = (pgCfg.enable && !isLocalDb) -> cfg.postgres.password != null;
          message = "`nixflix.postgres.host` is set, so Cleanuparr needs a database password. Set `nixflix.cleanuparr.postgres.password`.";
        }
      ];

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

      systemd.tmpfiles.settings."10-cleanuparr" = {
        # 0700: its database holds the API keys and passwords of the *arrs and download clients.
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

      systemd.targets = ready.mkTargets "Cleanuparr";

      systemd.services = {
        cleanuparr-env = mkIf (dbPassword != null) (
          ready.mkPrefixService {
            description = "Setup Cleanuparr environment file";

            script = ''
              mkdir -p /run/cleanuparr
              rm -f /run/cleanuparr/env
              umask 077
              cat > /run/cleanuparr/env <<EOF
              POSTGRES_PASS=${secrets.toShellValue dbPassword}
              EOF
              chown ${cfg.user}:${cfg.group} /run/cleanuparr/env
              chmod 0400 /run/cleanuparr/env
            '';
          }
        );

        cleanuparr = {
          description = "Cleanuparr download cleaner";

          after = [
            "network-online.target"
            "nixflix-setup-dirs.service"
          ]
          ++ optional pgCfg.enable "postgresql-ready.target"
          ++ config.nixflix.serviceDependencies;

          wants = [ "network-online.target" ];

          requires = [
            "nixflix-setup-dirs.service"
          ]
          ++ optional pgCfg.enable "postgresql-ready.target"
          ++ config.nixflix.serviceDependencies;

          wantedBy = [ "multi-user.target" ];

          environment = {
            PORT = toString cfg.port;
            BIND_ADDRESS = cfg.bindAddress;
            CLEANUPARR_CONFIG_PATH = cfg.dataDir;
            CLEANUPARR_API_KEY =
              if apiKeyIsSecretRef then "/run/credentials/cleanuparr.service/apiKey" else cfg.apiKey;
          }
          // optionalAttrs pgCfg.enable {
            DATABASE_PROVIDER = "postgres";
            POSTGRES_USER = cfg.user;
            POSTGRES_DB = cfg.user;
          }
          // optionalAttrs (pgCfg.enable && isLocalDb) {
            POSTGRES_HOST = "/run/postgresql";
            POSTGRES_PORT = toString config.services.postgresql.settings.port;
            # Cleanuparr requires one, but the local socket authenticates the user by peer
            POSTGRES_PASS = "peer";
          }
          // optionalAttrs (pgCfg.enable && !isLocalDb) {
            POSTGRES_HOST = pgCfg.host;
            POSTGRES_PORT = toString pgCfg.port;
          };

          serviceConfig = {
            Type = "simple";
            User = cfg.user;
            Group = cfg.group;
            WorkingDirectory = cfg.dataDir;
            ExecStart = getExe cfg.package;
            ExecStartPost = import ../../lib/mkWaitForApi.nix { inherit pkgs; } {
              app = "cleanuparr";
              name = "Cleanuparr";
              url = "http://${cfg.connectionAddress}:${toString cfg.port}/health";
            };
            TimeoutStartSec = 180;
            Restart = "on-failure";

            NoNewPrivileges = true;
            PrivateTmp = true;
            PrivateDevices = true;
            ProtectSystem = "strict";
            ProtectHome = true;
            ReadWritePaths = [
              cfg.dataDir
              config.nixflix.downloadsDir
            ];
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
            ];
            SystemCallErrorNumber = "EPERM";
          }
          // optionalAttrs apiKeyIsSecretRef { LoadCredential = "apiKey:${toString cfg.apiKey._secret}"; }
          // optionalAttrs (dbPassword != null) { EnvironmentFile = "/run/cleanuparr/env"; };
        };
      };

      networking.firewall = mkIf cfg.openFirewall { allowedTCPPorts = [ cfg.port ]; };
    }
    (network.mkVpnConfinement {
      unit = "cleanuparr";
      ports = [ cfg.port ];
      inherit reaches;
    })
  ]);
}
