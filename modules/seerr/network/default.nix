{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  secrets = import ../../../lib/secrets { inherit lib; };
  inherit (config) nixflix;
  cfg = nixflix.seerr;
  mkSecureCurl = import ../../../lib/mk-secure-curl.nix { inherit lib pkgs; };
  baseUrl = "http://${cfg.connectionAddress}:${toString cfg.port}";
  networkSettings = cfg.settings.network;
  jqSecrets = secrets.mkNestedJqSecretArgs networkSettings;
in
{
  imports = [ ./options.nix ];

  config = mkIf (nixflix.enable && cfg.enable) {
    systemd.targets = {
      seerr-api-ready = {
        description = "Seerr's API is ready and nixflix is done restarting Seerr";
        wantedBy = [ "multi-user.target" ];
      };

      seerr-ready = {
        description = "Seerr is fully configured by nixflix";
        after = [ "seerr-api-ready.target" ];
        requires = [ "seerr-api-ready.target" ];
        wantedBy = [ "multi-user.target" ];
      };
    };

    systemd.services.seerr-network-settings = {
      description = "Configure Seerr network settings";
      after = [ "seerr-setup.service" ];
      requires = [ "seerr-setup.service" ];
      before = [ "seerr-api-ready.target" ];
      requiredBy = [ "seerr-api-ready.target" ];

      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        # Restarting Seerr to apply changes also stops this service
        SuccessExitStatus = "SIGTERM";
      };

      script = ''
        set -euo pipefail

        BASE_URL="${baseUrl}"

        CURRENT=$(${
          mkSecureCurl cfg.apiKey {
            url = "$BASE_URL/api/v1/settings/network";
            extraArgs = "-fS";
          }
        })

        DESIRED=$(printf '%s' "$CURRENT" | ${pkgs.jq}/bin/jq -c \
          ${jqSecrets.flagsString} \
          --argjson settings ${escapeShellArg (builtins.toJSON (secrets.stripSecretRefs networkSettings))} \
          '. * ($settings${concatMapStrings (a: " | ${a}") jqSecrets.assignments})')

        if printf '%s\n' "$CURRENT" "$DESIRED" | ${pkgs.jq}/bin/jq -se '.[0] == .[1]' >/dev/null; then
          echo "Network settings are already up to date"
          exit 0
        fi

        echo "Configuring network settings..."

        SETTINGS_RESPONSE=$(printf '%s' "$DESIRED" | ${
          mkSecureCurl cfg.apiKey {
            url = "$BASE_URL/api/v1/settings/network";
            method = "POST";
            headers."Content-Type" = "application/json";
            data = "@-";
            extraArgs = ''-w "\n%{http_code}"'';
          }
        })

        SETTINGS_HTTP_CODE=$(echo "$SETTINGS_RESPONSE" | tail -n1)
        if [ "$SETTINGS_HTTP_CODE" != "200" ] && [ "$SETTINGS_HTTP_CODE" != "201" ] && [ "$SETTINGS_HTTP_CODE" != "204" ]; then
          echo "Failed to configure network settings (HTTP $SETTINGS_HTTP_CODE)" >&2
          echo "$SETTINGS_RESPONSE" | head -n-1 >&2
          exit 1
        fi

        echo "Restarting Seerr to apply network settings..."
        systemctl restart seerr.service
      '';
    };
  };
}
