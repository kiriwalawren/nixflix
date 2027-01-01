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
  options.nixflix.cleanuparr.settings.general = api.settingsOption {
    what = "general";
    service = "cleanuparr-general";
    endpoint = "/api/configuration/general";
    example = {
      dryRun = true;
      ignoredDownloads = [ "private-tracker.example" ];
      log.level = "Debug";
      auth = {
        disableAuthForLocalAddresses = true;
        trustedNetworks = [ "192.168.1.0/24" ];
      };
    };
  };

  config = mkIf (config.nixflix.enable && cfg.enable) {
    systemd.services.cleanuparr-general = ready.mkSettingsService {
      description = "Configure Cleanuparr's general settings";
      script = api.script ''
        echo "Applying general settings..."
        ${api.json "general" cfg.settings.general} | cleanuparr_request PUT /api/configuration/general
      '';
    };
  };
}
