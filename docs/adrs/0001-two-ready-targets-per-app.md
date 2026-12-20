# 0001: Two ready targets per app

## Status

Accepted, 2026-12-17.

## Context

Nixflix configures each app with a chain of oneshot services that call the app's API. Some of them also restart the app.
Other apps then depend on the result: Seerr needs Jellyfin's libraries, and Maintainerr needs Seerr.

Three problems came from wiring these services to each other directly:

- Units name other apps' internal services. Seerr depends on `jellyfin-setup-wizard.service`, `jellyfin-plugins.service`
  and `jellyfin-libraries.service`. Changing how Jellyfin is set up means finding and updating every app that uses it.
- Services can call an API while the app restarts. Whether a service is safe depends on every other service that may
  restart the app.
- Waiting for the API is repeated in many settings services, with different timeouts and behaviour on failure.

## Decision

We will give each app two systemd targets, and other apps will depend only on the second.

```
app.service → setup services → <app>-api-ready.target → settings services → <app>-ready.target → other apps
              (may restart app)                          (only call the API)
```

| Target            | Means                                                                | Used by                         |
| ----------------- | -------------------------------------------------------------------- | ------------------------------- |
| `<app>-api-ready` | The API accepts our requests, and Nixflix is done restarting the app | The app's own settings services |
| `<app>-ready`     | Everything Nixflix configures in the app has succeeded               | Other apps                      |

1. Setup services create the admin user, set the API key, or restart the app. They are `before` and `requiredBy`
   `<app>-api-ready`.
1. Settings services are everything else. They `require` and run `after` `<app>-api-ready`, and are `before` and
   `requiredBy` `<app>-ready`. They name each other only when one needs another's result.
1. Other apps `require` and run `after` `<app>-ready`, and depend on nothing else of the app. The dependency goes on the
   app's own unit where possible, so its oneshot services inherit it.
1. The app's own unit waits for its API in `ExecStartPost`, so it only counts as started once the API answers. No other
   service waits for the API.

Every app gets both targets, also when it has no setup services. `<app>-api-ready` then only waits for the app itself.

`lib/readyTargets.nix` creates the targets. Its `mkSetupService` and `mkSettingsService` add the dependencies above, so
a service only names what else it needs.

When adding a service, ask: can it restart the app, or must it run before the API is usable? If so, it is a setup
service. Otherwise it is a settings service.

### Depending on the app itself

Setup services, settings services and `<app>-api-ready` also `require` `<app>.service` directly, and run `after` it. The
helpers add this too. Nothing runs when the app fails to start, and a restart of the app restarts them, so they run
again.

The app's own unit is `wantedBy` `multi-user.target`, and `requires` and runs `after` `nixflix.serviceDependencies`, so
supporting services set neither. Its targets are `wantedBy` `multi-user.target` and start the supporting services they
require, and those run after the app, so they wait for the same dependencies.

A prefix service runs before the app, such as one that writes the app's environment file. It is `before` and
`requiredBy` `<app>.service`, and `requires` and runs `after` `nixflix.serviceDependencies` itself, because it does not
run after the app. `mkPrefixService` adds these.

When `nixos-rebuild switch` restarts Radarr and `radarr-rootfolders` together, only `after = [ "radarr.service" ]` makes
`radarr-rootfolders` wait for Radarr's API.

A setup service that restarts its app, such as `radarr-setup` or `jellyfin-api-key`, is stopped by that restart too, and
started again once the app is back. It sets `SuccessExitStatus = "SIGTERM"`, so being stopped counts as success. The
restart is the last thing it does, and its next run finds nothing to change ([0008](0008-restarts.md)).

### Recyclarr

Recyclarr is an exception. It has no API, so it only gets `recyclarr-ready`, which waits for the sync but does not
require it to succeed. The sync needs the internet, and Seerr should start without it.

## Considered Options

- Keep depending on internal services directly. This causes the problems above.
- Use one target with only the essential services. Someone has to judge what is essential for each app, and an app that
  needs anything else has to name that service again.
- Use one target with every service. The app's own settings services cannot wait for a target they are part of, so they
  would still have to name internal services.
- Make services `wantedBy` the target instead of `requiredBy`. A failed service would not block other apps, but they
  would also start after a failed setup. We want a dependency to have succeeded.
- Put a separate wait-for-API service in the target. It would have to run again after every restart of the app.
  `ExecStartPost` covers each restart.

## Consequences

Better:

- An app's services can be added, removed or reordered without touching other apps.
- Settings services cannot run while Nixflix restarts the app.
- There is one place per app that waits for the API.

Worse:

- One failed service blocks every app that depends on the target. For example, if `seerr-radarr.service` fails,
  Maintainerr does not start.
- Dependent apps start later, because they wait for all settings and not only the ones they need.
- Rerunning one service also restarts dependent apps and reruns their services. For example, reconfiguring Seerr's
  notifications restarts Maintainerr.
  - This is acceptable because 99% of reruns happen when rebuilding, not at runtime.
- Targets can form a dependency cycle between apps, which systemd breaks by dropping a job.
