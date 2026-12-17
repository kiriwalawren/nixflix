# Contributing to Nixflix

Thanks for helping out! This guide covers how to set up, what to follow while coding, and what to do before opening a
pull request.

## Getting started

You need [Nix](https://nixos.org/download/) with [flakes enabled](https://wiki.nixos.org/wiki/Flakes), on `x86_64-linux`
or `aarch64-linux`. The VM tests also need KVM.

1. Fork the repository, clone your fork, and create a branch.

1. Enter the development shell, which contains the formatters and other tools:

   ```bash
   nix develop
   ```

1. Run the unit tests to check that everything works:

   ```bash
   nix build -L .#checks.x86_64-linux.unit-tests
   ```

The commands in this guide use `x86_64-linux`. Replace it with `aarch64-linux` if that is your system.

Nix ignores files that Git does not know about. Run `git add` on new files before you build or test.

### Where things are

| Path       | Contents                                                                 |
| ---------- | ------------------------------------------------------------------------ |
| `modules/` | The NixOS modules, with one file or folder per app                       |
| `lib/`     | Helpers shared between modules, such as those for secrets and networking |
| `pkgs/`    | Packages that Nixflix builds itself                                      |
| `tests/`   | Unit tests and VM tests                                                  |
| `docs/`    | The documentation site, and the ADRs in `docs/adrs/`                     |

## Follow the ADRs

Architecture decision records (ADRs) describe how Nixflix is built and why. **Every change must follow all of them.**
Before you start, go through the [list of ADRs](docs/adrs/README.md#decisions) and read the ones that apply.

The unit tests check many of these rules. A failing `adr-*` test names the ADR to read. Fix your change, not the test.
Passing tests are not proof that you followed every ADR, because some rules need judgement. Check those yourself before
asking for a review.

If an ADR gets in the way of your change, say so in an issue or in your pull request instead of working around it. The
[ADR guide](docs/adrs/README.md) explains when and how to write a new one.

## Test your change

Add or update tests for what you change. New files in `tests/unit-tests/` and `tests/vm-tests/` are picked up
automatically.

Run the unit tests, and the VM tests for the apps you changed:

```bash
nix build -L .#checks.x86_64-linux.unit-tests
nix build -L .#checks.x86_64-linux.sonarr-basic
```

`nix flake check` runs everything, including every VM test, so it takes a while. CI runs all of the checks on your pull
request too.

The [testing guide](tests/README.md) explains how to list, write and debug tests.

## Update the documentation

The option reference is generated from the option descriptions in the modules. If you change anything in `docs/` or an
option's description, preview the site at <http://localhost:8000>:

```bash
nix run .#docs-serve
```

## Before you open a pull request

**Always run `nix fmt`**, and commit what it changes. CI fails on unformatted code.

Then open the pull request and fill in the [template](.github/pull_request_template.md). Go through its checklist before
asking for a review.
