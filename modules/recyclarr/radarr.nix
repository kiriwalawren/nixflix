{ config, lib, ... }:
let
  cfg = config.nixflix.recyclarr;
in
{
  assertions = [
    {
      assertion = config.nixflix.radarr.enable -> config.nixflix.radarr.config.apiKey != null;
      message = "Recyclarr Radarr sync requires nixflix.radarr.config.apiKey to be set";
    }
  ];

  nixflix.recyclarr.config.radarr.radarr = lib.mkIf config.nixflix.radarr.enable {
    base_url = lib.mkDefault "http://${config.nixflix.radarr.connectionAddress}:${toString config.nixflix.radarr.config.hostConfig.port}${toString config.nixflix.radarr.config.hostConfig.urlBase}";
    api_key = lib.mkDefault config.nixflix.radarr.config.apiKey;
    delete_old_custom_formats = lib.mkDefault true;

    quality_definition = {
      type = lib.mkDefault "sqp-streaming";
    };

    quality_profiles = lib.mkDefault (
      [
        {
          trash_id =
            if cfg.radarrQuality == "4K" then
              "5128baeb2b081b72126bc8482b2a86a0" # [SQP] SQP-1 (2160p)
            else
              "0896c29d74de619df168d23b98104b22"; # [SQP] SQP-1 (1080p)
          reset_unmatched_scores.enabled = true;

          # Lower minimal score to allow better media acquisition
          min_format_score = 180;
        }
      ]
      ++ lib.optional config.nixflix.radarr.anime.enable {
        trash_id = "722b624f9af1e492284c4bc842153a38"; # [Anime] Remux-1080p
        reset_unmatched_scores.enabled = true;
      }
    );
  };
}
