# 0007: Services in a target retry for at most two minutes

## Status

Accepted, 2026-12-18.

## Context

[ADR 0001](0001-two-ready-targets-per-app.md) puts every setup and settings service in a target that other apps require,
so one failed service blocks them all. Some services fail for reasons outside the host, and a second attempt a few
seconds later would succeed:

- Prowlarr tests a FlareSolverr proxy over the internet before it creates it, also with `forceSave=true`.
- Seerr tests TheTVDB or TMDB before it saves its metadata providers.

systemd cannot retry these safely:

- `Restart=` is bounded only by the start limit, and the start limit counts every start of the unit, not just retries:
  manual `systemctl restart`s, and starts caused by restarting a unit it depends on
  ([systemd.unit(5)](https://www.freedesktop.org/software/systemd/man/latest/systemd.unit.html#StartLimitIntervalSec=interval):
  "they apply to all kinds of starts (including manual), not just those triggered by the Restart= logic"). Two restarts
  of units Seerr depends on used up a limit of two attempts, and the next start failed Seerr's and Maintainerr's
  targets.
- `Type=oneshot` has no start timeout by default, and a curl call without `--max-time` can hang, so one attempt can last
  forever.

## Decision

We will retry in the script, and give up within two minutes.

A service that is `requiredBy` `<app>-api-ready.target` or `<app>-ready.target`:

- Does not set `Restart=`.
- Retries the part that can fail for outside reasons with `lib/mkRetry.nix`, and sets `TimeoutStartSec` to at most 120
  seconds. It covers every attempt.
- Sets `--max-time` on the calls it retries, less than `TimeoutStartSec`, so a stalled attempt fails with curl's error
  in the log and leaves time for the next one.

The service stays activating between attempts, so units that require its target wait instead of failing. Without
`Restart=`, the start limit is systemd's default of 5 starts in 10 seconds, the same as every other service.

`prowlarr-indexer-proxies` retries its whole script twice, 5 seconds apart, with up to 25 seconds per request:

```nix
serviceConfig = {
  Type = "oneshot";
  RemainAfterExit = true;
  TimeoutStartSec = 90;
};

script = mkRetry { what = "configure Prowlarr indexer proxies"; } ''
  # ... curl -Sf --max-time 25 "$BASE_URL/indexerProxy?forceSave=true"
'';
```

Retry only services that can fail for reasons outside the host. A service that fails because of the configuration fails
again on every attempt.

## Considered Options

- Do not retry. A short network outage during a rebuild then blocks dependent apps until someone restarts the service.
- `Restart=on-failure` with `RestartMode=direct` and a start limit of a few starts. We used this first. Since the limit
  counts every start, restarting the app or a unit it depends on uses up the attempts, and the next start fails the
  target with `start-limit-hit`.
- `Restart=` with `systemctl reset-failed` in `ExecStartPost`, so only failures in a row count. It calls back into
  systemd while it starts the unit, and hides the rule in a side effect.
- Retry only the request that fails. A request that times out may still be saved, and retrying a create then creates it
  twice. Retrying from the start reads the current state again.
- Run each attempt from a separate script file. The tests that check scripts against these ADRs would no longer see it.
- `--max-time` alone, without `TimeoutStartSec`. Every call needs it, and the longest run is the sum of all of them.

## Consequences

Better:

- A short outage of an external provider does not block dependent apps.
- Restarts of a service, or of units it depends on, no longer use up its retries.
- A service that cannot succeed fails within two minutes, so `nixos-rebuild switch` reports it instead of hanging.

Worse:

- An attempt that would have succeeded slowly is cut off. Prowlarr allows FlareSolverr's test up to 65 seconds, so a
  slow FlareSolverr uses up an attempt.
- `TimeoutStartSec` can kill a service halfway, after some changes and before others. Retried code must read the current
  state and apply what is missing, so the next run finishes the job.
