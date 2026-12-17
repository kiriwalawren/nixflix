{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  cfg = config.nixflix.maintainerr;
  secrets = import ../../../lib/secrets { inherit lib; };

  maintainerrUrl = "http://${cfg.connectionAddress}:${toString cfg.port}";
  jobsJson = builtins.toJSON cfg.settings.jobs;

  # Sends the JSON on stdin
  postJson =
    method: path:
    ''${pkgs.curl}/bin/curl -s -X ${method} -H "Content-Type: application/json" --data-binary @- "${maintainerrUrl}${path}"'';

  jellyfinJq = secrets.mkJqSecretArgs {
    url = cfg.settings.jellyfin.jellyfin_url;
    apiKey = cfg.settings.jellyfin.jellyfin_api_key;
  };
  seerrJq = secrets.mkJqSecretArgs {
    inherit (cfg.settings.seerr) url;
    apiKey = cfg.settings.seerr.api_key;
  };

  mkArrServerScript =
    type: server:
    let
      jqSecrets = secrets.mkJqSecretArgs { inherit (server) apiKey; };
      payload = ''
        ${pkgs.jq}/bin/jq -n \
          '{url: $url, serverName: $serverName, apiKey: ${jqSecrets.refs.apiKey}}' \
          ${jqSecrets.flagsString} \
          --arg url "${server.url}" \
          --arg serverName "${server.serverName}"'';
    in
    ''
      echo "  Configuring ${server.serverName}..."
      EXISTING_ID=$(echo "$ARR_CURRENT" \
        | ${pkgs.jq}/bin/jq -r --arg name "${server.serverName}" \
            '[ .[] | select(.serverName == $name) | .id ] | .[0] // empty')
      if [ -n "$EXISTING_ID" ]; then
        ${payload} \
          | ${pkgs.jq}/bin/jq --argjson id "$EXISTING_ID" '. + {id: $id}' \
          | ${postJson "PUT" "/api/settings/${type}/$EXISTING_ID"} \
          | ${pkgs.jq}/bin/jq -e '.status == "OK"' > /dev/null
      else
        ${payload} \
          | ${postJson "POST" "/api/settings/${type}"} \
          | ${pkgs.jq}/bin/jq -e '.status == "OK"' > /dev/null
      fi
    '';

  mkArrTypeScript =
    type: servers:
    let
      declaredNames = builtins.toJSON (map (s: s.serverName) servers);
    in
    ''
      echo "Syncing ${type} servers..."
      ARR_CURRENT=$(${pkgs.curl}/bin/curl -s "${maintainerrUrl}/api/settings/${type}")

      TO_DELETE=$(echo "$ARR_CURRENT" | ${pkgs.jq}/bin/jq -r \
        --argjson declared '${declaredNames}' \
        '.[] | select(.serverName as $n | ($declared | index($n)) == null) | .id')
      for ID in $TO_DELETE; do
        echo "  Deleting undeclared ${type} (id=$ID)..."
        ${pkgs.curl}/bin/curl -s -X DELETE \
          "${maintainerrUrl}/api/settings/${type}/$ID" > /dev/null
      done

      ${concatMapStrings (mkArrServerScript type) servers}
    '';

in
{
  imports = [ ./options.nix ];

  config = mkIf (config.nixflix.enable && cfg.enable) {
    assertions = [
      {
        assertion = config.nixflix.jellyfin.enable;
        message = "nixflix.maintainerr.enable = true requires nixflix.jellyfin.enable = true.";
      }
    ];

    systemd.services.maintainerr-settings = {
      description = "Configure Maintainerr settings via API";
      after = [
        "maintainerr.service"
      ]
      ++ optional config.nixflix.jellyfin.enable "jellyfin-api-key.service"
      ++ optional config.nixflix.radarr.enable "radarr-config.service"
      ++ optional config.nixflix.radarr-anime.enable "radarr-anime-config.service"
      ++ optional config.nixflix.sonarr.enable "sonarr-config.service"
      ++ optional config.nixflix.sonarr-anime.enable "sonarr-anime-config.service";
      requires = [
        "maintainerr.service"
      ]
      ++ optional config.nixflix.jellyfin.enable "jellyfin-api-key.service"
      ++ optional config.nixflix.radarr.enable "radarr-config.service"
      ++ optional config.nixflix.radarr-anime.enable "radarr-anime-config.service"
      ++ optional config.nixflix.sonarr.enable "sonarr-config.service"
      ++ optional config.nixflix.sonarr-anime.enable "sonarr-anime-config.service";
      wantedBy = [ "multi-user.target" ];

      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = pkgs.writeShellScript "maintainerr-settings" (
          ''
            set -euo pipefail

            echo "Waiting for Maintainerr to become available..."
            READY=false
            for i in $(seq 1 120); do
              if ${pkgs.curl}/bin/curl -sf "${maintainerrUrl}/api/settings" > /dev/null 2>&1; then
                READY=true
                break
              fi
              sleep 1
            done
            if [ "$READY" != "true" ]; then
              echo "Maintainerr did not become ready after 120s" >&2
              exit 1
            fi

            MEDIA_SERVER_TYPE=$(${pkgs.curl}/bin/curl -s "${maintainerrUrl}/api/settings" \
              | ${pkgs.jq}/bin/jq -r '.media_server_type')
            if [ "$MEDIA_SERVER_TYPE" != "jellyfin" ]; then
              echo "Switching media server type to Jellyfin..."
              ${pkgs.curl}/bin/curl -s -X POST \
                -H "Content-Type: application/json" \
                -d '{"targetServerType":"jellyfin"}' \
                "${maintainerrUrl}/api/settings/media-server/switch" \
                | ${pkgs.jq}/bin/jq -e '.status == "OK"' > /dev/null
            fi

            echo "Testing Jellyfin connection..."
            JELLYFIN_USER_ID=$(${pkgs.jq}/bin/jq -n ${jellyfinJq.flagsString} \
                '{jellyfin_url: ${jellyfinJq.refs.url}, jellyfin_api_key: ${jellyfinJq.refs.apiKey}}' \
              | ${postJson "POST" "/api/settings/jellyfin/test"} \
              | ${pkgs.jq}/bin/jq -e -r '.users[0].id')

            echo "Applying Jellyfin settings..."
            ${pkgs.jq}/bin/jq -n ${jellyfinJq.flagsString} \
                --arg userId "$JELLYFIN_USER_ID" \
                '{jellyfin_url: ${jellyfinJq.refs.url}, jellyfin_api_key: ${jellyfinJq.refs.apiKey}, jellyfin_user_id: $userId}' \
              | ${postJson "POST" "/api/settings/jellyfin"} \
              | ${pkgs.jq}/bin/jq -e '.status == "OK"' > /dev/null

          ''
          + optionalString config.nixflix.seerr.enable ''
            echo "Testing Seerr connection..."
            ${pkgs.jq}/bin/jq -n ${seerrJq.flagsString} \
                '{url: ${seerrJq.refs.url}, api_key: ${seerrJq.refs.apiKey}}' \
              | ${postJson "POST" "/api/settings/test/seerr"} \
              | ${pkgs.jq}/bin/jq -e '.status == "OK"' > /dev/null

            echo "Applying Seerr settings..."
            ${pkgs.jq}/bin/jq -n ${seerrJq.flagsString} \
                '{url: ${seerrJq.refs.url}, api_key: ${seerrJq.refs.apiKey}}' \
              | ${postJson "POST" "/api/settings/seerr"} \
              | ${pkgs.jq}/bin/jq -e '.status == "OK"' > /dev/null

          ''
          + mkArrTypeScript "radarr" cfg.settings.radarr
          + mkArrTypeScript "sonarr" cfg.settings.sonarr
          + ''
            echo "Applying job schedules..."
            ${pkgs.curl}/bin/curl -sf -X PATCH \
              -H "Content-Type: application/json" \
              --data-binary ${escapeShellArg jobsJson} \
              "${maintainerrUrl}/api/settings" \
              | ${pkgs.jq}/bin/jq -e '. != null' > /dev/null

            echo "Maintainerr settings configured successfully."
          ''
        );
      };
    };
  };
}
