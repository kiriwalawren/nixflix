# Enables every app, for tests that check rules all of them must follow
{ lib }:
let
  arr = extra: {
    enable = true;
    config = {
      apiKey._secret = "/run/secrets/arr-api";
      hostConfig.password._secret = "/run/secrets/arr-pass";
    }
    // extra;
  };
in
{
  nixflix = {
    enable = true;
    prowlarr = arr { };
    radarr = arr { };
    radarr-anime = arr { };
    sonarr = arr { };
    sonarr-anime = arr { };
    lidarr = arr { };
    flaresolverr.enable = true;
    recyclarr = {
      enable = true;
      cleanupUnmanagedProfiles.enable = true;
    };
    jellyfin = {
      enable = true;
      apiKey._secret = "/run/secrets/jellyfin-api";
      users.admin = {
        password._secret = "/run/secrets/jellyfin-admin";
        policy.isAdministrator = true;
      };
    };
    seerr = {
      enable = true;
      apiKey._secret = "/run/secrets/seerr-api";
    };
    maintainerr.enable = true;
    cleanuparr = {
      enable = true;
      password._secret = "/run/secrets/cleanuparr-pass";
      apiKey._secret = "/run/secrets/cleanuparr-api";
    };
    navidrome = {
      enable = true;
      users.admin = {
        userName = "admin";
        isAdmin = true;
        password._secret = "/run/secrets/navidrome-admin";
      };
    };
    aurral = {
      enable = true;
      apiKey._secret = "/run/secrets/aurral-api";
      settings.users.admin = {
        role = "admin";
        password._secret = "/run/secrets/aurral-admin";
      };
    };
    pinchflat = {
      enable = true;
      selfhosted = true;
    };
    slskd = {
      enable = true;
      vpn.enable = lib.mkDefault false;
      username._secret = "/run/secrets/slskd-user";
      password._secret = "/run/secrets/slskd-pass";
      apiKey._secret = "/run/secrets/slskd-api";
      settings.soulseek = {
        username._secret = "/run/secrets/soulseek-user";
        password._secret = "/run/secrets/soulseek-pass";
      };
    };
    torrentClients.qbittorrent = {
      enable = true;
      password._secret = "/run/secrets/qbittorrent-pass";
    };
    usenetClients.sabnzbd = {
      enable = true;
      settings.misc = {
        api_key._secret = "/run/secrets/sabnzbd-api";
        nzb_key._secret = "/run/secrets/sabnzbd-nzb";
      };
    };
  };
}
