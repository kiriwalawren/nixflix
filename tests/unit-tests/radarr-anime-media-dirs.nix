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
          radarr = {
            enable = true;
            inherit anime;
            config.apiKey._secret = "/run/secrets/radarr";
          };
          jellyfin = {
            enable = true;
            apiKey._secret = "/run/secrets/jellyfin";
          };
          recyclarr.enable = true;
        };
      }
    ]).config;

  anime = eval {
    enable = true;
    mediaDirs = [ "/media/movies-anime" ];
  };
  shared = eval {
    enable = true;
    mediaDirs = [ ];
  };
  defaults = eval { enable = true; };
  duplicate = eval {
    enable = true;
    mediaDirs = [ "/media/movies" ];
  };
  none = eval { };
  profiles = cfg: map (p: p.trash_id) cfg.nixflix.recyclarr.config.radarr.radarr.quality_profiles;
  keptProfiles = cfg: cfg.nixflix.recyclarr.cleanupUnmanagedProfiles.managedProfiles;
in
{
  radarr-anime-media-dirs = pkgs.runCommand "unit-test-radarr-anime-media-dirs" { } ''
    ${check "anime folders are root folders" (
      map (f: f.path) anime.nixflix.radarr.config.rootFolders == [
        "/media/movies"
        "/media/movies-anime"
      ]
    )}
    ${check "Movies keeps only the movie folders" (
      anime.nixflix.jellyfin.libraries.Movies.paths == [ "/media/movies" ]
    )}
    ${check "Anime Movies holds the anime folders" (
      anime.nixflix.jellyfin.libraries."Anime Movies".paths == [ "/media/movies-anime" ]
    )}
    ${check "AniDB is enabled" anime.nixflix.jellyfin.plugins.AniDB.enable}
    ${check "Recyclarr adds the anime profile next to the movie profile" (
      profiles anime == profiles none ++ [ "722b624f9af1e492284c4bc842153a38" ]
    )}
    ${check "Recyclarr cleanup keeps the anime profile" (
      lib.elem "[Anime] Remux-1080p" (keptProfiles anime)
    )}

    ${check "without anime folders the movie folders are the only root folders" (
      map (f: f.path) shared.nixflix.radarr.config.rootFolders == [ "/media/movies" ]
    )}
    ${check "without anime folders there is no Anime Movies library" (
      !shared.nixflix.jellyfin.libraries ? "Anime Movies"
    )}
    ${check "without anime folders AniDB is not enabled" (
      !(lib.attrByPath [ "AniDB" "enable" ] false shared.nixflix.jellyfin.plugins)
    )}
    ${check "without anime folders Recyclarr adds the anime profile" (
      profiles shared == profiles anime
    )}
    ${check "without anime folders Recyclarr cleanup keeps the anime profile" (
      lib.elem "[Anime] Remux-1080p" (keptProfiles shared)
    )}

    ${check "a folder in both lists is one root folder" (
      map (f: f.path) duplicate.nixflix.radarr.config.rootFolders == [ "/media/movies" ]
    )}

    ${check "by default the anime folder is /media/movies-anime" (
      map (f: f.path) defaults.nixflix.radarr.config.rootFolders == [
        "/media/movies"
        "/media/movies-anime"
      ]
    )}
    ${check "by default the Anime Movies library holds /media/movies-anime" (
      defaults.nixflix.jellyfin.libraries."Anime Movies".paths == [ "/media/movies-anime" ]
    )}

    ${check "without anime.enable the anime folder is not a root folder" (
      map (f: f.path) none.nixflix.radarr.config.rootFolders == [ "/media/movies" ]
    )}
    ${check "without anime.enable the anime folder is not created" (
      none.systemd.tmpfiles.settings."10-radarr-anime-dirs" or { } == { }
    )}

    ${check "without anime.enable there is no Anime Movies library" (
      !none.nixflix.jellyfin.libraries ? "Anime Movies"
    )}
    ${check "without anime.enable Recyclarr cleanup does not keep the anime profile" (
      !lib.elem "[Anime] Remux-1080p" (keptProfiles none)
    )}
    echo 'PASS: radarr-anime-media-dirs' > $out
  '';
}
