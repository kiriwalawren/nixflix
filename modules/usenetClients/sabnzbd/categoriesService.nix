{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  ready = import ../../../lib/readyTargets.nix { app = "sabnzbd"; };
  secrets = import ../../../lib/secrets { inherit lib; };
  cfg = config.nixflix.usenetClients.sabnzbd;
in
{
  config = mkIf (config.nixflix.enable && cfg.enable) {
    systemd.services.sabnzbd-categories = ready.mkSettingsService {
      description = "Configure SABnzbd categories";
      wantedBy = [ "multi-user.target" ];

      path = with pkgs; [
        curl
        jq
        coreutils
      ];

      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };

      script = ''
        set -euo pipefail

        BASE_URL="http://${cfg.connectionAddress}:${toString cfg.settings.misc.port}${cfg.settings.misc.url_base}"

        # Function to make API calls
        api_call() {
          local mode="$1"
          shift
          local url="$BASE_URL/api?mode=$mode&apikey=${secrets.toShellValue cfg.settings.misc.api_key}"
          for param in "$@"; do
            url="$url&$param"
          done
          curl -K - -s <<CONFIG
        url = $url
        CONFIG
        }

        # Configure categories
        echo "Configuring categories..."
        CATEGORIES_JSON='${builtins.toJSON cfg.settings.categories}'

        # Get current configuration
        CURRENT_CONFIG=$(api_call "get_config")
        EXISTING_CATEGORIES=$(echo "$CURRENT_CONFIG" | jq -r '.config.categories[].name')

        # Build list of configured category names
        CONFIGURED_NAMES=$(echo "$CATEGORIES_JSON" | jq -r '.[].name')

        # Delete categories not in configuration
        echo "Removing categories not in configuration..."
        # "*" is SABnzbd's default category
        echo "$EXISTING_CATEGORIES" | while IFS= read -r existing_cat; do
          if [ "$existing_cat" != "*" ] && ! echo "$CONFIGURED_NAMES" | grep -Fqix -- "$existing_cat"; then
            echo "Deleting category not in config: $existing_cat"
            keyword=$(jq -rn --arg name "$existing_cat" '$name | @uri')
            api_call "del_config" "section=categories" "keyword=$keyword" >/dev/null 2>&1 || true
          fi
        done

        # Add/update configured categories
        echo "$CATEGORIES_JSON" | jq -c '.[]' | while IFS= read -r category; do
          name=$(echo "$category" | jq -r '.name')

          # Build parameters using jq, URL encoding values
          params=$(echo "$category" | jq -r '
            to_entries
            | map("\(.key)=\(.value | tostring | @uri)")
            | join("&")
          ')

          if api_call "set_config" "section=categories" "$params" >/dev/null 2>&1; then
            echo "Configured category: $name"
          else
            echo "Warning: Failed to configure category: $name"
          fi
        done

        echo "SABnzbd categories configured successfully"
      '';
    };
  };
}
