{
  lib,
  pkgs,
  cfg,
}:
let
  secrets = import ../../lib/secrets { inherit lib; };
  mkSecureCurl = import ../../lib/mk-secure-curl.nix { inherit lib pkgs; };

  credentials = secrets.mkJqSecretArgs { inherit (cfg) username password; };
in
{
  inherit credentials;

  baseUrl = "http://${cfg.connectionAddress}:${toString cfg.port}";

  # Spliced into a caller's script after BASE_URL is set. Defines cleanuparr_login, and
  # cleanuparr_request METHOD PATH, which sets BODY and reads the request body from stdin for POST and PUT.
  snippet = ''
    cleanuparr_login() {
      local response code
      response=$(${pkgs.jq}/bin/jq -n ${credentials.flagsString} \
          '{username: ${credentials.refs.username}, password: ${credentials.refs.password}}' \
        | ${
          mkSecureCurl null {
            url = "$BASE_URL/api/auth/login";
            method = "POST";
            headers."Content-Type" = "application/json";
            data = "@-";
            extraArgs = ''--max-time 25 -w "\n%{http_code}"'';
          }
        })
      code=$(echo "$response" | tail -n1)
      if [ "$code" != 200 ]; then
        echo "Failed to log in to Cleanuparr (HTTP $code): $(echo "$response" | sed '$d' | ${pkgs.jq}/bin/jq -r '.detail // .title // "no details"' 2>/dev/null)" >&2
        exit 1
      fi
      TOKEN=$(echo "$response" | sed '$d' | ${pkgs.jq}/bin/jq -r '.tokens.accessToken // empty')
      if [ -z "$TOKEN" ]; then
        echo "Cleanuparr asked for a second factor. Turn off two-factor authentication for Nixflix's account." >&2
        exit 1
      fi
    }

    cleanuparr_request() {
      local method="$1" path="$2" response code
      local args=(-s --max-time 25 -X "$method" -w "\n%{http_code}")
      if [ "$method" = POST ] || [ "$method" = PUT ]; then
        args+=(-H "Content-Type: application/json" --data-binary @-)
      fi
      response=$(${pkgs.curl}/bin/curl "''${args[@]}" \
        -H @<(printf 'Authorization: Bearer %s\n' "$TOKEN") "$BASE_URL$path")
      code=$(echo "$response" | tail -n1)
      BODY=$(echo "$response" | sed '$d')
      if [ "$code" -lt 200 ] || [ "$code" -ge 300 ]; then
        echo "Cleanuparr rejected $method $path (HTTP $code): $(echo "$BODY" | ${pkgs.jq}/bin/jq -r '.detail // .title // "no details"' 2>/dev/null)" >&2
        exit 1
      fi
    }
  '';
}
