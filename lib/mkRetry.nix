# Retries a script snippet, see docs/adrs/0007-bounded-retries.md.
# Each attempt runs in a subshell with `set -e`, outside an `if`, where bash would ignore `set -e`.
{ lib }:
{
  what,
  attempts ? 2,
  delaySec ? 5,
}:
snippet:
let
  n = toString attempts;
  delay = toString delaySec;
in
''
  for _nixflix_retry in $(seq 1 ${n}); do
    set +e
    (
      set -e
      ${snippet}
    )
    _nixflix_retry_status=$?
    set -e
    if [ "$_nixflix_retry_status" -eq 0 ]; then
      break
    fi
    if [ "$_nixflix_retry" -eq ${n} ]; then
      echo ${lib.escapeShellArg "Failed to ${what} after ${n} attempts"} >&2
      exit 1
    fi
    echo "Attempt $_nixflix_retry to "${lib.escapeShellArg what}" failed, retrying in ${delay} seconds..." >&2
    sleep ${delay}
  done
''
