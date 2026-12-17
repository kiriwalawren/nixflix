# ExecStartPost of an app's own service, so the app only counts as started once its API answers
{ pkgs }:
{
  app,
  name,
  url,
  seconds ? 120,
}:
pkgs.writeShellScript "${app}-wait-for-api" ''
  echo "Waiting for ${name}'s API..."
  for _ in {1..${toString seconds}}; do
    if ${pkgs.curl}/bin/curl -sf --max-time 10 -o /dev/null "${url}"; then
      exit 0
    fi
    sleep 1
  done
  echo "Timeout waiting for ${name}'s API" >&2
  exit 1
''
