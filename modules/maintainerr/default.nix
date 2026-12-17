{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  ready = import ../../lib/readyTargets.nix { app = "maintainerr"; };
  inherit (import ../../lib/mkVirtualHosts.nix { inherit lib config; }) mkVirtualHost;
  network = import ../../lib/network.nix {
    inherit lib config;
    app = "maintainerr";
    name = "Maintainerr";
  };
  cfg = config.nixflix.maintainerr;
  hostname = "${cfg.subdomain}.${config.nixflix.reverseProxy.domain}";
in
{
  imports = [
    ./forceJellyfinIgnore.nix
    ./overlays
    ./rules
    ./settings
  ];

  options.nixflix.maintainerr = {
    enable = mkEnableOption "Maintainerr media library maintenance tool";

    package = mkPackageOption pkgs "maintainerr" { };

    user = mkOption {
      type = types.str;
      default = "maintainerr";
      description = "User under which Maintainerr runs.";
    };

    group = mkOption {
      type = types.str;
      default = "media";
      description = "Group under which Maintainerr runs.";
    };

    dataDir = mkOption {
      type = types.path;
      default = "${config.nixflix.stateDir}/maintainerr";
      defaultText = literalExpression ''"''${nixflix.stateDir}/maintainerr"'';
      description = "Directory containing Maintainerr state and SQLite database.";
    };

    port = mkOption {
      type = types.port;
      default = 6246;
      description = "Port on which Maintainerr listens.";
    };

    bindAddress = network.mkBindAddressOption "Address Maintainerr listens on.";

    openFirewall = mkOption {
      type = types.bool;
      default = false;
      description = "Open the Maintainerr port in the firewall. Also makes Maintainerr listen on all interfaces unless `bindAddress` is set.";
    };

    subdomain = mkOption {
      type = types.str;
      default = "maintainerr";
      description = "Subdomain prefix for reverse proxy routing.";
    };

    reverseProxy = {
      expose = mkOption {
        type = types.bool;
        default = true;
        description = "Whether to expose Maintainerr via the reverse proxy.";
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
      users.users.${cfg.user} = {
        inherit (cfg) group;
        isSystemUser = true;
        home = cfg.dataDir;
      }
      // optionalAttrs (config.nixflix.globals.uids ? ${cfg.user}) {
        uid = mkForce config.nixflix.globals.uids.${cfg.user};
      };

      users.groups.${cfg.group} = optionalAttrs (config.nixflix.globals.gids ? ${cfg.group}) {
        gid = mkForce config.nixflix.globals.gids.media;
      };

      systemd.tmpfiles.settings."10-maintainerr" = {
        # 0700: its database holds the Jellyfin and *arr API keys.
        ${cfg.dataDir}.d = {
          mode = "0700";
          inherit (cfg) user group;
        };
      };

      systemd.targets = ready.mkTargets "Maintainerr";

      systemd.services.maintainerr = {
        description = "Maintainerr media library maintenance";
        after = [
          "network-online.target"
          "nixflix-setup-dirs.service"
          "jellyfin-ready.target"
        ]
        ++ map (app: "${app}-ready.target") (
          filter (app: config.nixflix.${app}.enable) [
            "seerr"
            "radarr"
            "radarr-anime"
            "sonarr"
            "sonarr-anime"
          ]
        )
        ++ config.nixflix.serviceDependencies;
        wants = [ "network-online.target" ];
        requires = [
          "nixflix-setup-dirs.service"
          "jellyfin-ready.target"
        ]
        ++ map (app: "${app}-ready.target") (
          filter (app: config.nixflix.${app}.enable) [
            "seerr"
            "radarr"
            "radarr-anime"
            "sonarr"
            "sonarr-anime"
          ]
        )
        ++ config.nixflix.serviceDependencies;
        wantedBy = [ "multi-user.target" ];

        environment = {
          DATA_DIR = cfg.dataDir;
          UI_PORT = toString cfg.port;
          UI_HOSTNAME = cfg.bindAddress;
          NODE_ENV = "production";
        };

        serviceConfig = {
          Type = "simple";
          User = cfg.user;
          Group = cfg.group;
          WorkingDirectory = cfg.dataDir;
          ExecStart = "${getExe cfg.package}";
          ExecStartPost = import ../../lib/mkWaitForApi.nix { inherit pkgs; } {
            app = "maintainerr";
            name = "Maintainerr";
            url = "http://${cfg.connectionAddress}:${toString cfg.port}/api/settings";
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
            config.nixflix.mediaDir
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
            "~@resources"
            "@chown"
          ];
        };
      };

      networking.firewall = mkIf cfg.openFirewall { allowedTCPPorts = [ cfg.port ]; };
    }
    (network.mkVpnConfinement {
      unit = "maintainerr";
      ports = [ cfg.port ];
      reaches = [
        "jellyfin"
        "seerr"
        "radarr"
        "radarr-anime"
        "sonarr"
        "sonarr-anime"
      ];
    })
  ]);
}
