{
  lib,
  pkgs,
  cfg,
}:
let
  secrets = import ../../lib/secrets { inherit lib; };
  mkSecureCurl = import ../../lib/mk-secure-curl.nix { inherit lib pkgs; };

  credentials = secrets.mkJqSecretArgs { inherit (cfg) username password; };
  baseUrl = "http://${cfg.connectionAddress}:${toString cfg.port}";
in
rec {
  inherit baseUrl credentials;

  # The *arr types Cleanuparr supports, and the version its UI offers for each
  arrVersions = {
    sonarr = 4;
    radarr = 6;
    lidarr = 3;
    readarr = 0.4;
    whisparr = 3;
    sportarr = 3;
    lazylibrarian = 1;
    chaptarr = 0.9;
  };

  # A command that prints `value` as JSON, with its `_secret` references read from their files
  json =
    name: value:
    let
      nested = secrets.mkNestedJqSecretArgs value;
      file = pkgs.writeText "cleanuparr-${name}.json" (builtins.toJSON (secrets.stripSecretRefs value));
    in
    if nested.hasSecrets then
      "${pkgs.jq}/bin/jq -c ${nested.flagsString} ${lib.escapeShellArg (lib.concatStringsSep " | " nested.assignments)} ${file}"
    else
      "${pkgs.coreutils}/bin/cat ${file}";

  # The script of a settings service, logged in to Cleanuparr
  script = body: ''
    set -euo pipefail

    BASE_URL="${baseUrl}"
    ${snippet}

    ${body}
  '';

  settingsOption =
    {
      what,
      service,
      endpoint,
      example ? { },
    }:
    lib.mkOption {
      inherit ((pkgs.formats.json { })) type;
      default = { };
      inherit example;
      description = ''
        Cleanuparr's ${what} settings, as its API names them. Run
        `curl -H "X-Api-Key: <key>" http://127.0.0.1:11011${endpoint}` to see them, with
        `nixflix.cleanuparr.apiKey`. A value can be `{ _secret = /path/to/file; }`.

        Settings that are not declared get Cleanuparr's default, so a change made in its UI is undone the
        next time `${service}` runs.
      '';
    };

  # Spliced into a caller's script after BASE_URL is set. Defines cleanuparr_request METHOD PATH,
  # which sets BODY and reads the request body from stdin for POST and PUT.
  snippet = ''
    cleanuparr_request() {
      local method="$1" path="$2" response code
      local args=(--max-time 25 -X "$method" -w "\n%{http_code}")
      if [ "$method" = POST ] || [ "$method" = PUT ]; then
        args+=(-H "Content-Type: application/json" --data-binary @-)
      fi
      response=$(${
        mkSecureCurl cfg.apiKey {
          url = "$BASE_URL$path";
          extraArgs = ''"''${args[@]}"'';
        }
      })
      code=$(echo "$response" | tail -n1)
      BODY=$(echo "$response" | sed '$d')
      if [ "$code" -lt 200 ] || [ "$code" -ge 300 ]; then
        echo "Cleanuparr rejected $method $path (HTTP $code): $(echo "$BODY" | ${pkgs.jq}/bin/jq -r '.detail // .title // "no details"' 2>/dev/null)" >&2
        exit 1
      fi
    }
  '';
}
