# 0008: Restarting supporting services and their apps

## Status

Accepted, 2026-12-19.

## Context

Supporting services set `RemainAfterExit = true`, which `mkSetupService` and `mkSettingsService` default to. A
supporting service then stays active after it ran. It requires its app, so a restart of the app restarts it too and it
runs again. Starting it again does nothing.

A timer only starts its unit. systemd.timer(5): "services with RemainAfterExit=yes set (which stay around continuously
even after the service's main process exited) are usually not suitable for activation via repetitive timers, as they
will only be activated once, and then stay around forever."

Some supporting services restart their app to apply what they changed: the `<app>-setup` services of the Starr apps,
`seerr-network`, and `jellyfin-api-key` and `jellyfin-plugins`, which change files that Jellyfin may only have changed
while it is stopped.

A restart interrupts everything that talks to the app, and runs the setup and settings services that depend on it again.
A script that restarts its app on every run does that also when nothing changed.

`jellyfin-api-key` and `jellyfin-plugins` used to run `systemctl stop`, change the files, and run `systemctl start`.
systemd cannot merge a start job into a stop job, so a start that is queued for the app while it stops replaces the stop
job and cancels it. `systemctl stop` then fails. A start merges into a restart job instead.

## Decision

### Restarting the app

A supporting service that restarts its app skips the restart when nothing that needs it changed. `<app>-setup` of the
Starr apps restarts only when a setting that the app's UI marks as needing a restart changed, and `seerr-network` only
when the network settings changed.

A supporting service restarts its app with `systemctl restart`, and never with `systemctl stop` followed by
`systemctl start`. Another unit that starts while the stop is pending can pull in this app through a dependency, such as
`sonarr-notifications` on `jellyfin-ready.target`. That start replaces a pending stop job and cancels it, but it merges
into a pending restart job. Work that needs the app stopped goes in an `ExecStartPre=` of the app, such as the API key
and plugin directories of Jellyfin.

### Running a supporting service on a timer

A supporting service that a timer runs sets `RemainAfterExit = false`, and the timer starts it:

```nix
systemd.services.radarr-rootfolders = ready.mkSettingsService {
  serviceConfig.RemainAfterExit = false;
  # ...
};

systemd.timers.radarr-rootfolders = {
  wantedBy = [ "timers.target" ];
  timerConfig.OnCalendar = "hourly";
};
```

The timer does not run `systemctl restart` on a service that stays active. A restart is passed on to every unit that
requires the service: its app's ready target, and the other apps that require that target.

## Consequences

Better:

- Running a setup service again, or restarting it, leaves the app running when nothing changed.
- Nothing else can cancel a restart halfway.
- A supporting service can run on a timer without restarting anything else.

Worse:

- Sonarr hides `sslCertPassword` in its API, so changing it from one non-empty value to another does not restart Sonarr.
- An `ExecStartPre=` runs on every start of the app, so it has to be quick when there is nothing to do.
- A supporting service that a timer runs does not run again when its app restarts, but at the timer's next run. It runs
  on every rebuild, because NixOS starts every active target, and the target starts it again.
- Tests cannot use `wait_for_unit` on a supporting service that a timer runs, because it is inactive once it is done.
  They wait for its target instead.
