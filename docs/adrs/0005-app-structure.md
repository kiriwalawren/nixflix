# 0005: How an app and its services are structured

## Status

Accepted, 2026-12-17.

Existing apps are not changed to match. The file size and naming rules apply to new services, and to
existing ones when they get a large change.

## Context

Every app in Nixflix has a main service and several small services that configure it. There was no
description of how these fit together, so the only way to add an app was to copy another one. The
apps differ, which left contributors guessing what was intended:

- `jellyfin-users-config` and `seerr-user-settings` do the same kind of work under different kinds
  of names.
- Some apps are one file, some have a file per service, and some have a folder per service.
- Seerr configures its own connection to Radarr, but download clients are configured by a shared
  module.

## Decision

We will build every app from the same parts, and let its size decide how they are divided into
files.

### Parts

- The main service runs the app and is named after it, such as `seerr.service`.
- Oneshot services configure the app. Each one handles one thing, such as users or libraries.
  [0001](0001-two-ready-targets-per-app.md) explains how they are ordered.
- Options are under `nixflix.<app>`. Apps with a web UI share the same options for addresses, the
  VPN and the reverse proxy, which [0004](0004-app-networking.md) explains.

Sonarr, Radarr, Lidarr and Prowlarr get these parts from `modules/arr-common`. What they have in
common belongs there.

### Names

Services are named `<app>-<thing>`, such as `seerr-radarr` or `jellyfin-libraries`. We do not add
`-config` or `-settings`, because configuring the app is what all of these services do.

When a service is renamed, its old name becomes an alias, so it still works in `systemctl` and in
dependencies. `modules/renamedServices.nix` stops the build when a configuration still changes the
service under its old name.

### Files

Start with the first layout that fits:

| Layout                                                       | Use when                                            | Example             |
| ------------------------------------------------------------ | --------------------------------------------------- | ------------------- |
| One file for the app                                         | The options and all services fit comfortably        | `flaresolverr.nix`  |
| One file per service, with its options in the same file      | The app has several services                        | `lidarr/naming.nix` |
| One folder per service, with `options.nix` and `default.nix` | A service and its options no longer fit in one file | `jellyfin/users/`   |

Consider the next layout at about 300 lines. This is a guideline, not a limit. Split earlier when
one part hides the other, such as a small service below hundreds of lines of options.

Options are not split any further. A long list of options stays in one file, however long it gets.
It is simple to read from top to bottom, and dividing it only makes an option harder to find.

Each service moves on its own. One large service does not force the rest of the app into folders. In
Aurral, only `users` has one.

### Connections between apps

A connection belongs to the app that uses it. Seerr sends requests to Radarr, so
`modules/seerr/radarr` configures that connection.

When several apps need the same kind of connection, it gets a shared module. Download clients are in
`modules/downloadarr`, and notifications are in `modules/notif`.

### Adding an app

1. Add the main service, and its network options as described in [0004](0004-app-networking.md).
1. Add a oneshot service for each thing to configure, ordered as described in
   [0001](0001-two-ready-targets-per-app.md).
1. Declare secrets as described in [0002](0002-secret-options.md), and use them as described in
   [0003](0003-command-line-security.md).
1. Add unit tests and a VM test, and add the app to `tests/vm-tests/command-line-security.nix`.

## Considered Options

- Use a folder per service everywhere. This is the most uniform, but spreads small services over two
  files with a few lines each.
- Keep options and services in separate files everywhere. Small options are easier to understand
  next to the service that uses them.
- Set a fixed line limit. Some files are long but simple, and others are hard to read well below any
  limit.
- Put every connection between apps in a shared module. Most connections are used by one app, and
  the module would have to know the details of every app.
- Only use these names for new services, and keep the existing ones. No configuration would have to
  change, but old and new names would exist side by side, and contributors copy what they see.

## Consequences

Better:

- Contributors can add an app without working out the pattern from existing code.
- Small services stay in one place, and large ones stay readable.
- A service's name shows which app it belongs to and what it configures.

Worse:

- Users who change a service under its old name have to update their configuration.
- When to split a file is a judgement, so reviewers may disagree.
- Splitting a file that has grown makes its history harder to follow.
