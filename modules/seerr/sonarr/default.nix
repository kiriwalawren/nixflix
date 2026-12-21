{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  ready = import ../../../lib/readyTargets.nix { app = "seerr"; };
  secrets = import ../../../lib/secrets { inherit lib; };
  inherit (config) nixflix;
  cfg = nixflix.seerr;
  mkSecureCurl = import ../../../lib/mk-secure-curl.nix { inherit lib pkgs; };
  baseUrl = "http://${cfg.connectionAddress}:${toString cfg.port}";

  sanitizeName = name: builtins.replaceStrings [ " " "-" ] [ "_" "_" ] name;

  recyclarrProfiles = optionals nixflix.recyclarr.enable nixflix.recyclarr.cleanupUnmanagedProfiles.managedProfiles;

  firstProfile =
    anime:
    let
      isAnime = ''.name | ascii_downcase | contains("anime")'';
      match = if anime then isAnime else "${isAnime} | not";
    in
    escapeShellArgs [
      "--argjson"
      "recyclarr"
      (builtins.toJSON recyclarrProfiles)
      "-c"
      "[(.profiles[] | select(.name | IN($recyclarr[])) | select(${match})), (.profiles[] | select(${match})), .profiles[0]] | first"
    ];

  mkSonarrConfigScript =
    sonarrName: sonarrCfg:
    let
      jqSonarrSecrets = secrets.mkJqSecretArgs {
        apiKey._secret = "/run/credentials/seerr-sonarr.service/sonarr-${sanitizeName sonarrName}-apikey";
      };
    in
    ''
      echo "Configuring Sonarr instance: ${sonarrName}"

      # Test connection and get profiles
      TEST_PAYLOAD=$(${pkgs.jq}/bin/jq -n \
        ${jqSonarrSecrets.flagsString} \
        --arg hostname "${sonarrCfg.hostname}" \
        --arg port "${toString sonarrCfg.port}" \
        --arg useSsl "${boolToString sonarrCfg.useSsl}" \
        --arg baseUrl "${sonarrCfg.baseUrl}" \
        '{
          hostname: $hostname,
          port: ($port | tonumber),
          apiKey: ${jqSonarrSecrets.refs.apiKey},
          useSsl: ($useSsl == "true"),
          baseUrl: $baseUrl
        }')

      echo "Testing Sonarr connection..."
      TEST_RESPONSE=$(printf '%s' "$TEST_PAYLOAD" | ${
        mkSecureCurl cfg.apiKey {
          url = "$BASE_URL/api/v1/settings/sonarr/test";
          method = "POST";
          headers."Content-Type" = "application/json";
          data = "@-";
          extraArgs = ''--max-time 30 -w "\n%{http_code}"'';
        }
      })

      TEST_HTTP_CODE=$(echo "$TEST_RESPONSE" | tail -n1)
      TEST_BODY=$(echo "$TEST_RESPONSE" | sed '$d')

      if [ "$TEST_HTTP_CODE" != "200" ]; then
        echo "Sonarr connection test failed (HTTP $TEST_HTTP_CODE)" >&2
        echo "$TEST_BODY" >&2
        exit 1
      fi

      echo "Sonarr connection successful"

      # Auto-detect profile ID from profile name
      ${
        if sonarrCfg.activeProfileName != null then
          ''
            PROFILE_ID=$(echo "$TEST_BODY" | ${pkgs.jq}/bin/jq -r \
              --arg name ${escapeShellArg sonarrCfg.activeProfileName} '.profiles[] | select(.name == $name) | .id')
            PROFILE_NAME="${sonarrCfg.activeProfileName}"
          ''
        else
          ''
            PROFILE=$(echo "$TEST_BODY" | ${pkgs.jq}/bin/jq ${firstProfile false})
            PROFILE_ID=$(echo "$PROFILE" | ${pkgs.jq}/bin/jq -r '.id')
            PROFILE_NAME=$(echo "$PROFILE" | ${pkgs.jq}/bin/jq -r '.name')
          ''
      }

      if [ -z "$PROFILE_ID" ] || [ "$PROFILE_ID" = "null" ]; then
        echo "Could not find quality profile${
          if sonarrCfg.activeProfileName != null then " '${sonarrCfg.activeProfileName}'" else ""
        }" >&2
        echo "Available profiles:" >&2
        echo "$TEST_BODY" | ${pkgs.jq}/bin/jq -r '.profiles[] | "  - \(.name)"' >&2
        exit 1
      fi

      echo "Using quality profile: $PROFILE_NAME (ID: $PROFILE_ID)"

      # Auto-detect anime profile ID if specified
      ${
        if sonarrCfg.activeAnimeProfileName != null then
          ''
            ANIME_PROFILE_ID=$(echo "$TEST_BODY" | ${pkgs.jq}/bin/jq -r \
              --arg name ${escapeShellArg sonarrCfg.activeAnimeProfileName} '.profiles[] | select(.name == $name) | .id')
            ANIME_PROFILE_NAME="${sonarrCfg.activeAnimeProfileName}"

            if [ -z "$ANIME_PROFILE_ID" ] || [ "$ANIME_PROFILE_ID" = "null" ]; then
              echo "Warning: Could not find anime quality profile '${sonarrCfg.activeAnimeProfileName}', using regular profile" >&2
              ANIME_PROFILE_ID="$PROFILE_ID"
              ANIME_PROFILE_NAME="$PROFILE_NAME"
            else
              echo "Using anime quality profile: $ANIME_PROFILE_NAME (ID: $ANIME_PROFILE_ID)"
            fi
          ''
        else
          ''
            ANIME_PROFILE=$(echo "$TEST_BODY" | ${pkgs.jq}/bin/jq ${firstProfile true})
            ANIME_PROFILE_ID=$(echo "$ANIME_PROFILE" | ${pkgs.jq}/bin/jq -r '.id')
            ANIME_PROFILE_NAME=$(echo "$ANIME_PROFILE" | ${pkgs.jq}/bin/jq -r '.name')
            echo "Using anime quality profile: $ANIME_PROFILE_NAME (ID: $ANIME_PROFILE_ID)"
          ''
      }

      # Check if server already exists
      EXISTING_SERVERS=$(${mkSecureCurl cfg.apiKey { url = "$BASE_URL/api/v1/settings/sonarr"; }})

      EXISTING_ID=$(echo "$EXISTING_SERVERS" | ${pkgs.jq}/bin/jq -r \
        --arg name ${escapeShellArg sonarrName} '.[] | select(.name == $name) | .id')

      # Build server configuration
      SERVER_CONFIG=$(${pkgs.jq}/bin/jq -n \
        ${jqSonarrSecrets.flagsString} \
        --arg name "${sonarrName}" \
        --arg hostname "${sonarrCfg.hostname}" \
        --arg port "${toString sonarrCfg.port}" \
        --arg useSsl "${boolToString sonarrCfg.useSsl}" \
        --arg baseUrl "${sonarrCfg.baseUrl}" \
        --arg profileId "$PROFILE_ID" \
        --arg profileName "$PROFILE_NAME" \
        --arg directory "${sonarrCfg.activeDirectory}" \
        --arg animeProfileId "$ANIME_PROFILE_ID" \
        --arg animeProfileName "$ANIME_PROFILE_NAME" \
        --arg animeDirectory "${sonarrCfg.activeAnimeDirectory}" \
        --arg seriesType "${sonarrCfg.seriesType}" \
        --arg animeSeriesType "${sonarrCfg.animeSeriesType}" \
        --arg enableSeasonFolders "${boolToString sonarrCfg.enableSeasonFolders}" \
        --arg is4k "${boolToString sonarrCfg.is4k}" \
        --arg isDefault "${boolToString sonarrCfg.isDefault}" \
        --arg externalUrl "${sonarrCfg.externalUrl}" \
        --arg syncEnabled "${boolToString sonarrCfg.syncEnabled}" \
        --arg preventSearch "${boolToString sonarrCfg.preventSearch}" \
        '{
          name: $name,
          hostname: $hostname,
          port: ($port | tonumber),
          apiKey: ${jqSonarrSecrets.refs.apiKey},
          useSsl: ($useSsl == "true"),
          baseUrl: $baseUrl,
          activeProfileId: ($profileId | tonumber),
          activeProfileName: $profileName,
          activeDirectory: $directory,
          activeAnimeProfileId: ($animeProfileId | tonumber),
          activeAnimeProfileName: $animeProfileName,
          activeAnimeDirectory: $animeDirectory,
          seriesType: $seriesType,
          animeSeriesType: $animeSeriesType,
          enableSeasonFolders: ($enableSeasonFolders == "true"),
          is4k: ($is4k == "true"),
          isDefault: ($isDefault == "true"),
          externalUrl: $externalUrl,
          syncEnabled: ($syncEnabled == "true"),
          preventSearch: ($preventSearch == "true")
        }')

      if [ -n "$EXISTING_ID" ] && [ "$EXISTING_ID" != "null" ]; then
        echo "Updating existing Sonarr instance (ID: $EXISTING_ID)..."
        UPDATE_RESPONSE=$(printf '%s' "$SERVER_CONFIG" | ${
          mkSecureCurl cfg.apiKey {
            url = "$BASE_URL/api/v1/settings/sonarr/$EXISTING_ID";
            method = "PUT";
            headers."Content-Type" = "application/json";
            data = "@-";
            extraArgs = ''-w "\n%{http_code}"'';
          }
        })

        UPDATE_HTTP_CODE=$(echo "$UPDATE_RESPONSE" | tail -n1)
        if [ "$UPDATE_HTTP_CODE" != "200" ] && [ "$UPDATE_HTTP_CODE" != "201" ]; then
          echo "Failed to update Sonarr instance (HTTP $UPDATE_HTTP_CODE)" >&2
          echo "$UPDATE_RESPONSE" | head -n-1 >&2
          exit 1
        fi
        echo "Sonarr instance updated"
      else
        echo "Creating new Sonarr instance..."
        CREATE_RESPONSE=$(printf '%s' "$SERVER_CONFIG" | ${
          mkSecureCurl cfg.apiKey {
            url = "$BASE_URL/api/v1/settings/sonarr";
            method = "POST";
            headers."Content-Type" = "application/json";
            data = "@-";
            extraArgs = ''-w "\n%{http_code}"'';
          }
        })

        CREATE_HTTP_CODE=$(echo "$CREATE_RESPONSE" | tail -n1)
        if [ "$CREATE_HTTP_CODE" != "200" ] && [ "$CREATE_HTTP_CODE" != "201" ]; then
          echo "Failed to create Sonarr instance (HTTP $CREATE_HTTP_CODE)" >&2
          echo "$CREATE_RESPONSE" | head -n-1 >&2
          exit 1
        fi
        echo "Sonarr instance created"
      fi
    '';
in
{
  imports = [ ./options.nix ];

  config = mkIf (nixflix.enable && cfg.enable) {
    systemd.services.seerr-sonarr = ready.mkSettingsService {
      description = "Configure Seerr Sonarr integration";
      after = [
        "seerr-libraries.service"
      ]
      ++ optional nixflix.sonarr.enable "sonarr-ready.target"
      ++ optional nixflix.sonarr-anime.enable "sonarr-anime-ready.target"
      ++ optional nixflix.recyclarr.enable "recyclarr-ready.target";
      requires = [
        "seerr-libraries.service"
      ]
      ++ optional nixflix.sonarr.enable "sonarr-ready.target"
      ++ optional nixflix.sonarr-anime.enable "sonarr-anime-ready.target"
      ++ optional nixflix.recyclarr.enable "recyclarr-ready.target";

      serviceConfig = {
        LoadCredential = mapAttrsToList (
          name: s:
          "sonarr-${sanitizeName name}-apikey:${
            if secrets.isSecretRef s.apiKey then
              s.apiKey._secret
            else
              pkgs.writeText "sonarr-${sanitizeName name}-inline-key" s.apiKey
          }"
        ) cfg.sonarr;
      };

      script = ''
        set -euo pipefail

        BASE_URL="${baseUrl}"

        # Configure each Sonarr instance
        ${concatStringsSep "\n" (mapAttrsToList mkSonarrConfigScript cfg.sonarr)}

        # Delete servers not in configuration
        CONFIGURED_NAMES="${pkgs.writeText "sonarr-names.json" (builtins.toJSON (attrNames cfg.sonarr))}"

        EXISTING_SERVERS=$(${mkSecureCurl cfg.apiKey { url = "$BASE_URL/api/v1/settings/sonarr"; }})

        SERVERS_TO_DELETE=$(echo "$EXISTING_SERVERS" | ${pkgs.jq}/bin/jq -r \
          --slurpfile configured "$CONFIGURED_NAMES" \
          '.[] | select(.name as $name | $configured[0] | index($name) | not) | .id')

        for server_id in $SERVERS_TO_DELETE; do
          echo "Deleting Sonarr server (ID: $server_id)..."
          ${
            mkSecureCurl cfg.apiKey {
              url = "$BASE_URL/api/v1/settings/sonarr/$server_id";
              method = "DELETE";
              extraArgs = "-f";
            }
          } >/dev/null
        done

        echo "Sonarr configuration completed"
      '';
    };
  };
}
