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
