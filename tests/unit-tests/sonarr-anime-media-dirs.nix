{
  pkgs,
  lib,
  evalConfig,
  check,
  ...
}:
let
  eval =
    anime:
    (evalConfig [
      {
        nixflix = {
          enable = true;
          mediaDir = "/media";
          sonarr = {
            enable = true;
            inherit anime;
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

  anime = eval {
    enable = true;
    mediaDirs = [ "/media/anime" ];
  };
  shared = eval {
    enable = true;
    mediaDirs = [ ];
  };
  defaults = eval { enable = true; };
  duplicate = eval {
    enable = true;
    mediaDirs = [ "/media/tv" ];
  };
  none = eval { };
  instanceOnly =
    name: settings:
    (evalConfig [
      {
        nixflix = {
          enable = true;
          ${name} = {
            enable = true;
            config.apiKey._secret = "/run/secrets/${name}";
          }
          // settings;
        };
      }
    ]).config;
  separate = instanceOnly "sonarr-anime" { };
  separateRadarr = instanceOnly "radarr-anime" { };
  merged = instanceOnly "sonarr" { anime.enable = true; };
  deprecationWarnings =
    cfg:
    lib.filter (
      w:
      lib.hasInfix "nixflix.sonarr-anime is deprecated" w
      || lib.hasInfix "nixflix.radarr-anime is deprecated" w
    ) cfg.warnings;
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

    ${check "without anime folders the TV folders are the only root folders" (
      map (f: f.path) shared.nixflix.sonarr.config.rootFolders == [ "/media/tv" ]
    )}
    ${check "without anime folders there is no Anime library" (
      !shared.nixflix.jellyfin.libraries ? Anime
    )}
    ${check "without anime folders Shows holds the TV folders" (
      shared.nixflix.jellyfin.libraries.Shows.paths == [ "/media/tv" ]
    )}
    ${check "without anime folders AniDB is not enabled" (
      !(lib.attrByPath [ "AniDB" "enable" ] false shared.nixflix.jellyfin.plugins)
    )}
    ${check "without anime folders Seerr sends anime to the TV folder" (
      shared.nixflix.seerr.sonarr.Sonarr.activeAnimeDirectory == "/media/tv"
    )}
    ${check "without anime folders Seerr adds anime as anime series" (
      shared.nixflix.seerr.sonarr.Sonarr.animeSeriesType == "anime"
    )}
    ${check "without anime folders Recyclarr adds the anime profile" (
      lib.elem "20e0fc959f1f1704bed501f23bdae76f" (profiles shared)
    )}
    ${check "without anime folders Recyclarr cleanup keeps the anime profile" (
      lib.elem "[Anime] Remux-1080p" shared.nixflix.recyclarr.cleanupUnmanagedProfiles.managedProfiles
    )}

    ${check "a folder in both lists is one root folder" (
      map (f: f.path) duplicate.nixflix.sonarr.config.rootFolders == [ "/media/tv" ]
    )}

    ${check "by default the anime folder is /media/anime" (
      map (f: f.path) defaults.nixflix.sonarr.config.rootFolders == [
        "/media/tv"
        "/media/anime"
      ]
    )}
    ${check "by default the Anime library holds /media/anime" (
      defaults.nixflix.jellyfin.libraries."Anime".paths == [ "/media/anime" ]
    )}

    ${check "without anime.enable the anime folder is not a root folder" (
      map (f: f.path) none.nixflix.sonarr.config.rootFolders == [ "/media/tv" ]
    )}
    ${check "without anime.enable the anime folder is not created" (
      none.systemd.tmpfiles.settings."10-sonarr-anime-dirs" or { } == { }
    )}

    ${check "without anime.enable there is no Anime library" (!none.nixflix.jellyfin.libraries ? Anime)}
    ${check "without anime.enable Seerr keeps standard series" (
      none.nixflix.seerr.sonarr.Sonarr.animeSeriesType == "standard"
    )}
    ${check "without anime.enable Recyclarr keeps one profile" (lib.length (profiles none) == 1)}
    ${check "without anime.enable Recyclarr cleanup does not keep the anime profile" (
      !lib.elem "[Anime] Remux-1080p" none.nixflix.recyclarr.cleanupUnmanagedProfiles.managedProfiles
    )}
    ${check "enabling sonarr-anime warns that it is deprecated" (
      lib.length (deprecationWarnings separate) == 1
    )}
    ${check "enabling radarr-anime warns that it is deprecated" (
      lib.length (deprecationWarnings separateRadarr) == 1
    )}
    ${check "anime in the main Sonarr does not warn" (deprecationWarnings merged == [ ])}
    echo 'PASS: sonarr-anime-media-dirs' > $out
  '';
}
