{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  ready = import ../../lib/readyTargets.nix { app = "cleanuparr"; };
  mkSecureCurl = import ../../lib/mk-secure-curl.nix { inherit lib pkgs; };
  cfg = config.nixflix.cleanuparr;
  api = import ./api.nix { inherit lib pkgs cfg; };
in
{
  config = mkIf (config.nixflix.enable && cfg.enable) {
    systemd.services.cleanuparr-account = ready.mkSetupService {
      description = "Create Cleanuparr's account";

      script = ''
        set -euo pipefail

        BASE_URL="${api.baseUrl}"
        ${api.snippet}

        SETUP_COMPLETED=$(${pkgs.curl}/bin/curl -sf --max-time 25 "$BASE_URL/api/auth/status" \
          | ${pkgs.jq}/bin/jq -r '.setupCompleted')

        if [ "$SETUP_COMPLETED" != true ]; then
          echo "Creating Cleanuparr's account..."
          CODE=$(${pkgs.jq}/bin/jq -n ${api.credentials.flagsString} \
              '{username: ${api.credentials.refs.username}, password: ${api.credentials.refs.password}}' \
            | ${
              mkSecureCurl null {
                url = "$BASE_URL/api/auth/setup/account";
                method = "POST";
                headers."Content-Type" = "application/json";
                data = "@-";
                extraArgs = ''--max-time 25 -o /dev/null -w "%{http_code}"'';
              }
            })
          # 409: an earlier run created the account but did not complete the setup
          if [ "$CODE" != 201 ] && [ "$CODE" != 409 ]; then
            echo "Failed to create Cleanuparr's account (HTTP $CODE)" >&2
            exit 1
          fi

          ${pkgs.curl}/bin/curl -sf --max-time 25 -X POST -o /dev/null "$BASE_URL/api/auth/setup/complete"
        fi

        cleanuparr_request GET /api/account
        echo "Cleanuparr accepts the API key"
      '';
    };
  };
}
