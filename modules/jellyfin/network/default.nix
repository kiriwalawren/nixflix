{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  inherit (config) nixflix;
  inherit (import ../../../lib/mkVirtualHosts.nix { inherit lib config; }) mkVirtualHost;
  network = import ../../../lib/network.nix {
    inherit lib config;
    app = "jellyfin";
    name = "Jellyfin";
  };
  cfg = config.nixflix.jellyfin;
  hostname = "${cfg.subdomain}.${nixflix.reverseProxy.domain}";

  util = import ../util.nix { inherit lib; };

  networkXmlContent = util.mkXmlContent "NetworkConfiguration" cfg.network;
in
{
  imports = [ ./options.nix ];

  config = mkIf (nixflix.enable && cfg.enable) (mkMerge [
    (mkVirtualHost {
      inherit hostname;
      inherit (cfg.reverseProxy) expose;
      port = cfg.network.internalHttpPort;
      upstreamHost = cfg.connectionAddress;
      disableBuffering = true;
      websocketUpgrade = true;
    })
    {
      environment.etc = {
        "jellyfin/network.xml.template".text = networkXmlContent;
      };

      systemd.services.jellyfin = {
        restartTriggers = [ networkXmlContent ];

        serviceConfig = {
          ExecStartPre = [
            (pkgs.writeShellScript "jellyfin-setup-config" ''
              set -eu

              ${pkgs.coreutils}/bin/install -m 640 /etc/jellyfin/network.xml.template '${cfg.configDir}/network.xml'
            '')
          ];
        };
      };

      networking.firewall = mkIf cfg.openFirewall {
        allowedTCPPorts = [
          cfg.network.internalHttpPort
          cfg.network.internalHttpsPort
        ];
        allowedUDPPorts = [
          1900
          7359
        ];
      };

    }
    (network.mkVpnConfinement {
      unit = "jellyfin";
      ports = [ cfg.network.internalHttpPort ];
    })
  ]);
}
