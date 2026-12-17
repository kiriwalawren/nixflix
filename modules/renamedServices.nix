# The old names still work in systemctl and in dependencies, because each service has its old name as an alias
{ config, lib, ... }:
let
  arr = lib.genAttrs [ "lidarr" "prowlarr" "radarr" "radarr-anime" "sonarr" "sonarr-anime" ] (
    app: "${app}-setup"
  );

  renamed = lib.mapAttrs' (app: lib.nameValuePair "${app}-config") arr // {
    aurral-users-config = "aurral-users";
    jellyfin-branding-config = "jellyfin-branding";
    jellyfin-metadata-config = "jellyfin-metadata";
    jellyfin-system-config = "jellyfin-system";
    jellyfin-users-config = "jellyfin-users";
    maintainerr-settings = "maintainerr-setup";
    navidrome-plugins-config = "navidrome-plugins";
    navidrome-users-config = "navidrome-users";
    seerr-network-settings = "seerr-network";
    seerr-user-settings = "seerr-users";
  };
in
{
  config = lib.mkIf config.nixflix.enable {
    assertions = lib.mapAttrsToList (old: new: {
      assertion = !config.systemd.services ? ${old};
      message = "Nixflix renamed `${old}.service` to `${new}.service`. Set `systemd.services.${new}` instead of `systemd.services.${old}`.";
    }) renamed;
  };
}
