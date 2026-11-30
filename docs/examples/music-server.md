---
title: Music Server Example
---

# Music Server Example

A music-only setup using Aurral for discovery and requests, Prowlarr + SABnzbd and slskd for downloads, and Navidrome for streaming. It replaces the Lidarr + Jellyfin music stack from the [Basic Setup](basic-setup.md), which you can still use for TV and movies.

## Configuration

```nix
{
  sops.secrets = {
    "prowlarr/api_key" = {};
    "prowlarr/password" = {};
    "indexer-api-keys/DrunkenSlug" = {};
    "sabnzbd/api_key" = {};
    "sabnzbd/nzb_key" = {};
    "sabnzbd/username" = {};
    "sabnzbd/password" = {};
    "usenet/eweka/username" = {};
    "usenet/eweka/password" = {};
    "slskd/username" = {};
    "slskd/password" = {};
    "slskd/api_key" = {};
    "soulseek/username" = {};
    "soulseek/password" = {};
    "aurral/api_key" = {}; # at least 32 characters
    "aurral/password" = {};
    "navidrome/password" = {};
    "wireguard/conf" = {};
  };

  # SABnzbd needs unrar, which is unfree
  nixpkgs.config.allowUnfreePredicate = pkg: builtins.elem (lib.getName pkg) [ "unrar" ];

  nixflix = {
    enable = true;
    mediaDir = "/data/media";
    stateDir = "/data/.state";
    mediaUsers = ["myuser"];

    nginx.enable = true;
    postgres.enable = true;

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
          }
        ];
      };
    };

    slskd = {
      enable = true;
      username._secret = config.sops.secrets."slskd/username".path;
      password._secret = config.sops.secrets."slskd/password".path;
      apiKey._secret = config.sops.secrets."slskd/api_key".path;
      settings.soulseek = {
        username._secret = config.sops.secrets."soulseek/username".path;
        password._secret = config.sops.secrets."soulseek/password".path;
      };
    };

    aurral = {
      enable = true;
      apiKey._secret = config.sops.secrets."aurral/api_key".path;
      settings.users.admin = {
        username = "alice";
        role = "admin";
        password._secret = config.sops.secrets."aurral/password".path;
      };
    };

    navidrome = {
      enable = true;
      users."Alice" = {
        userName = "alice";
        isAdmin = true;
        password._secret = config.sops.secrets."navidrome/password".path;
      };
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

- **Aurral** - Music discovery, requests, and library management
- **Prowlarr** - Indexer management
- **SABnzbd** - Usenet downloads
- **slskd** - Soulseek downloads, confined to the VPN
- **Navidrome** - Music streaming (OpenSubsonic API)
- **WireGuard VPN**, **PostgreSQL**, and **Nginx**

### Automatic Integration

- **Aurral** connects to Prowlarr, SABnzbd, and slskd using their API keys
- **SABnzbd** gets an `aurral` category
- **Aurral** imports finished downloads into `/data/media/music`, then removes them from the download folders
- **Navidrome** serves `/data/media/music` as its music library
- **slskd** shares `/data/media/music` on Soulseek

### Running Jellyfin Too

If you also run Jellyfin (e.g. for TV and movies), enabling Aurral gives Jellyfin a "Music" library on the same folder. To leave music to Navidrome, remove it:

```nix
nixflix.jellyfin.libraries.Music = lib.mkForce null;
```

## Directory Structure

```
/data/
├── media/
│   └── music/           # Aurral library → Navidrome
├── downloads/
│   ├── slskd/
│   │   ├── complete/
│   │   └── incomplete/
│   └── usenet/
│       ├── complete/
│       └── incomplete/
└── .state/
    ├── aurral/
    ├── navidrome/
    ├── postgres/
    └── prowlarr/
```

## Service Access

| Service | Via Reverse Proxy | Direct Access |
|---|---|---|
| Aurral | `http://aurral.nixflix` | `http://localhost:3001` |
| Navidrome | `http://navidrome.nixflix` | `http://localhost:4533` |
| slskd | `http://slskd.nixflix` | `http://localhost:5030` |
| Prowlarr | `http://prowlarr.nixflix` | `http://localhost:9696` |
| SABnzbd | `http://sabnzbd.nixflix` | `http://localhost:8080` |

## Customization

- **Indexers** and **Usenet provider**: replace with your own
- **Users**: change `alice` in Aurral and Navidrome
- **VPN**: point `wireguard/conf` at your wg-quick `.conf` and set `allowedIngress` to your subnet

## Next Steps

- Request an artist in Aurral and play it in Navidrome once it is imported
- slskd is behind the VPN, so other Soulseek users can't connect to it until you set up port forwarding. See [VPN Port Forwarding](vpn-port-forwarding.md)
