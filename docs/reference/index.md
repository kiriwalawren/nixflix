---
title: Reference
---

# Options Reference

This section contains automatically generated documentation for all Nixflix configuration options.

## How to Read This Reference

Each option is documented with:

- **Description**: What the option does
- **Type**: The data type expected (string, boolean, list, etc.)
- **Default**: The default value if not specified
- **Example**: Example usage
- **Declared in**: Links to the source file where the option is defined

## Available Sections

### Core

- [Core Options](core/index.md) - Top-level Nixflix configuration

### Media Management

- [Seerr](seerr/index.md) - Requests management & discovery for TV/Movies
- [Aurral](aurral/index.md) - Requests management & discovery for Music
- [Sonarr](sonarr/index.md) - TV show management
- [Sonarr Anime](sonarr-anime/index.md) - Anime management (deprecated, use `nixflix.sonarr.anime.enable`)
- [Radarr](radarr/index.md) - Movie management
- [Radarr Anime](radarr-anime/index.md) - Anime movie management (deprecated, use `nixflix.radarr.anime.enable`)
- [Lidarr](lidarr/index.md) - Music management
- [Prowlarr](prowlarr/index.md) - Indexer management
- [Maintainerr](maintainerr/index.md) - Automated media cleanup ([rules example](../examples/maintainerr-rules.md))
- [Pinchflat](pinchflat/index.md) - YouTube media management

### Media Server

- [Jellyfin](jellyfin/index.md) - Media streaming server
- [Navidrome](navidrome/index.md) - Music streaming server

### Notifications

- [Notif](notif/index.md)

### Download Clients

- [Downloadarr](downloadarr/index.md)

#### Usenet

- [SABnzbd](usenetClients/sabnzbd/index.md)

#### BitTorrent

- [qBittorrent](torrentClients/qbittorrent/index.md)

#### Soulseek

- [slskd](slskd/index.md)

### Infrastructure

- [Nginx](nginx/index.md) - Nginx reverse proxy
- [Caddy](caddy/index.md) - Caddy reverse proxy
- [VPN](vpn/index.md) - WireGuard VPN configuration ([port forwarding example](../examples/vpn-port-forwarding.md))
- [PostgreSQL](postgres/index.md) - Database configuration
- [Recyclarr](recyclarr/index.md) - TRaSH guides automation
