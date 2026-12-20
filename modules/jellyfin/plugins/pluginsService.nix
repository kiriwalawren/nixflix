{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  ready = import ../../../lib/readyTargets.nix { app = "jellyfin"; };
  inherit (config) nixflix;
  cfg = config.nixflix.jellyfin;

  mkSecureCurl = import ../../../lib/mk-secure-curl.nix { inherit lib pkgs; };
  authUtil = import ../authUtil.nix { inherit lib pkgs cfg; };
  secrets = import ../../../lib/secrets/default.nix { inherit lib; };

  pluginResolution = import ./resolvePlugins.nix {
    inherit lib pkgs;
    jellyfinVersion = cfg.package.version;
    inherit (cfg.system) pluginRepositories;
    inherit (cfg) plugins;
  };

  baseUrl =
    if cfg.network.baseUrl == "" then
      "http://${cfg.connectionAddress}:${toString cfg.network.internalHttpPort}"
    else
      "http://${cfg.connectionAddress}:${toString cfg.network.internalHttpPort}/${cfg.network.baseUrl}";

  managedPlugins = filterAttrs (
    _name: pluginCfg: pluginCfg.package != null
  ) pluginResolution.resolvedEnabledPlugins;

  pluginDirName = pluginResolution.packagePluginDirName;

  configuredManagedPluginsJson = builtins.toJSON (
    mapAttrs (_name: pluginCfg: {
      dir = pluginDirName pluginCfg.package;
      path = toString pluginCfg.package;
    }) managedPlugins
  );

  stateFunctions = ''
    PLUGIN_DIR='${cfg.dataDir}/plugins'
    STATE_FILE="${cfg.dataDir}/nixflix-managed-plugins.json"
    LEGACY_MANIFEST="$PLUGIN_DIR/.nixflix-managed"
    CONFIGURED_PLUGINS='${configuredManagedPluginsJson}'

    load_previous_state() {
      if [ -f "$STATE_FILE" ]; then
        ${pkgs.jq}/bin/jq -c 'with_entries(.value |= if type == "string" then { dir: ., path: null } elif type == "object" then { dir: .dir // null, path: .path // null } else . end)' "$STATE_FILE"
      else
        printf '{}'
      fi
    }

    plugins_changed() {
      PREVIOUS_STATE=$(load_previous_state)
      CURRENT_STATE=$(echo "$CONFIGURED_PLUGINS" | ${pkgs.jq}/bin/jq -cS .)
      PREVIOUS_NORMALIZED=$(echo "$PREVIOUS_STATE" | ${pkgs.jq}/bin/jq -cS 'map_values({ dir: .dir // null, path: .path // null })')
      [ "$PREVIOUS_NORMALIZED" != "$CURRENT_STATE" ] || [ -f "$LEGACY_MANIFEST" ]
    }
  '';

  # Jellyfin must be stopped to change its plugin directories
  syncPluginsScript = pkgs.writeShellScript "jellyfin-sync-plugins" ''
    set -euo pipefail

    ${stateFunctions}

    previous_dirs() {
      echo "$PREVIOUS_STATE" | ${pkgs.jq}/bin/jq -r 'to_entries[] | .value.dir // empty'

      if [ -f "$LEGACY_MANIFEST" ]; then
        ${pkgs.coreutils}/bin/cat "$LEGACY_MANIFEST"
      fi
    }

    if ! plugins_changed; then
      exit 0
    fi

    ${pkgs.coreutils}/bin/mkdir -p "$PLUGIN_DIR"

    while IFS= read -r old_dir; do
      [ -z "$old_dir" ] && continue

      if ! echo "$CONFIGURED_PLUGINS" | ${pkgs.jq}/bin/jq -e --arg dir "$old_dir" \
        'to_entries[] | select(.value.dir == $dir)' >/dev/null 2>&1; then
        if [ -d "$PLUGIN_DIR/$old_dir" ]; then
          ${pkgs.coreutils}/bin/rm -rf "$PLUGIN_DIR/$old_dir"
          echo "Removed managed plugin directory: $old_dir"
        fi
      fi
    done < <(previous_dirs | ${pkgs.gnused}/bin/sed '/^$/d' | ${pkgs.coreutils}/bin/sort -u)

    ${concatStringsSep "\n" (
      mapAttrsToList (
        pluginName: pluginCfg:
        let
          dirName = pluginDirName pluginCfg.package;
        in
        ''
          echo "Syncing packaged plugin: ${pluginName}"
          TARGET="$PLUGIN_DIR/${dirName}"
          ${pkgs.coreutils}/bin/rm -rf "$TARGET"
          ${pkgs.coreutils}/bin/mkdir -p "$TARGET"
          ${pkgs.coreutils}/bin/cp -R '${pluginCfg.package}'/. "$TARGET/"
          ${pkgs.coreutils}/bin/chmod -R u+w "$TARGET"
        ''
      ) managedPlugins
    )}

    ${pkgs.coreutils}/bin/rm -f "$LEGACY_MANIFEST"

    # Replaced rather than overwritten, since older versions wrote it as root
    STATE_TMP=$(${pkgs.coreutils}/bin/mktemp "$STATE_FILE.XXXXXX")
    echo "$CONFIGURED_PLUGINS" > "$STATE_TMP"
    ${pkgs.coreutils}/bin/mv "$STATE_TMP" "$STATE_FILE"
    echo "Plugin directories synced"
  '';

  pluginsWithConfig = filterAttrs (_name: pluginCfg: pluginCfg.config != { }) managedPlugins;

  pluginConfigData = mapAttrs (
    name: pluginCfg:
    let
      rawConfig = pluginCfg.config;
      lookupName = pluginCfg.apiName or name;
    in
    {
      plainFile = pkgs.writeText "jellyfin-plugin-config-${name}.json" (
        builtins.toJSON (secrets.stripSecretRefs rawConfig)
      );
      jqSecrets = secrets.mkNestedJqSecretArgs rawConfig;
      inherit lookupName;
    }
  ) pluginsWithConfig;
in
{
  config = mkIf (nixflix.enable && cfg.enable) {
    systemd.tmpfiles.settings."10-jellyfin"."${cfg.dataDir}/plugins".d = {
      mode = "0755";
      inherit (cfg) user;
      inherit (cfg) group;
    };

    systemd.services.jellyfin.serviceConfig.ExecStartPre = [ syncPluginsScript ];

    systemd.services.jellyfin-plugins = ready.mkSetupService {
      description = "Manage Jellyfin plugins";
      after = [ "jellyfin-system.service" ] ++ config.nixflix.serviceDependencies;
      requires = [ "jellyfin-system.service" ] ++ config.nixflix.serviceDependencies;
      wantedBy = [ "multi-user.target" ];

      serviceConfig = {
        Type = "oneshot";
        TimeoutStartSec = 300;
        SuccessExitStatus = "SIGTERM";
      };

      script = ''
        set -euo pipefail

        BASE_URL="${baseUrl}"
        ${stateFunctions}

        fetch_installed_plugins() {
          echo "Fetching installed plugins from $BASE_URL/Plugins..."
          PLUGINS_RESPONSE=$(${
            mkSecureCurl authUtil.token {
              url = "$BASE_URL/Plugins";
              apiKeyHeader = "Authorization";
              extraArgs = "-w \"\\n%{http_code}\"";
            }
          })
          PLUGINS_HTTP_CODE=$(echo "$PLUGINS_RESPONSE" | tail -n1)
          INSTALLED_JSON=$(echo "$PLUGINS_RESPONSE" | sed '$d')

          if [ "$PLUGINS_HTTP_CODE" -lt 200 ] || [ "$PLUGINS_HTTP_CODE" -ge 300 ]; then
            echo "Failed to fetch installed plugins (HTTP $PLUGINS_HTTP_CODE)" >&2
            exit 1
          fi
        }

        ensure_jellyfin_ready() {
          if ! systemctl is-active --quiet jellyfin; then
            systemctl start jellyfin
          fi
        }

        echo "Managing Jellyfin plugins..."

        if plugins_changed; then
          # One restart job, which a start pulled in meanwhile merges into instead of cancelling
          echo "Plugin file changes detected, restarting Jellyfin to sync plugin directories..."
          systemctl restart jellyfin
        else
          echo "No plugin file changes detected"
        fi

        ${
          if pluginsWithConfig != { } then
            ''
              ensure_jellyfin_ready
              source ${authUtil.authScript}

              echo "Applying plugin configurations..."
              fetch_installed_plugins

              ${concatStringsSep "\n" (
                mapAttrsToList (
                  pluginName: configData:
                  let
                    secretUpdates = concatStringsSep " | " configData.jqSecrets.assignments;
                    jqFilter =
                      if configData.jqSecrets.hasSecrets then ". * $plain | ${secretUpdates}" else ". * $plain";
                  in
                  ''
                    echo "Configuring plugin: ${pluginName}..."
                    PLUGIN_ID=$(echo "$INSTALLED_JSON" | ${pkgs.jq}/bin/jq -r \
                      --arg name "${configData.lookupName}" '.[] | select(.Name == $name) | .Id // empty')

                    if [ -z "$PLUGIN_ID" ]; then
                      echo "Warning: Plugin ${pluginName} not found in installed plugins, skipping configuration" >&2
                    else
                      CURRENT_CONFIG=$(${
                        mkSecureCurl authUtil.token {
                          url = "$BASE_URL/Plugins/$PLUGIN_ID/Configuration";
                          apiKeyHeader = "Authorization";
                        }
                      })

                      DESIRED_PLAIN=$(${pkgs.coreutils}/bin/cat ${configData.plainFile})
                      MERGED_CONFIG=$(echo "$CURRENT_CONFIG" | \
                        ${pkgs.jq}/bin/jq ${configData.jqSecrets.flagsString} \
                        --argjson plain "$DESIRED_PLAIN" \
                        '${jqFilter}')

                      CONFIG_RESPONSE=$(${
                        mkSecureCurl authUtil.token {
                          method = "POST";
                          url = "$BASE_URL/Plugins/$PLUGIN_ID/Configuration";
                          apiKeyHeader = "Authorization";
                          headers = {
                            "Content-Type" = "application/json";
                          };
                          data = "$MERGED_CONFIG";
                          extraArgs = "-w \"\\n%{http_code}\"";
                        }
                      })
                      CONFIG_HTTP_CODE=$(echo "$CONFIG_RESPONSE" | tail -n1)

                      if [ "$CONFIG_HTTP_CODE" -lt 200 ] || [ "$CONFIG_HTTP_CODE" -ge 300 ]; then
                        echo "Failed to configure plugin ${pluginName} (HTTP $CONFIG_HTTP_CODE)" >&2
                        exit 1
                      fi

                      echo "Successfully configured plugin: ${pluginName}"
                    fi
                  ''
                ) pluginConfigData
              )}
            ''
          else
            ""
        }

        echo "Plugin management completed successfully"
      '';
    };
  };
}
