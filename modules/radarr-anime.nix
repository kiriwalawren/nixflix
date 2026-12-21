{ config, lib, ... }:
let
  inherit (config) nixflix;
  cfg = config.nixflix.radarr-anime;
in
{
  imports = [ (import ./arr-common/mkArrServiceModule.nix { serviceName = "radarr-anime"; }) ];

  config.warnings =
    lib.optional (nixflix.enable && cfg.enable)
      "nixflix.radarr-anime is deprecated; set nixflix.radarr.anime.enable to keep anime movies in the main Radarr instead. It will be removed in a future version.";

  config.nixflix.radarr-anime = {
    group = lib.mkDefault "media";
    mediaDirs = lib.mkDefault [ "${nixflix.mediaDir}/movies-anime" ];
    config = {
      apiVersion = lib.mkDefault "v3";
      hostConfig = {
        port = lib.mkDefault 7879;
        branch = lib.mkDefault "master";
      };
      rootFolders = lib.mkDefault (map (mediaDir: { path = mediaDir; }) cfg.mediaDirs);
    };
  };
}
