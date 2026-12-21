{ config, lib, ... }:
let
  inherit (config) nixflix;
  cfg = config.nixflix.sonarr-anime;
in
{
  imports = [ (import ./arr-common/mkArrServiceModule.nix { serviceName = "sonarr-anime"; }) ];

  config.warnings =
    lib.optional (nixflix.enable && cfg.enable)
      "nixflix.sonarr-anime is deprecated; set nixflix.sonarr.anime.enable to keep anime in the main Sonarr instead. It will be removed in a future version.";

  config.nixflix.sonarr-anime = {
    group = lib.mkDefault "media";
    mediaDirs = lib.mkDefault [ "${nixflix.mediaDir}/anime" ];
    config = {
      apiVersion = lib.mkDefault "v3";
      hostConfig = {
        port = lib.mkDefault 8990;
        branch = lib.mkDefault "main";
      };
      rootFolders = lib.mkDefault (map (mediaDir: { path = mediaDir; }) cfg.mediaDirs);
    };
  };
}
