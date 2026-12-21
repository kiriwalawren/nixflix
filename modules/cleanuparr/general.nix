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
  jsonFormat = pkgs.formats.json { };
in
{
  options.nixflix.cleanuparr.settings.general = mkOption {
    inherit (jsonFormat) type;
    default = { };
    example = {
      dryRun = true;
      ignoredDownloads = [ "private-tracker.example" ];
      log.level = "Debug";
      auth = {
        disableAuthForLocalAddresses = true;
        trustedNetworks = [ "192.168.1.0/24" ];
      };
    };
    description = ''
      Cleanuparr's general settings, as its API names them. Run
      `curl -H "X-Api-Key: <key>" http://127.0.0.1:11011/api/configuration/general` to see them, with the
      API key from Cleanuparr's account settings.

      Settings that are not declared get Cleanuparr's default, so a change made in its UI is undone the
      next time `cleanuparr-general` runs.
    '';
  };

  config = mkIf (config.nixflix.enable && cfg.enable) {
    systemd.services.cleanuparr-general = ready.mkSettingsService {
      description = "Configure Cleanuparr's general settings";

      script = ''
        set -euo pipefail

        BASE_URL="${api.baseUrl}"
        ${api.snippet}

        cleanuparr_login
        echo "Applying general settings..."
        cleanuparr_request PUT /api/configuration/general < ${jsonFormat.generate "cleanuparr-general.json" cfg.settings.general}
      '';
    };
  };
}
