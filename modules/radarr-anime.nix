{ config, lib, ... }:
let
  inherit (config) nixflix;
  cfg = config.nixflix.radarr-anime;
in
{
  imports = [ (import ./arr-common/mkArrServiceModule.nix { serviceName = "radarr-anime"; }) ];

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
