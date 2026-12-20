# 0008: How a supporting service restarts its app

## Status

Accepted, 2026-12-19.

## Context

Some supporting services restart their app to apply what they changed: the `<app>-setup` services of the Starr apps,
`seerr-network`, and `jellyfin-api-key` and `jellyfin-plugins`, which change files that Jellyfin may only have changed
while it is stopped.

A restart interrupts everything that talks to the app, and runs the setup and settings services that depend on it again.
A script that restarts its app on every run does that also when nothing changed.

`jellyfin-api-key` and `jellyfin-plugins` used to run `systemctl stop`, change the files, and run `systemctl start`.
systemd cannot merge a start job into a stop job, so a start that is queued for the app while it stops replaces the stop
job and cancels it. `systemctl stop` then fails. A start merges into a restart job instead.

## Decision

A supporting service that restarts its app skips the restart when nothing that needs it changed. `<app>-setup` of the
Starr apps restarts only when a setting that the app's UI marks as needing a restart changed, and `seerr-network` only
when the network settings changed.

A supporting service restarts its app with `systemctl restart`, and never with `systemctl stop` followed by
`systemctl start`. Another unit that starts while the stop is pending can pull in this app through a dependency, such as
`sonarr-notifications` on `jellyfin-ready.target`. That start replaces a pending stop job and cancels it, but it merges
into a pending restart job. Work that needs the app stopped goes in an `ExecStartPre=` of the app, such as the API key
and plugin directories of Jellyfin.

## Consequences

Better:

- Running a setup service again, or restarting it, leaves the app running when nothing changed.
- Nothing else can cancel a restart halfway.

Worse:

- Sonarr hides `sslCertPassword` in its API, so changing it from one non-empty value to another does not restart Sonarr.
- An `ExecStartPre=` runs on every start of the app, so it has to be quick when there is nothing to do.
