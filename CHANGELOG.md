# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added

- `nixflix.cleanuparr` runs [Cleanuparr](https://github.com/Cleanuparr/Cleanuparr), which removes stalled, failed and unwanted downloads. Nixflix creates its account from `username` and `password`, sets its `apiKey`, and configures its general settings, its *arr instances and its download clients. The instances default to the Sonarr, Radarr and Lidarr instances that Nixflix runs, and the download clients to those enabled in `nixflix.downloadarr`. It uses `nixflix.postgres` when that is enabled
- `nixflix.cleanuparr.settings` configures the queue cleaner, download cleaner, malware blocker, Seeker and blacklist sync of Cleanuparr. `queueRules` declares its stall and slow rules, `downloadClients.<name>` its seeding rules and its unlinked, dead torrent and orphaned file settings, and `arrs.<type>.instances.<name>.seeker` the Seeker settings of each instance
- `nixflix.notif` can target Cleanuparr, with a `cleanuparr` block in its Discord, Telegram, Gotify, ntfy, Pushover, Notifiarr and Apprise connectors and an option for each of Cleanuparr's notification events. Cleanuparr's notification providers that are not declared are deleted

### Fixed

- Fix qBittorrent, slskd, Navidrome and Aurral not getting their UID from `nixflix.globals.uids`. If your root is ephemeral, their UIDs change on the next boot, so `chown` their existing files
- Fix `lidarr-metadataprofiles` trying to delete Lidarr's built-in "None" metadata profile on every run. Declaring a profile named "None" is now an evaluation error, since Lidarr refuses to change it

## [7.2.0] - 2026-12-27

### Added

- `nixflix.<sonarr|radarr>.config.releaseProfiles` declares release profiles in Sonarr, Radarr and their anime instances, with `required` and `ignored` terms and tags by label. They are applied by the new `<app>-releaseprofiles` service, and profiles added in the UI are deleted unless they are declared. Lidarr is not supported, because its release profiles have no name to match them by
- `nixflix.<sonarr|radarr|lidarr>.config.importLists` declares import lists, such as a Plex watchlist, in every Starr app that manages media. A list's quality profile (and Lidarr's metadata profile) is chosen by name, its tags by label, and any other attribute sets the field or property of that name, also from a `_secret` file. `enabled = false` saves a list without using it. They are applied by the new `<app>-importlists` service, which runs after Recyclarr so that a list can use a profile that Recyclarr creates. Import lists added in the UI are deleted unless they are declared
- `nixflix.sonarr.anime.enable` lets Sonarr handle anime. Recyclarr adds the "[Anime] Remux-1080p" profile, and Seerr adds requested anime as series of type `anime`, to the first of `nixflix.sonarr.anime.mediaDirs`, or of `mediaDirs` when it is empty. Folders in `nixflix.sonarr.anime.mediaDirs`, by default `<mediaDir>/anime`, become root folders of Sonarr, and Jellyfin gets an `Anime` library for them with the AniDB plugin. With `nixflix.sonarr.anime.mediaDirs = [ ]`, anime stays in Jellyfin's `Shows` library. Seerr cannot send anime to another Sonarr, so this is how anime requests get anime settings automatically
- `nixflix.radarr.anime.enable` lets Radarr handle anime movies. Recyclarr adds the "[Anime] Remux-1080p" profile. Folders in `nixflix.radarr.anime.mediaDirs`, by default `<mediaDir>/movies-anime`, become root folders of Radarr, and Jellyfin gets an `Anime Movies` library for them with the AniDB plugin. With `nixflix.radarr.anime.mediaDirs = [ ]`, anime movies stay in Jellyfin's `Movies` library. Seerr has no anime settings for Radarr, so choose the folder and profile in the request or with an override rule
- `nixflix.seerr.settings.overrideRules` declares Seerr's override rules, such as one that gives anime movies the anime profile and folder of the main Radarr. A rule belongs to a Radarr or Sonarr server by its name, matches requests by TMDB keyword and genre (by ID, or by name, which Seerr looks up on TMDB) and original language (ISO 639-1 codes, checked against TMDB), and sets the quality profile (by name), root folder and tags (by label). Rules whose profile, root folder or tag does not exist are skipped with a warning. They are applied by the new `seerr-overriderules` service, and override rules added in the UI are deleted unless they are declared

### Changed

- Seerr's Sonarr servers no longer default to the first quality profile. Without `activeProfileName`, TV gets the first profile without `anime` in its name, and without `activeAnimeProfileName`, anime gets the first profile with it. Profiles Recyclarr manages come first, and the first profile is still used when none matches
- `nixflix.<app>.connectionAddress` can now be set, for setups where other services reach an app at another address than the one it listens on, such as one network namespace per app ([#483](https://github.com/kiriwalawren/nixflix/issues/483)). FlareSolverr now listens on its default bind address instead of its `connectionAddress`
- Seerr's Radarr servers no longer default to the first quality profile either. Without `activeProfileName`, they get the first profile without `anime` in its name, with the profiles Recyclarr manages first, so a fresh Radarr's `Any` is not picked over Recyclarr's

### Deprecated

- `nixflix.sonarr-anime` and `nixflix.radarr-anime`, which will be removed in a future version ([#494](https://github.com/kiriwalawren/nixflix/issues/494)). Enabling either now prints a warning. Set `nixflix.sonarr.anime.enable` and `nixflix.radarr.anime.enable` instead, which keep anime in the main instances, with `anime.mediaDirs` for separate folders. Nixflix does not move existing series or movies; add them to the main instance (series as type `anime`) before you turn the anime instance off

### Fixed

- Fix `nixflix.recyclarr.cleanupUnmanagedProfiles` deleting "[Anime] Remux-1080p" from Sonarr when only `nixflix.sonarr.anime.enable` uses it
- Fix `nixflix.recyclarr.cleanupUnmanagedProfiles` deleting "[Anime] Remux-1080p" from the main Radarr when it is added to its Recyclarr `quality_profiles`. The profile is now kept whenever a Recyclarr Sonarr or Radarr instance syncs it

## [7.1.0] - 2026-12-20

### Added

- `nixflix.notif` can target Prowlarr, with a `prowlarr` block in every connection Prowlarr supports and its `onGrab`, `onHealthIssue`, `onHealthRestored`, `onApplicationUpdate` and `includeManualGrabs` options. Notifications added in Prowlarr's UI are now deleted unless they are declared, like those of the other Starr apps. `nixflix.notif.enable = false` keeps them
- `nixflix.seerr.settings.metadata.tv` and `.anime` choose where Seerr gets TV and anime seasons and episodes, The Movie Database (`tmdb`, Seerr's default) or TheTVDB (`tvdb`). They are applied by the new `seerr-metadata` service, so a provider chosen in Seerr's UI is reset to the declared one. If you use TheTVDB, set these options before you update ([#477](https://github.com/kiriwalawren/nixflix/issues/477))
- `nixflix.seerr.settings.users.syncJellyfinAdmins` makes Jellyfin's administrators Seerr admins. The new `seerr-admins` service, which also runs every hour, imports administrators that Seerr does not have yet and gives Jellyfin users that are no longer administrators the default permissions. It reads Jellyfin's users with the new `nixflix.seerr.jellyfin.apiKey`, which defaults to `nixflix.jellyfin.apiKey` ([#482](https://github.com/kiriwalawren/nixflix/issues/482))

### Changed

- Sonarr, Radarr, Lidarr, Prowlarr and the Sonarr and Radarr anime instances now run with stricter systemd defaults. You can override individual settings under `systemd.services.<name>.serviceConfig`.
- Restarting a Starr app or Jellyfin now reapplies its settings, so changes made in its UI last until its next restart
- Starr apps restart after setup only when a setting that needs a restart changed. Changing Sonarr's SSL certificate password from one value to another applies on its next restart
- Jellyfin's plugins are installed before it starts, so it no longer restarts for them on first boot

### Deprecated

- `nixflix.notif.webhook.headers`, because Prowlarr's webhook has no headers. Set `headers` in the `sonarr`, `sonarr-anime`, `radarr`, `radarr-anime`, `lidarr` and `seerr` blocks instead, which default to it until it is removed. Enabling `nixflix.notif.webhook.prowlarr` while it is set fails the build

### Fixed

- Fix a retried `prowlarr-indexer-proxies.service` failing `prowlarr-ready.target` ([#480](https://github.com/kiriwalawren/nixflix/issues/480))
- Fix `prowlarr-indexer-proxies.service` failing with `start-limit-hit` after a few restarts of Prowlarr or the units it depends on
- Fix Sonarr's API failing with "Sequence contains more than one element" when it was configured while creating its first user
- Fix `jellyfin-api-key.service` and `jellyfin-plugins.service` failing with "Job for jellyfin.service canceled"
- Fix FlareSolverr, Recyclarr, Seerr, SABnzbd and Aurral not waiting for `nixflix.serviceDependencies`

## [7.0.0] - 2026-12-17

### Breaking

- The items below are now deleted when they are not in your configuration, including ones added in the app. Users, plugins and media files are not affected. Declare the items you want to keep before you update:
  - Jellyfin and Navidrome libraries, and Jellyfin's M3U tuners and XMLTV guides
  - When nothing is declared: root folders, download clients, notifications, Seerr's Radarr and Sonarr servers, and SABnzbd and qBittorrent categories. `nixflix.downloadarr.enable = false` keeps your download clients, and `nixflix.notif.enable = false` keeps your notifications

### Added

- `cleanupLeftoverFolders` option for Maintainerr rules, to remove folders left behind by deletes
- `nixflix.seerr.settings.network` sets Seerr's network settings, such as `trustProxy` for seeing real client IPs behind a reverse proxy. These replace network settings made in Seerr's UI, and Seerr is restarted when they differ ([#461](https://github.com/kiriwalawren/nixflix/issues/461))
- `nixflix.flaresolverr.vpn.enable` confines FlareSolverr to the VPN. It follows `nixflix.prowlarr.vpn.enable` by default

### Changed

- `maintainerr.service` now waits for all of Seerr's configuration when `nixflix.seerr` is enabled, does not start if any of Seerr's `seerr-*` services fails, and restarts when Seerr is reconfigured
- `openFirewall = true` now defaults the service's bind address to `0.0.0.0` ([#453](https://github.com/kiriwalawren/nixflix/issues/453))
- Some services have new names, such as `radarr-setup` instead of `radarr-config`. If you change one through `systemd.services`, the build tells you its new name

### Fixed

- nginx now overwrites the `X-Forwarded-For` header for Seerr instead of appending to it, so clients cannot forge their IP address. If nginx is behind another proxy, set `set_real_ip_from` and `real_ip_header` ([#461](https://github.com/kiriwalawren/nixflix/issues/461))
- Fix `maintainerr-rules.service` failing when Jellyfin is not ready ([#452](https://github.com/kiriwalawren/nixflix/issues/452))
- Fix VPN port mappings capturing traffic the host forwards (e.g. as a Tailscale exit node) to those ports on other hosts
- Fix catalog Jellyfin plugins without an `overview` (File Transformation, JellyBridge, SponsorBlock) failing to evaluate
- Fix packaged Jellyfin plugins being installed without their `meta.json`, which left Jellyfin's auto-update enabled for them
- Fix the AniDB plugin being configured but never installed when `sonarr-anime` or `radarr-anime` is enabled
- Fix secrets being visible to other local users in the process list during setup
- Fix API keys being written to the log when Prowlarr cannot save an indexer or application
- Fix `nixflix.aurral.vpn.enable` not confining Aurral to the VPN, so its traffic bypassed it
- Fix the reverse proxy and other services not reaching Jellyfin, SABnzbd and slskd when they listen on a specific address
- Fix qBittorrent's web UI only listening on `127.0.0.1` with `openFirewall = true`
- Fix Sonarr, Radarr, Lidarr and Prowlarr failing to start when they listen on `0.0.0.0` and Allowed Hosts is set ([#465](https://github.com/kiriwalawren/nixflix/pull/465))
- Fix Seerr keeping a removed Radarr or Sonarr server when its name is part of another server's name
- Fix removed SABnzbd categories not being deleted when their name contains a space
- Fix Prowlarr not reaching FlareSolverr when Prowlarr is confined to the VPN
- Fix Jellyfin seeing the reverse proxy's address instead of the client's when it is confined to the VPN

## [6.1.0] - 2026-12-07

### Added

- Added Aurral configuration ([#378](https://github.com/kiriwalawren/nixflix/pull/378))
- Fix redundant group configuration causing mediaUsers failure ([#443](https://github.com/kiriwalawren/nixflix/pull/443))
- `nixflix.navidrome.libraries` adds Navidrome libraries beyond `settings.MusicFolder`. `navidrome-libraries.service` creates them, gives existing non-admin users access to new ones, scans them, and deletes the ones it created once they are removed from config (music files are left alone) ([#378](https://github.com/kiriwalawren/nixflix/pull/378))
- Add provider-agnostic OIDC host configuration for Radarr and Sonarr ([#431](https://github.com/kiriwalawren/nixflix/pull/431))
- `nixflix.seerr.bindAddress` and `nixflix.maintainerr.bindAddress` set the address each web UI listens on (default `127.0.0.1`, or the VPN namespace address when confined), and the derived `connectionAddress` follows it ([#438](https://github.com/kiriwalawren/nixflix/issues/438))
- `nixflix.lidarr.config.naming` sets Lidarr's track naming: `renameTracks`, `standardTrackFormat` and `multiDiscTrackFormat`. `renameTracks` defaults to `true`, unlike Lidarr, so imported tracks go into album folders that Jellyfin and Navidrome can group. `lidarr-naming.service` replaces naming settings set in Lidarr's UI ([#292](https://github.com/kiriwalawren/nixflix/issues/292))
- `nixflix.downloadarr.<client>.prowlarrCategoryMappings` sets Prowlarr's "Mapped Categories" on each download client, so a release grabbed from Prowlarr's Search page goes to the category Sonarr, Sonarr Anime, Radarr or Lidarr imports from. It defaults to TV (5000), TV/Anime (5070), Movies (2000) and Audio (3000) for each enabled service, and replaces mappings set in Prowlarr's UI ([#437](https://github.com/kiriwalawren/nixflix/issues/437))
- `nixflix.radarr-anime` adds a separate Radarr instance for anime movies, mirroring `nixflix.sonarr-anime` (default media directory `<mediaDir>/movies-anime`, port 7879), with Prowlarr, Recyclarr (`[Anime] Remux-1080p`), Seerr (`Radarr Anime`), Downloadarr, Notif, a Jellyfin `Anime Movies` library and download-client category wiring ([#449](https://github.com/kiriwalawren/nixflix/issues/449))

### Fixed

- Fix 502 after Radarr/Sonarr OIDC sign-in behind nginx: the login cookie exceeded nginx's response header buffer
- Defining a Jellyfin `Music` library without enabling Lidarr no longer turns off real-time monitoring for every Jellyfin library. `nixflix.notif.jellyfin.lidarr.enable` now also requires `nixflix.lidarr.enable` ([#378](https://github.com/kiriwalawren/nixflix/pull/378))
- Fix prowlarr service race conditions
- Fix VPN-confined services losing DNS until restarted when the host's systemd-resolved configuration changes ([#436](https://github.com/kiriwalawren/nixflix/pull/436))
- Fix qBittorrent download client failing when no WebUI username is set ([#439](https://github.com/kiriwalawren/nixflix/issues/439))
- Fix `services.navidrome.plugins` deprecation warning on newer nixpkgs. Custom plugin packages must now install to `$out/share/plugins/<name>.ndp`
- SABnzbd category folders are now created at boot, so Sonarr, Radarr and Lidarr no longer report that they cannot see the download client's folder until each category's first download finishes
- The OpenSubtitles username in the `subbuzz` (`OpenSubUserName`) and `Open Subtitles` (`Username`) plugin configs accepts `{ _secret = ...; }` like the password next to it
- `nixflix.usenetClients.sabnzbd.settings.misc.web_color` now defaults to `Auto` instead of `Gold`, which Glitter doesn't ship and which left the web UI on the light scheme regardless of the browser's dark mode

## [6.0.0] - 2026-11-16

### Breaking

- `nixflix.vpn` options now match VPN-Confinement's, which removes the evaluation warnings shown when `nixflix.vpn` is enabled ([#427](https://github.com/kiriwalawren/nixflix/issues/427)):
  - `nixflix.vpn.accessibleFrom` is renamed to `nixflix.vpn.allowedIngress`. The old name still works but prints a warning
  - `nixflix.vpn.openVPNPorts` is removed in favour of `nixflix.vpn.allowedTCPPorts` and `nixflix.vpn.allowedUDPPorts`, which take plain port numbers. A port with `protocol = "both"` goes in both lists. Setting `openVPNPorts` is an evaluation error

### Added

- `nixflix.postgres.host` and `nixflix.postgres.port` to use an existing (e.g. remote) PostgreSQL server instead of a local one. Each service's password is set with `nixflix.[sonarr|sonarr-anime|radarr|lidarr|prowlarr|seerr].postgres.password`, and the roles and databases must be created on the server beforehand. See the `nixflix.postgres.host` option docs ([#290](https://github.com/kiriwalawren/nixflix/issues/290))
- `nixflix.notif.ntfy.topics` accepts `{ _secret = ...; }` entries ([#418](https://github.com/kiriwalawren/nixflix/issues/418))
- `nixflix.pinchflat` module for [Pinchflat-NGX](https://github.com/TheBadFella/Pinchflat-NGX), a self-hosted YouTube media manager, with reverse proxy and VPN support. Videos download to `<nixflix.mediaDir>/youtube` by default, and enabling it with Jellyfin creates a `nixflix.jellyfin.libraries.YouTube` TV shows library on `nixflix.pinchflat.showsDir` (default `<nixflix.pinchflat.mediaDir>/shows`, where Pinchflat's stock "Media Center" preset puts each channel) that reads Pinchflat's NFO metadata, with no remote metadata or image fetchers for series, seasons and episodes. The new `nixflix.seerr.jellyfin.excludeLibraries` option (default `[ "YouTube" ]` when Pinchflat is enabled) keeps that library out of Seerr, with both `enableAllLibraries` and `libraryFilter` ([#412](https://github.com/kiriwalawren/nixflix/pull/412))

### Fixed

- Fixed Navidrome unable to write the media directory, preventing lyrics being saved ([#428](https://github.com/kiriwalawren/nixflix/pull/428))
- Documentation only: the `nixflix.jellyfin.libraries` option description now says to remove a default library with `lib.mkForce null`. The `lib.mkForce {}` it showed before fails evaluation because `collectionType` and `paths` have no default. No module behavior changed

## [5.0.0] - 2026-11-11

### Breaking

- `nixflix.notif.<connector>.enable` is removed, and notif service blocks are opt-in: a connector is only configured on a service (`sonarr`, `sonarr-anime`, `radarr`, `lidarr` or `seerr`) once that block sets `enable = true` (e.g. `nixflix.notif.ntfy.sonarr.enable = true`), so services Nixflix adds later stay off until you turn them on. Setting the connector-level `enable` is an evaluation error that points to the service blocks. An `ntfy` connector that relied on its default services now does nothing until you enable its blocks. `jellyfin` and `subsonic` blocks still default to on when Jellyfin or Navidrome is enabled. ([#415](https://github.com/kiriwalawren/nixflix/pull/415))
- `nixflix.notif.ntfy.tags` (ntfy tags and emojis) is renamed to `nixflix.notif.ntfy.ntfyTags`. `tags` on every notif connector now sets Starr tags instead, so an unchanged `ntfy.tags = [ "warning" ]` creates a Starr tag named `warning` and restricts the connection to it ([#415](https://github.com/kiriwalawren/nixflix/pull/415))
- Starr tags on notif connectors, including `nixflix.notif.extraNotifications`, are now given as tag labels rather than tag IDs ([#415](https://github.com/kiriwalawren/nixflix/pull/415))
- `nixflix.notif.ntfy.username` is renamed to `nixflix.notif.ntfy.userName`, the name of the Starr field. The old option was never applied, and setting it is now an evaluation error that points to `userName` ([#415](https://github.com/kiriwalawren/nixflix/pull/415))
- The `nixflix.notif.<jellyfin|ntfy|subsonic>.triggers.<service>` list form is replaced by the boolean trigger options in each service block (e.g. `nixflix.notif.jellyfin.sonarr.onGrab`). Setting it is now an evaluation error ([#415](https://github.com/kiriwalawren/nixflix/pull/415))
- `nixflix.notif.<connector>.services` is removed. Each service block now has an `enable` option instead (e.g. `nixflix.notif.gotify.radarr.enable = true`), and setting `services` is an evaluation error. ([#415](https://github.com/kiriwalawren/nixflix/pull/415))
- `nixflix.notif.extraNotifications` entries use the same per-service blocks as the typed connectors: an entry is configured on a service once its block sets `enable = true`, its triggers are booleans in that block (e.g. `radarr = { enable = true; onGrab = true; };`), and fields set in a block override the top-level value for that service. Setting `enable`, `services` or `triggers` on an entry is an evaluation error, and `dependencies` is now optional ([#415](https://github.com/kiriwalawren/nixflix/pull/415))
- `lidarr-delayprofiles.service` no longer fails with HTTP 400 on Lidarr 3.1.6 and newer, which replaced the flat `enableUsenet`/`enableTorrent`/`preferredProtocol`/`usenetDelay`/`torrentDelay` delay profile fields with an `items` list. The existing `nixflix.lidarr.config.delayProfiles` options are converted to the new shape automatically
  - Update `nixpkgs` to resolve

### Added

- `nixflix.vpn.allowedEgress` to let VPN-confined services reach addresses outside the tunnel, such as an external PostgreSQL server
- Lidarr metadata provider service that configures audio tag writing (`writeAudioTags`, `scrubAudioTags`, `embedCoverArt`) and the metadata source via `nixflix.lidarr.config.metadataProvider` ([#335](https://github.com/kiriwalawren/nixflix/issues/335))
- `nixflix.nginx.sslCertificate`/`sslCertificateKey` and `nixflix.caddy.tls.certFile`/`keyFile` path options for using an existing (e.g. self-signed) certificate on all Nixflix virtual hosts ([#332](https://github.com/kiriwalawren/nixflix/issues/332))
- Notif connectors for every Starr notification type except Trakt: `apprise`, `customScript`, `discord`, `email`, `gotify`, `join`, `kodi`, `mailgun`, `notifiarr`, `plex`, `prowl`, `pushbullet`, `pushcut`, `pushover`, `pushsafer`, `sendgrid`, `signal`, `simplepush`, `slack`, `synologyIndexer`, `telegram`, `twitter` and `webhook` (including typed `webhook.headers`, whose values can be `_secret` files; Apprise's own tags field is `apprise.appriseTags`) ([#415](https://github.com/kiriwalawren/nixflix/pull/415))
- Notif connector options are strongly typed per Starr service. Triggers are booleans set in a `sonarr`/`sonarr-anime`/`radarr`/`lidarr` block (e.g. `nixflix.notif.gotify.sonarr.onGrab`). Fields every service supports are set on the connector itself, and the ones only some services support are set in the service block (e.g. `nixflix.notif.gotify.sonarr.includeSeriesPoster`). Each service block can also override any connector-level field for that service only (e.g. `nixflix.notif.discord.sonarr-anime.webHookUrl`) and is turned on for that service with `enable = true`, and Discord posts as each service's name (Sonarr, Sonarr Anime, Radarr, Lidarr) by default. Triggers default to what the Starr UI pre-selects when adding a connection ([#415](https://github.com/kiriwalawren/nixflix/pull/415))
- Seerr notifications through Notif: `discord`, `email`, `gotify`, `ntfy`, `pushbullet`, `pushover`, `slack`, `telegram` and `webhook` gain a `seerr` block (e.g. `nixflix.notif.discord.seerr`, turned on with `seerr.enable = true`) that reuses the connector's option names, plus Seerr-only options and one boolean per Seerr notification type (all on by default), and a new Seerr-only `webpush` connector. Missing fields that Seerr requires are evaluation errors, and Seerr agents that no enabled connector targets are disabled ([#417](https://github.com/kiriwalawren/nixflix/issues/417))
- `tags` option on every notif connector that restricts the connection to items with those Starr tags. Tags are given by label and created if they don't exist yet ([#415](https://github.com/kiriwalawren/nixflix/pull/415))
- `includeHealthWarnings` option in every Starr service block that has an `onHealthIssue` trigger (e.g. `nixflix.notif.gotify.radarr.includeHealthWarnings`), plus `useSsl`, `urlBase`, `notify` and `updateLibrary` on `jellyfin` and `subsonic`, and `mapFrom`/`mapTo` in `jellyfin.sonarr`/`jellyfin.radarr` ([#415](https://github.com/kiriwalawren/nixflix/pull/415))

### Fixed

- Notif connector fields that should be secret were no working, all fields are now treated as potentially secret ([#414](https://github.com/kiriwalawren/nixflix/pull/414))
- Enabling `nixflix.caddy` with `nixflix.theme.enable` no longer fails to build with a `caddy-src-with-plugins` hash mismatch. The plugin source was generated by `caddy.withPlugins` with your nixpkgs' Caddy, Go and xcaddy versions, so the pinned hash only matched one nixpkgs revision. The themed Caddy is now built from a pinned `go.mod`/`go.sum` and builds the same against any nixpkgs ([#328](https://github.com/kiriwalawren/nixflix/issues/328))

### Changed

- With `nixflix.theme.enable` and `nixflix.caddy.enable`, the Caddy version is now pinned by Nixflix (currently 2.11.9) rather than following your nixpkgs. Without theming, `pkgs.caddy` is still used

## [4.0.1] - 2026-11-5

### Fixed

- `[sonarr|radarr|lidarr]-notifications.service` no longer fails with HTTP 400 when `nixflix.jellyfin.network.localNetworkAddresses = [ "0.0.0.0" ]` (or `"::"`). The Jellyfin notifications, and Seerr's and Maintainerr's Jellyfin connections, now use `127.0.0.1` in that case instead of the wildcard address ([#402](https://github.com/kiriwalawren/nixflix/issues/402))

## [4.0.0] - 2026-11-03

### Breaking

- Web UIs now bind to `127.0.0.1` (loopback) by default, so services are no longer reachable from your network unless you expose them explicitly: set the service's bind option to `0.0.0.0` or your LAN IP (e.g. `nixflix.[radarr|sonarr|lidarr|sonarr-anime|prowlarr].config.hostConfig.bindAddress`, `nixflix.jellyfin.network.localNetworkAddresses`, `nixflix.navidrome.settings.Address`, `nixflix.torrentClients.qbittorrent.serverConfig.Preferences.WebUI.Address`, `nixflix.usenetClients.sabnzbd.settings.misc.host`, `nixflix.slskd.settings.web.ip_address`), or put the built-in reverse proxy in front (`nixflix.nginx.enable` / `nixflix.caddy.enable`). Services confined to the VPN namespace keep binding to the namespace address. ([#364](https://github.com/kiriwalawren/nixflix/issues/364))

### Changed

- Jellyfin plugins whose `targetAbi` is older than 12 are no longer excluded on Jellyfin 12+. `targetAbi` is now treated purely as the minimum supported Jellyfin version, matching Jellyfin's own check, which grows the plugins available under `nixflix.jellyfin.plugins` from 179 to 330
- The bundled Jellyfin plugin list now keeps the newest 10 versions of each plugin, and for each version only the build with the highest `targetAbi` that the pinned Jellyfin supports
- The Jellyfin plugin update script now hashes plugin versions in parallel (one job per CPU, override with `PLUGIN_PREFETCH_CONCURRENCY`), reports progress as it goes, and avoids repeated manifest parsing

### Added

- `nixflix.jellyfin.users.<name>.policy.enabledFolders` to restrict a user to specific Jellyfin libraries by name instead of giving every user access to all of them. `policy.enableAllFolders` now defaults to `false` when `enabledFolders` is set. Note that a user with `enableAllFolders = false` and `mutable = false` now has their library selection overwritten from Nix on every rebuild
- `nixflix.jellyfin.liveTv` to declare Live TV M3U tuners (IPTV playlists) and XMLTV guides ([#391](https://github.com/kiriwalawren/nixflix/issues/391))
- `nixflix.usenetClients.sabnzbd.settings.rss` to declare SABnzbd RSS feeds and their filters. Feed URLs can be `_secret` files. ([#389](https://github.com/kiriwalawren/nixflix/pull/389))
- Added Navidrome plugin support ([#372](https://github.com/kiriwalawren/nixflix/pull/372))
- `nixflix.seerr` now asserts that the Seerr package in use is 3.5.0 or newer, failing evaluation with an actionable message instead of a bare `seerr-setup.service` `status=22` during activation. `nixflix.seerr.package` defaults to `pkgs.seerr` from your own nixpkgs rather than the nixpkgs Nixflix pins, so this applies whether or not you set the option — update your nixpkgs, or set `nixflix.seerr.package` to a 3.5.0+ build. Seerr library calls also report their HTTP status on failure rather than exiting on a bare `curl -f` code
- `nixflix.<sonarr|sonarr-anime|radarr|lidarr>.config.metadata` to configure metadata consumers (Settings → Metadata), e.g. Plex series match files and episode mappings ([#373](https://github.com/kiriwalawren/nixflix/pull/373))

### Deprecated

- `relaxVersionCheck` in `nixflix.lib.jellyfinPlugins.fromRepo` no longer has any effect and prints an evaluation warning when set. Remove it from your configuration

### Fixed

- Radarr, Sonarr, Sonarr Anime, Lidarr, Prowlarr, Seerr and Maintainerr data directories are now `0700` instead of `0755`. Their API keys (`config.xml`, Seerr's `settings.json`, Maintainerr's database) were readable by every local user: the \*arr units run with `UMask=0002`, so `config.xml` was `0664`. Existing installs are fixed on the next activation. ([#392](https://github.com/kiriwalawren/nixflix/pull/392))
- SABnzbd: a `_secret` inside a list value was written triple-quoted, which ConfigObj cannot parse in a list: two secrets were silently read as one garbled string, and a single one with a trailing comma failed to parse. List items now use a list-safe quote. ([#389](https://github.com/kiriwalawren/nixflix/pull/389))
- Fix Seerr failure for "Jelyfin hostname already configured" error ([#265](https://github.com/kiriwalawren/nixflix/issues/265))
- Fix Jellyfin library sync/enable on Seerr 3.5.0+ by switching to the new `POST /settings/jellyfin/library/sync` and per-library `PUT /settings/jellyfin/library/:id` endpoints, replacing the removed `?sync=true`/`?enable=ids` query params ([#385](https://github.com/kiriwalawren/nixflix/issues/385))
- Restore top-level overrides (e.g. `enable`, `priority`, `tags`, `removeCompletedDownloads`/`removeFailedDownloads` for download clients, `includeHealthWarnings` for Notif) that were silently dropped by the Connect triggers fix in [#381](https://github.com/kiriwalawren/nixflix/pull/381) ([#383](https://github.com/kiriwalawren/nixflix/issues/383))
- Fix Connect triggers not working in Notif ([#381](https://github.com/kiriwalawren/nixflix/pull/381))
- `nixflix.seerr.jellyfin.libraryFilter` now correctly selects the configured libraries ([#376](https://github.com/kiriwalawren/nixflix/pull/376))
- Jellyfin plugins no longer intermittently go missing from `nixflix.jellyfin.plugins.<name>` by removing the dependency on the rate-limited Jellyfin Universal Plugin Repo ([#379](https://github.com/kiriwalawren/nixflix/pull/379))

## [3.2.0] - 2026-10-05

### Changed

- Made Nix module options more discoverable in docs ([#345](https://github.com/kiriwalawren/nixflix/issues/345))
- Updated `nixflix.seerr.externalUrlScheme` deprecation instructions
- Radarr's default Recyclarr quality profile now sets `min_format_score` to `180` instead of `1000`, to prefer media acquisition ([#305](https://github.com/kiriwalawren/nixflix/issues/305))

### Added

- Allow VPN namespace to be overriden per service ([#336](https://github.com/kiriwalawren/nixflix/pull/336))
- Soulseek downloader - slskd ([#336](https://github.com/kiriwalawren/nixflix/pull/336))
- Notif Service for configuring notification connectors in Starr apps ([#324](https://github.com/kiriwalawren/nixflix/pull/324))
- `nixflix.prowlarr.config.indexers.*.schemaName` to set a custom indexer display name and configure multiple indexers from the same schema ([#353](https://github.com/kiriwalawren/nixflix/issues/353))
- Automatically set default package for most Jellyfin plugins, also removing the Universal Plugin
  Repository from the system configuration. ([#339](https://github.com/kiriwalawren/nixflix/pull/339)).
  If you previously enabled a plugin just by setting a package, you'll now want to just set `enable = true;` instead.

### Fixed

- Fix Recyclarr Custom Quality Profile causes Seerr to fail on first run ([#367](https://github.com/kiriwalawren/nixflix/pull/367))
- Fix Starr apps failing to hardlink downloads into media directories by removing leftover per-directory `ReadWritePaths` bind mounts and setting qBittorrent's `UMask` to `0002` ([#347](https://github.com/kiriwalawren/nixflix/issues/347)).
  Torrents downloaded before this fix keep mode `0644`. To make them hardlinkable, run `sudo chmod -R g+w /data/downloads/torrent` once (adjust the path if you changed `nixflix.torrentClients.qbittorrent.downloadsDir`).
- Fix `radarr-config` failing to apply host settings on Radarr 6.4.4 by sending `allowedHosts` in the host config payload ([#355](https://github.com/kiriwalawren/nixflix/issues/355))
- Fix redundant group configuration causing mediaUsers failure ([#341](https://github.com/kiriwalawren/nixflix/pull/341))
- Fix jellyfin auto ignore empty folders ([#333](https://github.com/kiriwalawren/nixflix/pull/333))
- Added missing websocket support to arrs nginx config ([#354](https://github.com/kiriwalawren/nixflix/pull/354))
- Resolve `_secret` references in additional Prowlarr indexer fields instead of sending them unresolved ([#353](https://github.com/kiriwalawren/nixflix/issues/353))

## [3.1.0] - 2026-09-04

### Changed

- Default theme is set to `"catppuccin-mocha"`.

### Added

- Added Jellyfin Universal Plugin Repo manifest so users don't have to add plugin manifests manually anymore ([#321](https://github.com/kiriwalawren/nixflix/pull/321))
- Lidarr metadata profile overrides service that creates, updates, and deletes metadata profiles to match `nixflix.lidarr.config.metadataProfiles` ([#293](https://github.com/kiriwalawren/nixflix/issues/293))
- Lidarr quality profile overrides service that creates, updates, and deletes quality profiles to match `nixflix.lidarr.config.qualityProfiles` ([#294](https://github.com/kiriwalawren/nixflix/issues/294))
- Navidrome ([#296](https://github.com/kiriwalawren/nixflix/pull/296))

### Fixed

- fix forceJellyfinIgnore not correctly finding series' paths
- fix(arr-common): silent failure of arr-config services not generating if `username` & `password` were both `null` ([#311](https://github.com/kiriwalawren/nixflix/pull/311))
- fix(seer/sonarr): requirement on radarr and require `seerr-libraries` like seer/radarr ([#311](https://github.com/kiriwalawren/nixflix/pull/311))
- fix navidrome dependency on `serviceDependencies` ([#306](https://github.com/kiriwalawren/nixflix/pull/306))
- fix seerr sonarr activeDirectory default resolving host config ([#283](https://github.com/kiriwalawren/nixflix/pull/283))
- fix \*arr rootfolders oneshot racing app startup ([#286](https://github.com/kiriwalawren/nixflix/pull/286))
- fix \*arr `config.hostConfig` auth/port/urlBase values being ignored in favor of hardcoded `settings` env vars ([#289](https://github.com/kiriwalawren/nixflix/pull/289))
- fix Jellyfin crash-looping on boot when a stale `TranscodingTempPath` in `encoding.xml` points at an inaccessible path after `cacheDir`/`encoding.transcodingTempPath` changes ([#291](https://github.com/kiriwalawren/nixflix/pull/291))
- fix `_secret` refs nested inside lists being silently dropped and POSTed as `null`, e.g. the Jellyfin Webhook plugin's `GenericOptions` ([#302](https://github.com/kiriwalawren/nixflix/pull/302))

## [3.0.0] - 2026-07-12

### Breaking

- Jellyfin manifest is pulled from this repository instead of a separate one.
  - I accidentally deleted the old repository instead of archiving it, updates to 3.0.0 are **required**.

## [2.1.0] - 2026-06-26

### Added

- Jellyfin Metadata Settings (UseFileCreationTimeForDateAdded)
- Maintainerr support ([#242](https://github.com/kiriwalawren/nixflix/pull/242)).

### Fixed

- Make Seerr library sync non-fatal to circumvent Seerr bug

## [2.0.0] - 2026-06-21

### Fixed

- Sonarr and Radarr renaming for better Jellyfin matches
- `prowlarr-indexer-proxies` restart-looping (and blocking boot) when the proxy's test endpoint is unreachable, by adding `?forceSave=true` to its create/update requests (mirrors [#247](https://github.com/kiriwalawren/nixflix/pull/247) for indexers).
- `_secret` pattern not trimming all terminating newlines in decrypted files.
- qBittorrent potentially starting before `nixflix.serviceDependencies` and thus losing track of downloaded files, lest a recheck was manually forced.

### Added

- Starr app Media Management API configuration ([#221](https://github.com/kiriwalawren/nixflix/pull/221)).

### Removed

- **Breaking ([#230](https://github.com/kiriwalawren/nixflix/issues/230)):** `nixflix.postgres.dataDir`. PostgreSQL `dataDir` no longer overridden globally, fixing data loss for co-located services (e.g. Forgejo) that share the system PostgreSQL instance ([#230](https://github.com/kiriwalawren/nixflix/issues/230)).
  - Remove `nixflix.postgres.dataDir` from your configuraiton.

  - If you set `nixflix.stateDir` to a non-default value (i.e. anything other than `/var/lib`), then your PostgreSQL data was previously stored at `${nixflix.stateDir}/postgres` and must be moved to the standard NixOS location before rebuilding. Stop all services that depend on PostgreSQL first, then perform the following steps:

    1. ```bash
       sudo -su postgres
       ```
    1. ```bash
       cd /var/lib/postgresql/
       ```
    1. ```bash
       stateDir=/your/custom/stateDir  # replace with your nixflix.stateDir value
       version=$(cat $stateDir/postgres/PG_VERSION)
       ```
    1. ```bash
       # Move and fix ownership
       mv $stateDir/postgres /var/lib/postgresql/$version
       chown -R postgres:postgres /var/lib/postgresql/$version
       ```
    1. ```bash
       exit
       ```

### Changed

- `nixflix.<starr>.config.hostConfig.username` and `nixflix.<starr>.config.hostConfig.password` must both be set or `null` ([#223](https://github.com/kiriwalawren/nixflix/pull/223)).

## [1.2.0] - 2026-05-20

### Added

- Print response error when prowlarr indexer add/update fails.
- Add support for `apikey` and `passkey` indexer fields ([#220](https://github.com/kiriwalawren/nixflix/pull/220)).

### Changed

- Fix inet_exposure for SABnzbd when reverse proxy is enabled
- Change license to MPL 2.0 ([#217](https://github.com/kiriwalawren/nixflix/pull/217)).
- `nixflix.lib.jellyfinPlugins.fromRepo`'s `hash` parameter now supports nix32 format as well ([#202](https://github.com/kiriwalawren/nixflix/pull/202)).
  - It also throws if the user's system does not have `builtins.convertHash` implemented.

### Fixed

- Prowlarr indexers missing baseUrl when list of choices is available.
- `connectionAddress`es ignoring bind addresses of associated services ([#213](https://github.com/kiriwalawren/nixflix/pull/213)).
- Fix prowlarr indexer API key inconsistency bug ([#219](https://github.com/kiriwalawren/nixflix/pull/219)).
- Prowlarr indexer `apiKey` inconsistency ([#210](https://github.com/kiriwalawren/nixflix/pull/210)).
- Inability to unset predefined libraries ([#207](https://github.com/kiriwalawren/nixflix/pull/207)).

## [1.1.0] - 2026-05-12

### Added

- Missing Recyclarr options ([#204](https://github.com/kiriwalawren/nixflix/pull/204)).

### Changed

- Updated Recyclarr options documentation ([#204](https://github.com/kiriwalawren/nixflix/pull/204)).

### Fixed

- Incorrect Recyclarr `delete_old_custom_formats` default ([#204](https://github.com/kiriwalawren/nixflix/pull/204)).

## [1.0.0] - 2026-05-08

### Added

- Subtitle downloads using Jellyfin plugins ([#199](https://github.com/kiriwalawren/nixflix/pull/199)).
- Caddy as alternative reverse proxy to nginx via `nixflix.caddy` ([#163](https://github.com/kiriwalawren/nixflix/pull/163)).
- Per-service reverse proxy opt-out via `reverseProxy.expose` ([#163](https://github.com/kiriwalawren/nixflix/pull/163)).
- Generic WireGuard VPN support via `nixflix.vpn` ([#164](https://github.com/kiriwalawren/nixflix/pull/164)).
- Jellyfin Plugin management ([#156](https://github.com/kiriwalawren/nixflix/pull/156)).
- Mullvad first-class Tailscale coexistence option (`nixflix.mullvad.tailscale`) ([#141](https://github.com/kiriwalawren/nixflix/pull/141)).
- Mullvad `persistDevice` option to keep login across reboots ([#133](https://github.com/kiriwalawren/nixflix/pull/133)).
- Prowlarr indexer proxy support ([#139](https://github.com/kiriwalawren/nixflix/pull/139)).
- Automatic known-proxy configuration ([#123](https://github.com/kiriwalawren/nixflix/pull/123)).
- Support for remote Jellyfin instances in Jellyseerr authentication ([#125](https://github.com/kiriwalawren/nixflix/pull/125)).
- Jellyfin VM tests ([#64](https://github.com/kiriwalawren/nixflix/pull/64)).
- Jellyseerr module with Radarr/Sonarr integration and VM tests ([#43](https://github.com/kiriwalawren/nixflix/pull/43), [#73](https://github.com/kiriwalawren/nixflix/pull/73), [#74](https://github.com/kiriwalawren/nixflix/pull/74)).
- Sonarr anime instance support ([#40](https://github.com/kiriwalawren/nixflix/pull/40)).
- Initial Jellyfin configuration with library, branding, and encoding services ([#24](https://github.com/kiriwalawren/nixflix/pull/24)).
- Delay profiles for Starr apps ([#20](https://github.com/kiriwalawren/nixflix/pull/20)).
- TRaSH guide defaults for SABnzbd ([#19](https://github.com/kiriwalawren/nixflix/pull/19)).
- Recyclarr with sane defaults, managed quality profiles, and automatic cleanup of unmanaged profiles ([#13](https://github.com/kiriwalawren/nixflix/pull/13)).
- Download clients configuration service ([#8](https://github.com/kiriwalawren/nixflix/pull/8)).
- SABnzbd configuration module ([#6](https://github.com/kiriwalawren/nixflix/pull/6)).
- Prowlarr applications configuration ([#5](https://github.com/kiriwalawren/nixflix/pull/5)).

### Changed

- **Breaking:** `nixflix.stateDir` default has been changed to `/var/lib` to match FHS convention

  - You will need to move everything from `/data/.state` to `/var/lib`.
  - `/data/.state/postgres` will need to be moved to `/var/lib/postgresql/<version>`.
    - You can find `version` by running `sudo cat /data/.state/postgres/PG_VERSION`.
    - I also had to delete my `/var/lib/jellyfin` and `/var/lib/seerr` folders entirely after running the following (you may not have to, though):
      ```sh
      sudo systemctl stop jellyfin-api-key jellyfin-branding-config jellyfin-libraries jellyfin-plugins jellyfin-setup-wizard jellyfin-system-config jellyfin-users-config jellyfin seerr-jellyfin seerr-env seerr-setup seerr-user-settings seerr-wait-for-db seerr
      ```

- **Breaking:** unpin PostgreSQL version.

  - If you're `stateVersion` is `25.11`, you will need to update your database version to 17 manually using `pg_upgrade` from `pkgs.postgresql_17`. You should probably stop the services that depend on PostgreSQL first. Perform the following steps:

    1. ```bash
       sudo -su postgres
       ```
    1. ```bash
       cd /var/lib/postgresql/
       ```
    1. ```bash
       old=16
       new=17
       ```
    1. ```bash
       pg_old=$(nix-build --no-out-link -E "with import <nixpkgs> {}; \
               postgresql_${old:?}.withPackages (p: [ p.pgvector p.vectorchord ])")
       pg_new=$(nix-build --no-out-link -E "with import <nixpkgs> {}; \
               postgresql_${new:?}.withPackages (p: [ p.pgvector p.vectorchord ])")
       ```
    1. ```bash
       # Init the new database
       $pg_new/bin/initdb -D /var/lib/postgresql/$new || exit 1
       ```
    1. ```bash
       # Check the upgrade
       $pg_new/bin/pg_upgrade \
         --socketdir=/var/run/postgresql \
         --old-bindir=$pg_old/bin \
         --new-bindir=$pg_new/bin \
         --old-datadir=/var/lib/postgresql/${old:?} \
         --new-datadir=/var/lib/postgresql/${new:?} \
         --old-options "-c shared_preload_libraries='vchord.so'" \
         --new-options "-c shared_preload_libraries='vchord.so'" \
         --check # remove when ready to migrate
       ```
    1. ```bash
       # Perform the upgrade
       $pg_new/bin/pg_upgrade \
         --socketdir=/var/run/postgresql \
         --old-bindir=$pg_old/bin \
         --new-bindir=$pg_new/bin \
         --old-datadir=/var/lib/postgresql/${old:?} \
         --new-datadir=/var/lib/postgresql/${new:?} \
         --old-options "-c shared_preload_libraries='vchord.so'" \
         --new-options "-c shared_preload_libraries='vchord.so'"
       ```

- **Breaking:** `nixflix.mullvad.*` options have been replaced by
  `nixflix.vpn.*`. Update your configuration accordingly.

- `nixflix.radarr.vpn`, `nixflix.sonarr.vpn`, etc. per-service VPN options now
  reference the generic `nixflix.vpn` namespace rather than Mullvad.

- **Breaking ([#162](https://github.com/kiriwalawren/nixflix/pull/162)):** `nixflix.mullvad.*` options have been replaced by
  `nixflix.vpn.*`. Update your configuration accordingly.

  - If you had `nixflix.mullvad.killSwitch.enable = true`, you need to disable it before updating.
    This can be done without rebuilding by running `mullvad lockdown-mode set off`, then run `mullvad disconnect`.
    `nixflix.vpn.*`. Update your configuration accordingly.

- `nixflix.radarr.vpn`, `nixflix.sonarr.vpn`, etc. per-service VPN options now
  reference the generic `nixflix.vpn` namespace rather than Mullvad.

- **Breaking ([#162](https://github.com/kiriwalawren/nixflix/pull/162)):** Recyclarr options schema updated to v8.

  - Remove `replace_existing_custom_formats` from your recyclarr config (dropped in recyclarr v8).
  - New fields available: `trash_id`/`score_set`/`min_upgrade_format_score` on quality profiles, `custom_format_groups`, `media_management`, `sqp-streaming`/`sqp-uhd` quality definition types.
  - If you use `nixflix.inputs.nixpkgs.follows = "nixpkgs"`, run `nix flake update nixpkgs` to get recyclarr 8.5.1.

- Recyclarr timer no longer attempts to start sonarr-anime services when sonarr-anime is disabled ([#158](https://github.com/kiriwalawren/nixflix/pull/158)).

- Services now wait for the Jellyfin API to be ready before running configuration services ([#157](https://github.com/kiriwalawren/nixflix/pull/157)).

- ACME certificate configuration added ([#154](https://github.com/kiriwalawren/nixflix/pull/154)).

- `nixflix.serviceDependencies` now correctly applied to Arr and Jellyfin services ([#153](https://github.com/kiriwalawren/nixflix/pull/153)).

- **Breaking ([#147](https://github.com/kiriwalawren/nixflix/pull/147)):** `nixflix.jellyseerr` renamed to `nixflix.seerr`.

  - Update all `nixflix.jellyseerr.*` references to `nixflix.seerr.*` in your configuration.
  - If using `nixflix.inputs.nixpkgs.follows`, update your `flake.lock`.
  - **Without PostgreSQL:** rename `/data/.state/jellyseerr` to `/data/.state/seerr` and update ownership to `seerr:seerr`, or set `nixflix.seerr.dataDir = "/data/.state/jellyseerr"` and change ownership to `seerr:seerr`.
  - **With PostgreSQL:** data is preserved. To keep existing data, set `nixflix.seerr.user = "jellyseerr"` and `nixflix.seerr.group = "jellyseerr"`. If you see collation version warnings, refresh them:
    ```sh
    sudo -u postgres psql -c "ALTER DATABASE jellyseerr REFRESH COLLATION VERSION;"
    # repeat for each database (radarr, sonarr, prowlarr, lidarr, etc.)
    ```

- **Breaking ([#146](https://github.com/kiriwalawren/nixflix/pull/146)):** `nixflix.jellyfin.apiKey` is now required. Add the option to your configuration before deploying.

- Jellyseerr/Arr PostgreSQL usage scoped to `nixflix.postgres.enable` to avoid conflicting with unrelated PostgreSQL instances ([#127](https://github.com/kiriwalawren/nixflix/pull/127)).

- **Breaking ([#115](https://github.com/kiriwalawren/nixflix/pull/115)):** Recyclarr configuration options were refactored. Review the recyclarr module options for the updated structure.

- Arr services now wait for `network-online.target` to fix DNS resolution errors after reboot ([#91](https://github.com/kiriwalawren/nixflix/pull/91)).

- Recyclarr disabled by default ([#80](https://github.com/kiriwalawren/nixflix/pull/80)).

- Individual Starr settings overrides added ([#87](https://github.com/kiriwalawren/nixflix/pull/87)).

- Jellyseerr Radarr/Sonarr config converted from list to attrset (`nixflix.jellyseerr.radarr.<name> = {}`) ([#73](https://github.com/kiriwalawren/nixflix/pull/73)).

- **Breaking ([#107](https://github.com/kiriwalawren/nixflix/pull/107)):** Reverse proxy routing switched from path-based to subdomain-based. Services are now served at `<service>.<domain>` instead of `<domain>/<service>`. Update any bookmarks, reverse proxy configuration, or hardcoded URLs accordingly.

- **Breaking ([#101](https://github.com/kiriwalawren/nixflix/pull/101)):** qBittorrent module rewritten. Review the updated `nixflix.qbittorrent.*` options and update your configuration.

- **Breaking ([#90](https://github.com/kiriwalawren/nixflix/pull/90)):** Starr service log databases are now separate from the primary databases. Existing logs will not be migrated — a fresh log database will be created on first start. Primary application data is unaffected.

- `_secrets` pattern adopted for all secret paths ([#56](https://github.com/kiriwalawren/nixflix/pull/56)).

- SABnzbd refactored with updated options ([#46](https://github.com/kiriwalawren/nixflix/pull/46)).

### Removed

- `modules/mullvad.nix` and all `nixflix.mullvad.*` options.
- Tailscale coexistence. It is not necessary because of the VPN namespace.

### Fixed

- Hardcoded service connection addresses broke integrations ([#201](https://github.com/kiriwalawren/nixflix/pull/201)).
- Starr services UMask was `0022`, needs to be `0002` to allow group writes ([#178](https://github.com/kiriwalawren/nixflix/pull/178)).
- Default matadata providers, anime providers were used for TV Shows and Movies ([#177](https://github.com/kiriwalawren/nixflix/pull/177)).
- Services failing when changing `nixflix.mediaDir` or `nixflix.stateDir` to nested structures ([#170](https://github.com/kiriwalawren/nixflix/pull/170)).
- qBittorrent category save path now correctly used ([#148](https://github.com/kiriwalawren/nixflix/pull/148)).
- Download client timing issue causing connection-refused errors at boot ([#134](https://github.com/kiriwalawren/nixflix/pull/134)).
- Arr services now wait for download client API readiness before proceeding ([#128](https://github.com/kiriwalawren/nixflix/pull/128)).
- qBittorrent `DefaultSavePath` set to `downloadsDir/default` to prevent permission errors on uncategorized torrent imports ([#122](https://github.com/kiriwalawren/nixflix/pull/122)).
- Download clients integration fixed (target address was incorrectly set to `0.0.0.0`) ([#117](https://github.com/kiriwalawren/nixflix/pull/117)).
- Missing folders on NixOS rebuild without reboot (tmpfiles rules and permissions) ([#113](https://github.com/kiriwalawren/nixflix/pull/113)).
- Secret values with special characters (commas, quotes) no longer mangled by ConfigObj in SABnzbd ([#111](https://github.com/kiriwalawren/nixflix/pull/111)).
- Jellyseerr authentication after secure curl refactor ([#96](https://github.com/kiriwalawren/nixflix/pull/96)).
- Prowlarr indexer documentation corrected ([#79](https://github.com/kiriwalawren/nixflix/pull/79)).
- Username/password download clients for Starr apps ([#86](https://github.com/kiriwalawren/nixflix/pull/86)).
- Timing issues with Starr services at boot ([#84](https://github.com/kiriwalawren/nixflix/pull/84)).
- Systemd tmpfiles rules syntax corrected (wrong `root:media` owner format) ([#83](https://github.com/kiriwalawren/nixflix/pull/83)).
- SABnzbd categories service: API key now passed to curl, redundant URL base slash removed ([#68](https://github.com/kiriwalawren/nixflix/pull/68)).
- Indexer freeform type fixed; username/password credential option added for Prowlarr ([#71](https://github.com/kiriwalawren/nixflix/pull/71)).
- Websocket and direct port access for Jellyfin ([#37](https://github.com/kiriwalawren/nixflix/pull/37)).
