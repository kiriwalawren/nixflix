# 0002: Secret options accept a value or a file

## Status

Accepted, 2026-12-17.

In use since [#56](https://github.com/kiriwalawren/nixflix/pull/56). This record was written later.

## Context

Nixflix needs many secrets: API keys, passwords, and addresses that contain a key. Nix copies option
values into its store, and
[every user on the system can read the store](https://nix.dev/manual/nix/latest/store/secrets). A
secret written directly in the configuration is therefore not secret on that machine.

The usual answer is to keep the secret in a file outside the store and only put its path in the
configuration. Users create those files in different ways, such as sops-nix, agenix, or by hand.
Some only want to try Nixflix out and do not need this protection yet.

## Decision

We will let every option that can hold a secret accept either the value or a path to a file that
contains it.

```nix
apiKey = "visible-to-every-user";
apiKey._secret = "/run/secrets/sonarr-api-key";
```

1. Options that can hold a secret are declared with `mkSecretOption`, or `mkOneOrMoreSecretsOption`
   when they take one or more values. Both are in `lib/secrets`. This includes usernames, webhook
   addresses, and URLs that can contain a key.
1. We do not add separate options such as `apiKeyFile`.
1. Nixflix only needs a path. It does not depend on a secret manager, or know which one created the
   file.
1. Plain strings stay allowed. Both functions add a warning about the store to the option's
   documentation.
1. Code never uses such an option as a string, because it may be a path. It uses the helpers in
   `lib/secrets`, which handle both forms. [0003](0003-command-line-security.md) explains which
   helper to use when.
1. JSON generated from options goes through `stripSecretRefs` first. The secrets are added when the
   service runs.
1. Trailing newlines in a secret file are ignored, because most editors add one.

## Considered Options

- Accept only plain strings. Every secret would be readable by every user.
- Add a second option for the file, such as `apiKeyFile`. Each secret needs two options and a check
  that only one is set. It also does not work for free-form settings, where Nixflix does not know
  the option names.
- Accept only files. This is the safest, but makes a first try harder and gets in the way of tests.
- Build on one secret manager. Users of any other one would be left out.

## Consequences

Better:

- Users learn one pattern, and it works at any depth, including in free-form settings.
- Any secret manager works.
- The warning and the example are in the documentation of every secret option.

Worse:

- Users can still put a secret in the store. We only warn about it.
- The option type cannot stop a contributor from using the value the wrong way.
- A wrong path is only noticed when the service runs, not when the system is built.
