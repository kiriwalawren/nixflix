{ config, lib, ... }:
let
  inherit (config) nixflix;
  cfg = config.nixflix.sonarr;
in
{
  imports = [ (import ./arr-common/mkArrServiceModule.nix { serviceName = "sonarr"; }) ];

  options.nixflix.sonarr.animeMediaDirs = lib.mkOption {
    type = lib.types.listOf lib.types.path;
    default = [ ];
    example = lib.literalExpression ''[ "''${config.nixflix.mediaDir}/anime" ]'';
    description = ''
      Media directories of this Sonarr that hold anime, as an alternative to running
      `nixflix.sonarr-anime`. They are root folders of Sonarr like `mediaDirs`, and Nixflix treats them like
      the folders of Sonarr Anime: Jellyfin gets an `Anime` library for them with the AniDB plugin, Recyclarr
      adds the TRaSH anime quality profile, and Seerr sends anime requests to the first one as series of type
      `anime`.

      Seerr sends every TV request to its default Sonarr and cannot send anime to another instance, so this
      is how requests for anime get anime settings without choosing a server by hand.
    '';
  };

  config = lib.mkMerge [
    {
      nixflix.sonarr = {
        group = lib.mkDefault "media";
        mediaDirs = lib.mkDefault [ "${nixflix.mediaDir}/tv" ];
        config = {
          apiVersion = lib.mkDefault "v3";
          hostConfig = {
            port = lib.mkDefault 8989;
            branch = lib.mkDefault "main";
          };
          rootFolders = lib.mkDefault (
            map (mediaDir: { path = mediaDir; }) (cfg.mediaDirs ++ cfg.animeMediaDirs)
          );
        };
      };
    }
    (lib.mkIf (nixflix.enable && cfg.enable) {
      systemd.tmpfiles.settings."10-sonarr-anime-dirs" = lib.genAttrs cfg.animeMediaDirs (_: {
        d = {
          inherit (nixflix.globals.libraryOwner) user group;
          mode = "0775";
        };
      });
    })
  ];
}
