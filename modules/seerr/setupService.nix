{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  secrets = import ../../lib/secrets { inherit lib; };
  inherit (config) nixflix;
  cfg = nixflix.seerr;

  mkSecureCurl = import ../../lib/mk-secure-curl.nix { inherit lib pkgs; };

  cookieFile = "/run/seerr/auth-cookie";
  librarySync = import ./librarySync.nix { inherit lib pkgs cfg; };
  baseUrl = "http://${cfg.connectionAddress}:${toString cfg.port}";
  jqSetupSecrets = secrets.mkJqSecretArgs { password = cfg.jellyfin.adminPassword; };
in
{
  config = mkIf (nixflix.enable && cfg.enable) {
    systemd.services.seerr-setup = {
      description = "Complete Seerr initial setup with Jellyfin";
      after = [
        "seerr.service"
      ]
      ++ optionals nixflix.jellyfin.enable [
        "jellyfin-setup-wizard.service"
        "jellyfin-libraries.service"
      ];
      requires = [
        "seerr.service"
      ]
      ++ optionals nixflix.jellyfin.enable [
        "jellyfin-setup-wizard.service"
        "jellyfin-libraries.service"
      ];
      before = [ "seerr-api-ready.target" ];
      requiredBy = [ "seerr-api-ready.target" ];
      wantedBy = [ "multi-user.target" ];

      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };

      script = ''
        set -euo pipefail

        BASE_URL="${baseUrl}"

        # Check if already initialized
        STATUS_RESPONSE=$(${pkgs.curl}/bin/curl -s "$BASE_URL/api/v1/settings/public")
        IS_INITIALIZED=$(echo "$STATUS_RESPONSE" | ${pkgs.jq}/bin/jq -r '.initialized // false')

        if [ "$IS_INITIALIZED" = "true" ]; then
          ADMIN_HTTP_CODE=$(${
            mkSecureCurl cfg.apiKey {
              url = "$BASE_URL/api/v1/settings/main";
              extraArgs = ''-o /dev/null -w "%{http_code}"'';
            }
          })

          if [ "$ADMIN_HTTP_CODE" = "200" ]; then
            echo "Seerr is already initialized"
            exit 0
          fi

          echo "Seerr is initialized but its database has no admin user (HTTP $ADMIN_HTTP_CODE); re-running setup..."
        fi

        echo "Running initial setup..."

        # Step 1: Connect to Jellyfin (this creates the session cookie)
        SETUP_PAYLOAD=$(${pkgs.jq}/bin/jq -n \
          ${jqSetupSecrets.flagsString} \
          --arg username "${cfg.jellyfin.adminUsername}" \
          --arg hostname "${cfg.jellyfin.hostname}" \
          --arg port "${toString cfg.jellyfin.port}" \
          --arg useSsl "${boolToString cfg.jellyfin.useSsl}" \
          --arg urlBase "${cfg.jellyfin.urlBase}" \
          --arg email "${cfg.jellyfin.adminUsername}" \
          --arg serverType "${toString cfg.jellyfin.serverType}" \
          '{
            username: $username,
            password: ${jqSetupSecrets.refs.password},
            hostname: $hostname,
            port: ($port | tonumber),
            useSsl: ($useSsl == "true"),
            urlBase: $urlBase,
            email: $email,
            serverType: ($serverType | tonumber)
          }')

        echo "Connecting to Jellyfin..."
        SETUP_RESPONSE=$(umask 077; printf '%s' "$SETUP_PAYLOAD" | ${
          mkSecureCurl null {
            url = "$BASE_URL/api/v1/auth/jellyfin";
            method = "POST";
            headers."Content-Type" = "application/json";
            data = "@-";
            extraArgs = ''-c "${cookieFile}" -w "\n%{http_code}"'';
          }
        })

        SETUP_HTTP_CODE=$(echo "$SETUP_RESPONSE" | tail -n1)
        SETUP_BODY=$(echo "$SETUP_RESPONSE" | head -n-1)

        if [ "$SETUP_HTTP_CODE" != "200" ] && [ "$SETUP_HTTP_CODE" != "201" ]; then
          SETUP_ERROR=$(echo "$SETUP_BODY" | ${pkgs.jq}/bin/jq -r '.error // empty')

          if [ "$SETUP_ERROR" = "Jellyfin hostname already configured" ]; then
            # Seerr persists the hostname before later steps run; retry without it to re-login.
            echo "Jellyfin hostname already configured from a previous run; retrying login..."
            RETRIED_LOGIN=1
            RETRY_PAYLOAD=$(echo "$SETUP_PAYLOAD" | ${pkgs.jq}/bin/jq 'del(.hostname)')

            SETUP_RESPONSE=$(umask 077; printf '%s' "$RETRY_PAYLOAD" | ${
              mkSecureCurl null {
                url = "$BASE_URL/api/v1/auth/jellyfin";
                method = "POST";
                headers."Content-Type" = "application/json";
                data = "@-";
                extraArgs = ''-c "${cookieFile}" -w "\n%{http_code}"'';
              }
            })

            SETUP_HTTP_CODE=$(echo "$SETUP_RESPONSE" | tail -n1)
            SETUP_BODY=$(echo "$SETUP_RESPONSE" | head -n-1)
          fi
        fi

        if [ "$SETUP_HTTP_CODE" != "200" ] && [ "$SETUP_HTTP_CODE" != "201" ]; then
          echo "Failed to connect to Jellyfin (HTTP $SETUP_HTTP_CODE)" >&2
          echo "$SETUP_BODY" >&2
          exit 1
        fi

        echo "Successfully connected to Jellyfin"

        # A login that creates the admin user resets Seerr's Jellyfin hostname to the (omitted) one.
        if [ "''${RETRIED_LOGIN:-0}" = "1" ]; then
          JELLYFIN_SETTINGS=$(echo "$SETUP_PAYLOAD" | ${pkgs.jq}/bin/jq '{ip: .hostname, port, useSsl, urlBase}')
          JELLYFIN_HTTP_CODE=$(${pkgs.curl}/bin/curl -s -o /dev/null -w "%{http_code}" -X POST \
            -b "${cookieFile}" \
            -H "Content-Type: application/json" \
            -d "$JELLYFIN_SETTINGS" \
            "$BASE_URL/api/v1/settings/jellyfin")

          if [ "$JELLYFIN_HTTP_CODE" != "200" ]; then
            echo "Failed to restore Jellyfin connection settings (HTTP $JELLYFIN_HTTP_CODE)" >&2
            exit 1
          fi
        fi

        # Step 2: Fetch and enable libraries BEFORE sync
        source ${librarySync { extraArgs = ''-b "${cookieFile}"''; }}

        # Step 3: Complete initialization steps
        echo "Initializing settings..."
        INIT_RESPONSE=$(${pkgs.curl}/bin/curl -s -X POST \
          -b "${cookieFile}" \
          -H "Content-Type: application/json" \
          -w "\n%{http_code}" \
          "$BASE_URL/api/v1/settings/initialize")

        INIT_HTTP_CODE=$(echo "$INIT_RESPONSE" | tail -n1)
        if [ "$INIT_HTTP_CODE" != "200" ] && [ "$INIT_HTTP_CODE" != "201" ] && [ "$INIT_HTTP_CODE" != "204" ]; then
          echo "Failed to initialize settings (HTTP $INIT_HTTP_CODE)" >&2
          echo "$INIT_RESPONSE" | head -n-1 >&2
          exit 1
        fi

        echo "Setting locale..."
        LOCALE_RESPONSE=$(${pkgs.curl}/bin/curl -s -X POST \
          -b "${cookieFile}" \
          -H "Content-Type: application/json" \
          -d '{"locale":"en"}' \
          -w "\n%{http_code}" \
          "$BASE_URL/api/v1/settings/main")

        LOCALE_HTTP_CODE=$(echo "$LOCALE_RESPONSE" | tail -n1)
        if [ "$LOCALE_HTTP_CODE" != "200" ] && [ "$LOCALE_HTTP_CODE" != "201" ] && [ "$LOCALE_HTTP_CODE" != "204" ]; then
          echo "Failed to set locale (HTTP $LOCALE_HTTP_CODE)" >&2
          echo "$LOCALE_RESPONSE" | head -n-1 >&2
          exit 1
        fi

        echo "Syncing with Jellyfin..."
        SYNC_RESPONSE=$(${pkgs.curl}/bin/curl -s -X POST \
          -b "${cookieFile}" \
          -H "Content-Type: application/json" \
          -w "\n%{http_code}" \
          "$BASE_URL/api/v1/settings/jellyfin/sync")

        SYNC_HTTP_CODE=$(echo "$SYNC_RESPONSE" | tail -n1)
        if [ "$SYNC_HTTP_CODE" != "200" ] && [ "$SYNC_HTTP_CODE" != "201" ] && [ "$SYNC_HTTP_CODE" != "204" ]; then
          # Non-fatal: Jellyseerr may return 500 on first sync if the scan job
          # hasn't initialized yet. The sync runs on schedule regardless.
          echo "Warning: Jellyfin sync returned HTTP $SYNC_HTTP_CODE, continuing..."
          echo "$SYNC_RESPONSE" | head -n-1
        fi

        echo "Seerr setup completed successfully"
      '';
    };
  };
}
