{
  pkgs,
  lib,
  evalConfig,
  check,
  ...
}:
let
  eval =
    animeMediaDirs:
    (evalConfig [
      {
        nixflix = {
          enable = true;
          mediaDir = "/media";
          sonarr = {
            enable = true;
            inherit animeMediaDirs;
            config.apiKey._secret = "/run/secrets/sonarr";
          };
          jellyfin = {
            enable = true;
            apiKey._secret = "/run/secrets/jellyfin";
          };
          seerr = {
            enable = true;
            apiKey._secret = "/run/secrets/seerr";
          };
          recyclarr.enable = true;
        };
      }
    ]).config;

  anime = eval [ "/media/anime" ];
  none = eval [ ];
  profiles = cfg: map (p: p.trash_id) cfg.nixflix.recyclarr.config.sonarr.sonarr.quality_profiles;
in
{
  sonarr-anime-media-dirs = pkgs.runCommand "unit-test-sonarr-anime-media-dirs" { } ''
    ${check "anime folders are root folders" (
      map (f: f.path) anime.nixflix.sonarr.config.rootFolders == [
        "/media/tv"
        "/media/anime"
      ]
    )}
    ${check "Shows keeps only the TV folders" (
      anime.nixflix.jellyfin.libraries.Shows.paths == [ "/media/tv" ]
    )}
    ${check "Anime holds the anime folders" (
      anime.nixflix.jellyfin.libraries.Anime.paths == [ "/media/anime" ]
    )}
    ${check "AniDB is enabled" anime.nixflix.jellyfin.plugins.AniDB.enable}
    ${check "Seerr sends anime to the anime folder" (
      anime.nixflix.seerr.sonarr.Sonarr.activeAnimeDirectory == "/media/anime"
    )}
    ${check "Seerr adds anime as anime series" (
      anime.nixflix.seerr.sonarr.Sonarr.animeSeriesType == "anime"
    )}
    ${check "Recyclarr adds the anime profile" (
      lib.elem "20e0fc959f1f1704bed501f23bdae76f" (profiles anime)
    )}
    ${check "Recyclarr cleanup keeps the anime profile" (
      lib.elem "[Anime] Remux-1080p" anime.nixflix.recyclarr.cleanupUnmanagedProfiles.managedProfiles
    )}
    ${check "Seerr prefers the profiles Recyclarr manages" (
      lib.hasInfix "WEB-1080p (Alternative)" anime.systemd.services.seerr-sonarr.script
    )}
    ${check "without anime folders there is no Anime library" (
      !none.nixflix.jellyfin.libraries ? Anime
    )}
    ${check "without anime folders Seerr keeps standard series" (
      none.nixflix.seerr.sonarr.Sonarr.animeSeriesType == "standard"
    )}
    ${check "without anime folders Recyclarr keeps one profile" (lib.length (profiles none) == 1)}
    ${check "without anime folders Recyclarr cleanup does not keep the anime profile" (
      !lib.elem "[Anime] Remux-1080p" none.nixflix.recyclarr.cleanupUnmanagedProfiles.managedProfiles
    )}
    echo 'PASS: sonarr-anime-media-dirs' > $out
  '';
}
