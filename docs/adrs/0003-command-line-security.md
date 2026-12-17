# 0003: Secrets never appear in command arguments

## Status

Accepted, 2026-12-17.

In use since [#77](https://github.com/kiriwalawren/nixflix/pull/77), which resolved
[#67](https://github.com/kiriwalawren/nixflix/issues/67). This record was written later, together
with fixes for the scripts that did not follow it.

## Context

[0002](0002-secret-options.md) keeps secrets in files that only some users can read. Our services
read those files and pass the secrets on to programs such as `curl` and `jq`.

Linux shows the arguments of every running program in
[`/proc/<pid>/cmdline`](https://man7.org/linux/man-pages/man5/proc_pid_cmdline.5.html), and by
default every user can read them. `ps` prints the same information. A secret in an argument is
exposed for as long as the program runs.

A shell variable does not help. The shell replaces `"$PASSWORD"` with its value before it starts the
program.

## Decision

We will never pass a secret that was read from a file, or anything built from it, as an argument to
a program.

```bash
# Wrong: the password is in the arguments of both jq and curl
PAYLOAD=$(jq -n --arg password "$(cat /run/secrets/password)" '{password: $password}')
curl -d "$PAYLOAD" "$URL"

# Right: jq reads the file, and curl reads the body from stdin
PAYLOAD=$(jq -n --rawfile password /run/secrets/password '{password: ($password | rtrimstr("\n"))}')
printf '%s' "$PAYLOAD" | curl -d @- "$URL"
```

In Nixflix, use the helpers instead of writing this by hand:

| Need                                                             | Use                                                                                                                  |
| ---------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------- |
| An API key in a request header                                   | `mkSecureCurl`                                                                                                       |
| Secrets in JSON, when the fields are known                       | `mkJqSecretArgs`                                                                                                     |
| Secrets in JSON, at any depth                                    | `mkNestedJqSecretArgs`, with `stripSecretRefs` for the rest                                                          |
| A request body that contains a secret                            | `mkSecureCurl` with `data = "@-"` and the body on stdin, or `data = "$PAYLOAD"`, which it writes to a private file   |
| A secret that is only known while running, such as a login token | `<(printf '%s' "$TOKEN")` where the program accepts a file, such as `curl -H @<(...)` or `jq --rawfile token <(...)` |
| A secret in a shell variable                                     | `toShellValue`, only in an assignment or a here-document                                                             |
| A secret for a long-running service                              | `LoadCredential`, or an `EnvironmentFile` if the app only reads environment variables                                |
| A file that will contain a secret                                | Create it with `mktemp` or under `umask 077`. Running `chmod` afterwards leaves it readable for a moment             |

`printf` and `echo` may be given a secret, because they are part of the shell and do not start a
program. `mkSecureCurl` protects the API key and the body, but its `url`, `headers` and `extraArgs`
are ordinary arguments.

Request bodies, and responses that can repeat a secret, are not written to the log. Print only the
error message, without the path and query of any URL in it.

Plain-string secrets are not covered. They are in the store, where every user can already read them.

## Considered Options

- Pass secrets in environment variables. Other users cannot read them, but every child process
  inherits them, and
  [systemd advises against it](https://www.freedesktop.org/software/systemd/man/latest/systemd.exec.html#Environment).
  We only do this for apps that offer no other way.
- Mount `/proc` with `hidepid`, so users only see their own processes. This changes the user's whole
  system, and would leave everyone who does not set it exposed.

## Consequences

Better:

- Reviewers have one rule to check.
- `tests/vm-tests/command-line-security.nix` records every command that runs while Nixflix
  configures itself, and fails if one of them contains a secret.

Worse:

- Scripts are harder to read than a plain `curl -d "$PAYLOAD"`.
- `mkSecureCurl` needs curl 8.3 or newer.
- The test only covers the apps and settings it enables. A new app has to be added to it. It also
  cannot recognise secrets that an app creates itself, such as login tokens.
