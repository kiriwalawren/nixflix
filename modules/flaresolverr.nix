{
  config,
  lib,
  pkgs,
  ...
}:
let
  ready = import ../lib/readyTargets.nix { app = "flaresolverr"; };
  network = import ../lib/network.nix {
    inherit lib config;
    app = "flaresolverr";
    name = "FlareSolverr";
  };
  cfg = config.nixflix.flaresolverr;
in
{
  options.nixflix.flaresolverr = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      example = true;
      description = "Whether or not to enable [FlareSolverr](https://github.com/FlareSolverr/FlareSolverr) for Prowlarr.";
    };

    port = lib.mkOption {
      type = lib.types.number;
      default = 8191;
      description = "Port for FlareSolverr to listen on.";
    };

    vpn = network.mkVpnOptions {
      follows = "prowlarr.vpn";
      note = ''
        Must be the same as `nixflix.prowlarr.vpn.enable`, because Prowlarr can only
        reach FlareSolverr when both are inside or both are outside the VPN.
      '';
    };

    connectionAddress = network.mkConnectionAddressOption network.defaultBindAddress;
  };

  config = lib.mkIf (config.nixflix.enable && cfg.enable) (
    lib.mkMerge [
      # No ports: mapping one would also expose FlareSolverr, which has no login, to the LAN
      (network.mkVpnConfinement { unit = "flaresolverr"; })
      {
        assertions = [
          {
            assertion = config.nixflix.prowlarr.enable -> cfg.vpn.enable == config.nixflix.prowlarr.vpn.enable;
            message = "Prowlarr can only reach FlareSolverr when both are VPN-confined or neither is. Set `nixflix.flaresolverr.vpn.enable` to the same value as `nixflix.prowlarr.vpn.enable`.";
          }
        ];

        services.flaresolverr = {
          enable = true;
          inherit (config.nixflix.flaresolverr) port;
        };

        # FlareSolverr listens on all interfaces unless HOST is set
        systemd.services.flaresolverr.environment.HOST = network.defaultBindAddress;
        systemd.services.flaresolverr = {
          after = config.nixflix.serviceDependencies;
          requires = config.nixflix.serviceDependencies;
        };

        systemd.targets = ready.mkTargets "FlareSolverr";

        systemd.services.flaresolverr.serviceConfig = {
          ExecStartPost = import ../lib/mkWaitForApi.nix { inherit pkgs; } {
            app = "flaresolverr";
            name = "FlareSolverr";
            url = "http://${cfg.connectionAddress}:${toString cfg.port}/";
          };
          TimeoutStartSec = 180;
        };
      }
    ]
  );
}
