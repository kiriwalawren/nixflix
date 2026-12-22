{ config, lib, ... }:
let
  inherit (config) nixflix;
  cfg = config.nixflix.sonarr;
  animeMediaDirs = lib.optionals cfg.anime.enable cfg.anime.mediaDirs;
in
{
  imports = [ (import ./arr-common/mkArrServiceModule.nix { serviceName = "sonarr"; }) ];

  options.nixflix.sonarr.anime = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Whether this Sonarr also handles anime. Recyclarr then adds the TRaSH anime quality profile, and Seerr
        adds requested anime as series of type `anime`, to the first of `anime.mediaDirs`, or of `mediaDirs`
        when `anime.mediaDirs` is empty.

        Seerr sends every TV request to its default Sonarr and cannot send anime to another instance, so this
        is how requests for anime get anime settings without choosing a server by hand.
      '';
    };

    mediaDirs = lib.mkOption {
      type = lib.types.listOf lib.types.path;
      default = [ "${nixflix.mediaDir}/anime" ];
      defaultText = lib.literalExpression ''[ "''${config.nixflix.mediaDir}/anime" ]'';
      example = "/media/anime";
      description = ''
        Media directories of this Sonarr that hold only anime. Only used when `anime.enable` is set.
        Use `nixflix.sonarr.anime.mediaDirs = mkForce [ "/your/custom/path" ]` to remove the default.

        When set:

        - The folders are created, owned by the library owner, and become root folders of Sonarr after
          `mediaDirs`.
        - Jellyfin gets an `Anime` library for them with the AniDB plugin, and its `Shows` library keeps
          only `mediaDirs`.
        - Seerr adds requested anime to the first of them.
        - Maintainerr's empty folder scan covers them.

        When empty, the anime is kept in `nixflix.sonarr.mediaDirs` and in Jellyfin's `Shows` library, and Seerr adds
        requested anime to the first of `nixflix.sonarr.mediaDirs`.
      '';
    };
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
            map (mediaDir: { path = mediaDir; }) (lib.unique (cfg.mediaDirs ++ animeMediaDirs))
          );
        };
      };
    }
    (lib.mkIf (nixflix.enable && cfg.enable) {
      systemd.tmpfiles.settings."10-sonarr-anime-dirs" = lib.genAttrs animeMediaDirs (_: {
        d = {
          inherit (nixflix.globals.libraryOwner) user group;
          mode = "0775";
        };
      });
    })
  ];
}
