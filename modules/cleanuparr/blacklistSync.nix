{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  ready = import ../../lib/readyTargets.nix { app = "cleanuparr"; };
  cfg = config.nixflix.cleanuparr;
  api = import ./api.nix { inherit lib pkgs cfg; };
in
{
  options.nixflix.cleanuparr.settings.blacklistSync = api.settingsOption {
    what = "blacklist sync";
    service = "cleanuparr-blacklist-sync";
    endpoint = "/api/configuration/blacklist_sync";
    example = {
      enabled = true;
      blacklistPath = "https://raw.githubusercontent.com/Cleanuparr/Cleanuparr/main/blacklist";
    };
  };

  config = mkIf (config.nixflix.enable && cfg.enable) {
    systemd.services.cleanuparr-blacklist-sync = ready.mkSettingsService {
      description = "Configure Cleanuparr's blacklist sync";
      script = api.script ''
        echo "Applying blacklist sync settings..."
        ${api.json "blacklist-sync" cfg.settings.blacklistSync} \
          | cleanuparr_request PUT /api/configuration/blacklist_sync
      '';
    };
  };
}
