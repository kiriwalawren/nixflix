{ config, lib, ... }:
let
  inherit (config) nixflix;
  cfg = config.nixflix.radarr;
in
{
  imports = [ (import ./arr-common/mkArrServiceModule.nix { serviceName = "radarr"; }) ];

  options.nixflix.radarr.anime = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Whether this Radarr also handles anime movies. Recyclarr then adds the TRaSH anime quality profile.

        Seerr has no anime settings for Radarr, so it requests anime movies with the same folder and profile as
        other movies, unless you choose others in the request or add an override rule in Seerr.
      '';
    };

    mediaDirs = lib.mkOption {
      type = lib.types.listOf lib.types.path;
      default = [ ];
      example = lib.literalExpression ''[ "''${config.nixflix.mediaDir}/movies-anime" ]'';
      description = ''
        Media directories of this Radarr that hold only anime movies. Requires `anime.enable`.

        When set:

        - The folders are created, owned by the library owner, and become root folders of Radarr after
          `mediaDirs`.
        - Jellyfin gets an `Anime Movies` library for them with the AniDB plugin, and its `Movies` library
          keeps only `mediaDirs`.

        When empty, anime movies are kept in `nixflix.radarr.mediaDirs` and in Jellyfin's `Movies` library.
      '';
    };
  };

  config = lib.mkMerge [
    {
      nixflix.radarr = {
        group = lib.mkDefault "media";
        mediaDirs = lib.mkDefault [ "${nixflix.mediaDir}/movies" ];
        config = {
          apiVersion = lib.mkDefault "v3";
          hostConfig = {
            port = lib.mkDefault 7878;
            branch = lib.mkDefault "master";
          };
          rootFolders = lib.mkDefault (
            map (mediaDir: { path = mediaDir; }) (lib.unique (cfg.mediaDirs ++ cfg.anime.mediaDirs))
          );
        };
      };
    }
    (lib.mkIf (nixflix.enable && cfg.enable) {
      assertions = [
        {
          assertion = cfg.anime.mediaDirs != [ ] -> cfg.anime.enable;
          message = "nixflix.radarr.anime.mediaDirs requires nixflix.radarr.anime.enable = true";
        }
      ];

      systemd.tmpfiles.settings."10-radarr-anime-dirs" = lib.genAttrs cfg.anime.mediaDirs (_: {
        d = {
          inherit (nixflix.globals.libraryOwner) user group;
          mode = "0775";
        };
      });
    })
  ];
}
