{ config, lib, ... }: {
  assertions = [
    {
      assertion = config.nixflix.radarr-anime.enable -> config.nixflix.radarr-anime.config.apiKey != null;
      message = "Recyclarr Radarr Anime sync requires nixflix.radarr-anime.config.apiKey to be set";
    }
  ];

  nixflix.recyclarr.config.radarr.radarr_anime = lib.mkIf config.nixflix.radarr-anime.enable {
    base_url = lib.mkDefault "http://${config.nixflix.radarr-anime.connectionAddress}:${toString config.nixflix.radarr-anime.config.hostConfig.port}${toString config.nixflix.radarr-anime.config.hostConfig.urlBase}";
    api_key = lib.mkDefault config.nixflix.radarr-anime.config.apiKey;
    delete_old_custom_formats = lib.mkDefault true;

    quality_definition = {
      type = lib.mkDefault "anime";
    };

    quality_profiles = lib.mkDefault [
      {
        trash_id = "722b624f9af1e492284c4bc842153a38"; # [Anime] Remux-1080p
        reset_unmatched_scores.enabled = true;
      }
    ];
  };
}
