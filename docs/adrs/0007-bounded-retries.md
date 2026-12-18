# 0007: Services in a target retry for at most two minutes

## Status

Accepted, 2026-12-18.

## Context

[ADR 0001](0001-two-ready-targets-per-app.md) puts every setup and settings service in a target that other apps require,
so one failed service blocks them all. Some services fail for reasons outside the host, and a second attempt a few
seconds later would succeed:

- Prowlarr tests a FlareSolverr proxy over the internet before it creates it, also with `forceSave=true`.
- Seerr tests TheTVDB or TMDB before it saves its metadata providers.

`Restart=on-failure` retries them, but three systemd defaults make it unsafe on its own:

- With the default `RestartMode=normal`, the service passes through the failed state between attempts. Its first failure
  fails the target and every unit that requires it, and a later successful retry does not start them again.
- `RestartMode=direct` hides those failures, so dependent units wait. Restarts only stop at the start limit, which
  defaults to 5 starts in 10 seconds. With more than about two seconds between attempts it is never reached, and the
  service retries forever. Dependent units, and `nixos-rebuild switch`, wait with it.
- `Type=oneshot` has no start timeout by default, and our curl calls set none. A request that hangs makes one attempt
  last forever, so the service never fails and never retries.

## Decision

We will let a service in a target retry, but give up within two minutes.

A service that is `requiredBy` `<app>-api-ready.target` or `<app>-ready.target` and sets `Restart=` also sets:

| Setting                  | Why                                                   |
| ------------------------ | ----------------------------------------------------- |
| `RestartMode = "direct"` | Units that require the target wait instead of failing |
| `TimeoutStartSec`        | One attempt cannot hang                               |
| `startLimitBurst`        | The number of attempts                                |
| `startLimitIntervalSec`  | Longer than all attempts, so the limit is reached     |

The longest a service can block its target is `startLimitBurst × (TimeoutStartSec + RestartSec)`. It must be at most 120
seconds, and `startLimitIntervalSec` must be longer. Otherwise the interval expires before the last attempt and the
count starts again, so the service retries forever.

`prowlarr-indexer-proxies` uses two attempts of at most 25 seconds, 5 seconds apart, and gives up after a minute:

```nix
startLimitBurst = 2;
startLimitIntervalSec = 90;

serviceConfig = {
  Restart = "on-failure";
  RestartSec = 5;
  RestartMode = "direct";
  TimeoutStartSec = 25;
};
```

Retry only services that can fail for reasons outside the host. A service that fails because of the configuration fails
again on every attempt.

## Considered Options

- Do not retry. A short network outage during a rebuild then blocks dependent apps until someone restarts the service.
- Retry with the default `RestartMode=normal`. Dependent units fail on the first attempt and stay failed.
- Retry without a limit. A provider that stays unreachable blocks dependent apps and `nixos-rebuild switch` forever.
- Set `--max-time` on each curl call instead of `TimeoutStartSec`. Every call needs it, and the longest attempt is then
  the sum of all of them. `TimeoutStartSec` covers the whole attempt, including calls added later.

## Consequences

Better:

- A short outage of an external provider does not block dependent apps.
- A service that cannot succeed fails within two minutes, so `nixos-rebuild switch` reports it instead of hanging.

Worse:

- An attempt that would have succeeded slowly is killed. Prowlarr allows FlareSolverr's test up to 65 seconds, so a slow
  FlareSolverr uses up an attempt.
- A service killed by `TimeoutStartSec` stops halfway. Services that retry must reach the same result when run again.
