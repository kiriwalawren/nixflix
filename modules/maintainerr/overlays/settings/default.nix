{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  ready = import ../../../../lib/readyTargets.nix { app = "maintainerr"; };
  cfg = config.nixflix.maintainerr;
  maintainerrUrl = "http://${cfg.connectionAddress}:${toString cfg.port}";
  overlaySettingsJson = builtins.toJSON cfg.overlays.settings;
in
{
  imports = [ ./options.nix ];

  config = mkIf (config.nixflix.enable && cfg.enable) {
    systemd.services.maintainerr-overlays = ready.mkSettingsService {
      description = "Configure Maintainerr overlay settings via API";
      wantedBy = [ "multi-user.target" ];

      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = pkgs.writeShellScript "maintainerr-overlays" ''
          set -euo pipefail

          echo "Applying overlay settings..."
          ${pkgs.curl}/bin/curl -sf -X PUT \
            -H "Content-Type: application/json" \
            --data-binary ${escapeShellArg overlaySettingsJson} \
            "${maintainerrUrl}/api/overlays/settings" \
            | ${pkgs.jq}/bin/jq -e '. != null' > /dev/null

          echo "Maintainerr overlay settings configured successfully."
        '';
      };
    };
  };
}
