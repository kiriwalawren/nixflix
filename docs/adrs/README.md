# Architecture Decision Records

An architecture decision record (ADR) explains one decision about how Nixflix is built: why it was needed, what we
chose, and what we turned down. ADRs are for contributors and are not part of the published documentation.

## When to write one

Write an ADR when a decision affects several modules, or when a contributor would otherwise have to work out the reasons
again. Fixes and changes within one module do not need one.

## How to write one

Create `NNNN-title-with-dashes.md` with the next free number and add it to the list below. Keep it to a page or two,
with these sections:

- Status: Proposed, Accepted, Deprecated, or Superseded by another ADR, with the date
- Context: the problem and what makes it hard
- Decision: what we do, in the active voice ("We will ...")
- Considered Options: what else we looked at, and why not
- Consequences: what gets better, and what gets worse

Numbers are never reused. If a decision is reversed, keep its ADR, mark it as superseded, and link to the new one.

The format is based on [Michael Nygard's](https://www.cognitect.com/blog/2011/11/15/documenting-architecture-decisions),
with Considered Options from [MADR](https://adr.github.io/madr/).

## How they are enforced

`adrs.nix`, `networking.nix` and `undeclared-items.nix` in `tests/unit-tests` check the apps, and a pull request cannot
be merged while they fail. Add a test there for each rule of a new ADR that can be tested. Rules that need judgement are
left to the author and reviewer.

## Decisions

- [0001: Two ready targets per app](0001-two-ready-targets-per-app.md) - Relevant for service ordering
- [0002: Secret options accept a value or a file](0002-secret-options.md) - For when you want to declare secrets
- [0003: Secrets never appear in command arguments](0003-command-line-security.md) - For when you want to access secrets
- [0004: How apps listen, connect and are reached](0004-app-networking.md) - When creating a new app
- [0005: How an app and its services are structured](0005-app-structure.md) - When creating a new app
- [0006: What happens to items that are not declared](0006-undeclared-items.md) - Relevant for all services of all apps
- [0007: Services in a target retry for at most two minutes](0007-bounded-retries.md) - For services that retry
- [0008: Restarting supporting services and their apps](0008-restarts.md) - For services that restart their app or run
  on a timer
