---
title: Basic Setup Example
---

# Basic Setup Example

This example shows a working media server configuration based on a real production setup.

## Configuration

```nix
{
  sops.secrets = {
    "sonarr/api_key" = {};
    "sonarr/password" = {};
    "radarr/api_key" = {};
    "radarr/password" = {};
    "lidarr/api_key" = {};
    "lidarr/password" = {};
    "prowlarr/api_key" = {};
    "prowlarr/password" = {};
    "indexer-api-keys/DrunkenSlug" = {};
    "indexer-api-keys/NZBFinder" = {};
    "indexer-api-keys/NzbPlanet" = {};
    "jellyfin/api_key" = {};
    "jellyfin/alice_password" = {};
    "seerr/api_key" = {};
    "wireguard/conf" = {};
    "sabnzbd/api_key" = {};
    "sabnzbd/nzb_key" = {};
    "sabnzbd/username" = { };
    "sabnzbd/password" = { };
    "usenet/eweka/username" = {};
    "usenet/eweka/password" = {};
    "usenet/newsgroupdirect/username" = {};
    "usenet/newsgroupdirect/password" = {};
    "navidrome/password" = {};
    "pinchflat/env" = {}; # SECRET_KEY_BASE=<openssl rand -hex 64>
  };

  # SABnzbd needs unrar, which is unfree
  nixpkgs.config.allowUnfreePredicate = pkg: builtins.elem (lib.getName pkg) [ "unrar" ];

  nixflix = {
    enable = true;
    mediaDir = "/data/media";
    stateDir = "/data/.state";
    mediaUsers = ["myuser"];

    theme = {
      enable = true;
      name = "catppuccin-mocha";
    };

    # Reverse proxy (choose nginx or caddy, not both)
    nginx = {
      enable = true;
      addHostsEntries = true; # Disable this if you have your own DNS configuration
    };
    # caddy = {
    #   enable = true;
    #   addHostsEntries = true;
    # };

    postgres.enable = true;

    sonarr = {
      enable = true;
      config = {
        apiKey._secret = config.sops.secrets."sonarr/api_key".path;
        hostConfig.password._secret = config.sops.secrets."sonarr/password".path;
      };
    };

    radarr = {
      enable = true;
      config = {
        apiKey._secret = config.sops.secrets."radarr/api_key".path;
        hostConfig.password._secret = config.sops.secrets."radarr/password".path;
      };
    };

    recyclarr = {
      enable = true;
      cleanupUnmanagedProfiles.enable = true;
    };

    lidarr = {
      enable = true;
      config = {
        apiKey._secret = config.sops.secrets."lidarr/api_key".path;
        hostConfig.password._secret = config.sops.secrets."lidarr/password".path;
      };
    };

    prowlarr = {
      enable = true;
      config = {
        apiKey._secret = config.sops.secrets."prowlarr/api_key".path;
        hostConfig.password._secret = config.sops.secrets."prowlarr/password".path;
        indexers = [
          {
            name = "DrunkenSlug";
            apiKey._secret = config.sops.secrets."indexer-api-keys/DrunkenSlug".path;
          }
          {
            name = "NZBFinder";
            apiKey._secret = config.sops.secrets."indexer-api-keys/NZBFinder".path;
          }
          {
            name = "NzbPlanet";
            apiKey._secret = config.sops.secrets."indexer-api-keys/NzbPlanet".path;
          }
        ];
      };
    };

    usenetClients.sabnzbd = {
      enable = true;

      settings = {
        misc = {
          api_key._secret = config.sops.secrets."sabnzbd/api_key".path;
          nzb_key._secret = config.sops.secrets."sabnzbd/nzb_key".path;
          username._secret = config.sops.secrets."sabnzbd/username".path;
          password._secret = config.sops.secrets."sabnzbd/password".path;
        };

        servers = [
          {
            name = "Eweka";
            host = "sslreader.eweka.nl";
            port = 563;
            username._secret = config.sops.secrets."usenet/eweka/username".path;
            password._secret = config.sops.secrets."usenet/eweka/password".path;
            connections = 20;
            ssl = true;
            priority = 0;
            retention = 3000;
          }
          {
            name = "NewsgroupDirect";
            host = "news.newsgroupdirect.com";
            port = 563;
            username._secret = config.sops.secrets."usenet/newsgroupdirect/username".path;
            password._secret = config.sops.secrets."usenet/newsgroupdirect/password".path;
            connections = 10;
            ssl = true;
            priority = 1;
            optional = true;
            backup = true;
          }
        ];
      };
    };

    jellyfin = {
      enable = true;
      apiKey._secret = config.sops.secrets."jellyfin/api_key".path;
      users = {
        admin = {
          mutable = false;
          policy.isAdministrator = true;
          password._secret = config.sops.secrets."jellyfin/alice_password".path;
        };
      };
    };

    seerr = {
      enable = true;
      apiKey._secret = config.sops.secrets."seerr/api_key".path;
    };

    navidrome = {
      enable = true;
      users = {
        "Alice" = { # name displayed in the UI
          userName = "alice"; # username used to login
          isAdmin = true;
          password._secret = config.sops.secrets."navidrome/password".path;
        };
      };
      settings = {
        MusicFolder = "/data/media/music";
      };
    };

    pinchflat = {
      enable = true;
      secretsFile = config.sops.secrets."pinchflat/env".path;
    };

    vpn = {
      enable = true;
      wgConfFile = config.sops.secrets."wireguard/conf".path;
      allowedIngress = [ "192.168.1.0/24" ];
    };
  };
}
```

## What This Configures

### All Services

- **Sonarr** - TV shows
- **Sonarr Anime** - Anime shows
- **Radarr** - Movies
- **Lidarr** - Music
- **Navidrome** - Music Server
- **Pinchflat** - YouTube media management
- **Prowlarr** - Indexer management with 3 pre-configured indexers
- **SABnzbd** - Usenet downloads with 2 providers
- **Jellyfin** - Media streaming with automatic library configuration
- **Seerr** - Requests Management
- **WireGuard VPN** - Download protection via network namespace confinement
- **Recyclarr** - TRaSH guides automation

### Infrastructure

- **PostgreSQL** - Database backend for better performance
- **Nginx** (or **Caddy**) - Reverse proxy for all services
- **theme.park** - UI theming (set to "overseer" theme)

### Automatic Integration

**Jellyfin Libraries**: Automatically created based on enabled services:

- "Shows" library pointing to Sonarr's media directories
- "Movies" library pointing to Radarr's media directory
- "Music" library pointing to Lidarr's media directory
- "YouTube" library pointing to `<nixflix.pinchflat.mediaDir>/shows`
  (`nixflix.pinchflat.showsDir`). It is a TV shows library that reads the NFO files and
  posters Pinchflat writes, with no remote metadata or image fetchers for series, seasons
  and episodes. Give your Pinchflat sources the "Media Center" media profile preset and
  leave its output path template as it is: it writes `/shows/<channel>/...`, which
  Jellyfin shows as one series per channel with a season per year. Turn on the preset's
  "Create NFO data" toggle, which sits behind Pinchflat's free "Pro" switch; without
  NFOs, episodes are still listed but get their titles from the file alone.
  Pinchflat's "Music" preset writes `<mediaDir>/music/...`, which this library does not
  pick up. If your template has no `/shows` prefix, set `nixflix.pinchflat.showsDir` to
  `nixflix.pinchflat.mediaDir`. To change the YouTube
  fetchers, set `nixflix.jellyfin.libraries.YouTube.typeOptions = lib.mkForce [ ... ];`:
  `typeOptions` is a list, so without `lib.mkForce` your entries are appended to the
  defaults and Series appears twice. Seerr leaves this library out (and disables it on
  every sync) through `nixflix.seerr.jellyfin.excludeLibraries`, so YouTube channels
  never show up as requestable TV shows next to Sonarr's

**Prowlarr Apps**: Automatically configured connections to Sonarr, Radarr, and Lidarr

**SABnzbd Download Client**: Automatically configured for each Arr service with service-specific categories

**SABnzbd Categories**: Automatically created based on enabled services (radarr, radarr-anime, sonarr, sonarr-anime, lidarr, prowlarr).

### Key Features

**SABnzbd Servers**: Primary server (Eweka) with backup server (NewsgroupDirect) that's marked as optional

**Jellyfin Users**: Single admin user with immutable configuration

**VPN Setup**:

- Download services are confined to a WireGuard network namespace
- Local network (`192.168.1.0/24`) can still reach confined services via nginx

**Recyclarr**: Automatically manages quality profiles with anime support

## Directory Structure

```
/data/
├── media/
│   ├── music/           # Music → Jellyfin "Music" library
│   ├── anime/           # Anime series → Jellyfin "Shows" library
│   ├── movies/          # Movies → Jellyfin "Movies" library
│   ├── movies-anime/    # Anime movies → Jellyfin "Anime Movies" library
│   ├── tv/              # Standard TV shows → Jellyfin "Shows" library
│   └── youtube/         # Pinchflat downloads → Jellyfin "YouTube" library
├── downloads/
│   └── usenet/
│       ├── complete/
│       └── incomplete/
└── .state/
    ├── jellyfin/
    ├── lidarr/
    ├── navidrome/
    ├── postgres/
    ├── prowlarr/
    ├── radarr/
    ├── radarr-anime/
    ├── seerr/
    ├── sonarr/
    └── sonarr-anime/
```

Pinchflat is the exception: its state lives in `/var/lib/pinchflat` (hardcoded by the nixpkgs module), not under `nixflix.stateDir`, so back it up separately.

## Service Access

| Service | Via Reverse Proxy | Direct Access | Default Username |
|---|---|---|---|
| Sonarr | `http://sonarr.nixflix` | `http://localhost:8989` | `sonarr` |
| Sonarr Anime | `http://sonarr-anime.nixflix` | `http://localhost:8990` | `sonarr-anime` |
| Radarr | `http://radarr.nixflix` | `http://localhost:7878` | `radarr` |
| Radarr Anime | `http://radarr-anime.nixflix` | `http://localhost:7879` | `radarr-anime` |
| Lidarr | `http://lidarr.nixflix` | `http://localhost:8686` | `lidarr` |
| Prowlarr | `http://prowlarr.nixflix` | `http://localhost:9696` | `prowlarr` |
| SABnzbd | `http://sabnzbd.nixflix` | `http://localhost:8080` | `sabnzbd` |
| qBittorrent | `http://qbittorrent.nixflix` | `http://localhost:8282` | `admin` |
| Jellyfin | `http://jellyfin.nixflix` | `http://localhost:8096` | `admin` |
| Seerr | `http://seerr.nixflix` | `http://localhost:5055` | `seerr` (local), `admin` (Jellyfin auth) |
| Navidrome | `http://navidrome.nixflix` | `http://localhost:4533` | `admin` |
| Pinchflat | `http://pinchflat.nixflix` | `http://localhost:8945` | none (set `BASIC_AUTH_*` in `secretsFile`) |

## Customization

Replace these with your own values:

- **Indexers**: Change `DrunkenSlug`, `NZBFinder`, `NzbPlanet` to your indexers
- **Usenet providers**: Update server details for your providers
- **VPN**: Replace `wireguard/conf` with the sops path to your wg-quick `.conf` file
- **Accessible from**: Update `192.168.1.0/24` to your local network subnet
- **Theme**: Change `"overseer"` to another theme.park theme
- **Jellyfin user**: Change `alice` to your username
- **Navidrome user**: Change `alice` to your username

## Next Steps

- Access Prowlarr to verify indexer connections
- Add content through Sonarr/Radarr/Lidarr
- Access Jellyfin - libraries are already configured!
- Verify VPN: `ip netns list` should show the `wg` namespace
