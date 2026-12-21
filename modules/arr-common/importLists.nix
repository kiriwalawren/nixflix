{ serviceName }:
{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  ready = import ../../lib/readyTargets.nix { app = serviceName; };
  mkRetry = import ../../lib/mkRetry.nix { inherit lib; };
  secrets = import ../../lib/secrets { inherit lib; };
  cfg = config.nixflix.${serviceName};
  inherit (import ./utils.nix { inherit lib pkgs serviceName; })
    usesMediaDirs
    isLidarr
    isRadarr
    capitalizedName
    mkSecureCurl
    ;
  jq = "${pkgs.jq}/bin/jq";
  curlArgs = "-Sf --max-time 25";
  enabledProperty = if isRadarr then "enabled" else "enableAutomaticAdd";

  # Options that Nixflix turns into other properties, and does not send as they are
  modelled = [
    "name"
    "enabled"
    "implementationName"
    "qualityProfile"
    "metadataProfile"
    "tags"
  ];
in
{
  options.nixflix.${serviceName}.config = optionalAttrs usesMediaDirs {
    importLists = mkOption {
      type = types.listOf (
        types.submodule {
          freeformType = types.attrsOf types.anything;
          options = {
            name = mkOption {
              type = types.strMatching ".+";
              description = "Name of the import list. It identifies the list, so it must be unique.";
            };
            enabled = mkOption {
              type = types.bool;
              default = true;
              description = ''
                Whether ${capitalizedName} adds items from the list. This sets the `${enabledProperty}` property.
                ${capitalizedName} tests an enabled list against its source when it creates it, and does not save the list
                when that fails.
              '';
            };
            implementationName = mkOption {
              type = types.str;
              example = "Plex Watchlist";
              description = "The type of import list, as `implementationName` in the /importlist/schema endpoint.";
            };
            qualityProfile = mkOption {
              type = types.str;
              example = "HD-1080p";
              description = ''
                Name of the quality profile for items the list adds. A list whose profile does not exist yet, such as one
                that Recyclarr creates later, is skipped with a warning and applied on a later run.
              '';
            };
            rootFolderPath = mkOption {
              type = types.nullOr types.str;
              default = if cfg.mediaDirs == [ ] then null else head cfg.mediaDirs;
              defaultText = literalExpression "head nixflix.${serviceName}.mediaDirs";
              description = "Root folder for items the list adds.";
            };
            tags = mkOption {
              type = types.listOf (types.strMatching "[a-z0-9-]+");
              default = [ ];
              description = "Tags (by label) that the list gives to the items it adds. Missing tags are created.";
            };
          }
          // optionalAttrs isLidarr {
            metadataProfile = mkOption {
              type = types.str;
              default = "Standard";
              description = "Name of the metadata profile for artists the list adds.";
            };
          };
        }
      );
      default = [ ];
      example = literalExpression ''
        [
          {
            name = "Plex Watchlist";
            implementationName = "Plex Watchlist";
            accessToken = { _secret = "/run/secrets/plex-token"; };
            qualityProfile = "HD-1080p";
            searchForMissingEpisodes = true;
            shouldMonitor = "all";
          }
        ]
      '';
      description = ''
        Import lists to configure via the API /importlist endpoint, matched by `name`.

        Any other attribute of an entry is sent to ${capitalizedName}. If the schema of `implementationName` has a field
        with that name (for example `accessToken`), it sets that field; otherwise it sets the property of that name (for
        example `minRefreshInterval`). Any attribute may be set to `{ _secret = /path/to/file; }`
        to read its value from a file at runtime. Settings that are not set keep ${capitalizedName}'s default.

        The field names of an `implementationName` can be listed with:

        ```sh
        sudo curl -s --variable key@</path/to/${serviceName}/api_key> --expand-header "X-Api-Key: {{key:trim}}" "http://127.0.0.1:${toString cfg.config.hostConfig.port}/api/${cfg.config.apiVersion}/importlist/schema" | jq '.[] | select(.implementationName=="<implementationName>") | .fields'
        ```

        The service runs every hour, so that a list whose profile Recyclarr creates later is applied. Import lists
        that are not listed here are deleted, also when this is empty.
      '';
    };
  };

  config = mkIf (usesMediaDirs && config.nixflix.enable && cfg.enable && cfg.config.apiKey != null) {
    assertions = [
      {
        assertion = allUnique (map (l: l.name) cfg.config.importLists);
        message = "nixflix.${serviceName}.config.importLists has more than one list with the same name.";
      }
    ]
    ++ map (l: {
      assertion = l.rootFolderPath != null;
      message = "nixflix.${serviceName}.config.importLists entry `${l.name}` needs a rootFolderPath, because nixflix.${serviceName}.mediaDirs is empty.";
    }) cfg.config.importLists;

    systemd.timers."${serviceName}-importlists" = {
      wantedBy = [ "timers.target" ];
      timerConfig.OnCalendar = "hourly";
    };

    systemd.services."${serviceName}-importlists" = ready.mkSettingsService {
      description = "Configure ${serviceName} import lists via API";
      after = [ "${serviceName}-rootfolders.service" ];
      requires = [ "${serviceName}-rootfolders.service" ];

      serviceConfig = {
        RemainAfterExit = false;
        TimeoutStartSec = 120;
      };

      script = mkRetry { what = "configure ${capitalizedName} import lists"; } ''
        BASE_URL="http://${cfg.connectionAddress}:${builtins.toString cfg.config.hostConfig.port}${cfg.config.hostConfig.urlBase}/api/${cfg.config.apiVersion}"

        echo "Fetching import lists, schemas and profiles..."
        ${concatStringsSep "\n" (
          mapAttrsToList
            (
              var: path:
              "${var}=$(${
                mkSecureCurl cfg.config.apiKey {
                  url = "$BASE_URL/${path}";
                  extraArgs = curlArgs;
                }
              })"
            )
            (
              {
                LISTS = "importlist";
                SCHEMAS = "importlist/schema";
                QUALITY_PROFILES = "qualityprofile";
              }
              // optionalAttrs isLidarr { METADATA_PROFILES = "metadataprofile"; }
            )
        )}
        TAGS_FILE=$(mktemp)
        trap 'rm -f "$TAGS_FILE"' EXIT
        ${
          mkSecureCurl cfg.config.apiKey {
            url = "$BASE_URL/tag";
            extraArgs = curlArgs;
          }
        } > "$TAGS_FILE"

        resolve_tag_id() {
          local label="$1"
          local id
          id=$(${jq} -r --arg label "$label" '.[] | select(.label == $label) | .id' "$TAGS_FILE")
          if [ -z "$id" ]; then
            echo "Creating tag $label..." >&2
            local payload
            payload=$(${jq} -cn --arg label "$label" '{label: $label}')
            local created
            created=$(${
              mkSecureCurl cfg.config.apiKey {
                url = "$BASE_URL/tag";
                method = "POST";
                headers = {
                  "Content-Type" = "application/json";
                };
                data = "$payload";
                extraArgs = curlArgs;
              }
            })
            id=$(echo "$created" | ${jq} -r '.id')
            ${jq} --argjson tag "$created" '. + [$tag]' "$TAGS_FILE" > "$TAGS_FILE.new"
            mv "$TAGS_FILE.new" "$TAGS_FILE"
          fi
          echo "$id"
        }

        CONFIGURED_NAMES=$(cat <<'EOF'
        ${builtins.toJSON (map (l: l.name) cfg.config.importLists)}
        EOF
        )

        echo "Removing import lists not in configuration..."
        echo "$LISTS" | ${jq} -r '.[] | @json' | while IFS= read -r list; do
          LIST_NAME=$(echo "$list" | ${jq} -r '.name')
          LIST_ID=$(echo "$list" | ${jq} -r '.id')

          if ! echo "$CONFIGURED_NAMES" | ${jq} -e --arg name "$LIST_NAME" 'index($name)' >/dev/null 2>&1; then
            echo "Deleting import list not in config: $LIST_NAME (ID: $LIST_ID)"
            ${
              mkSecureCurl cfg.config.apiKey {
                url = "$BASE_URL/importlist/$LIST_ID";
                method = "DELETE";
                extraArgs = curlArgs;
              }
            } >/dev/null
          fi
        done

        ${concatMapStringsSep "\n" (
          list:
          let
            overrides = filterAttrs (_: v: v != null) (removeAttrs list modelled) // {
              ${enabledProperty} = list.enabled;
            };
            overridesJson = builtins.toJSON (secrets.stripSecretRefs overrides);
            jqSecrets = secrets.mkNestedJqSecretArgs overrides;
          in
          ''
            echo "Processing import list: ${list.name}"

            QUALITY_PROFILE_ID=$(echo "$QUALITY_PROFILES" | ${jq} -r --arg name ${escapeShellArg list.qualityProfile} 'first(.[] | select(.name == $name) | .id) // empty')
            ${optionalString isLidarr ''
              METADATA_PROFILE_ID=$(echo "$METADATA_PROFILES" | ${jq} -r --arg name ${escapeShellArg list.metadataProfile} 'first(.[] | select(.name == $name) | .id) // empty')
            ''}
            if [ -z "$QUALITY_PROFILE_ID" ]${optionalString isLidarr ''|| [ -z "$METADATA_PROFILE_ID" ]''}; then
              echo "Warning: skipping import list ${list.name}, its profile does not exist yet" >&2
            else
              TAG_IDS='[]'
              ${concatMapStringsSep "\n" (label: ''
                TAG_IDS=$(echo "$TAG_IDS" | ${jq} -c --argjson id "$(resolve_tag_id ${escapeShellArg label})" '. + [$id]')
              '') list.tags}

              EXISTING=$(echo "$LISTS" | ${jq} -c --arg name ${escapeShellArg list.name} 'first(.[] | select(.name == $name)) // empty')
              if [ -n "$EXISTING" ]; then
                BASE="$EXISTING"
              else
                BASE=$(echo "$SCHEMAS" | ${jq} -c --arg impl ${escapeShellArg list.implementationName} 'first(.[] | select(.implementationName == $impl)) // empty')
                if [ -z "$BASE" ]; then
                  echo "Error: no import list schema named ${list.implementationName}" >&2
                  exit 1
                fi
              fi

              BODY=$(echo "$BASE" | ${jq} -c \
                ${jqSecrets.flagsString} \
                --argjson overrides ${escapeShellArg overridesJson} \
                --arg name ${escapeShellArg list.name} \
                --argjson qualityProfileId "$QUALITY_PROFILE_ID" ${optionalString isLidarr ''--argjson metadataProfileId "$METADATA_PROFILE_ID"''} \
                --argjson tags "$TAG_IDS" '
                  ${optionalString jqSecrets.hasSecrets "($overrides | ${concatStringsSep " | " jqSecrets.assignments}) as $overrides |"}
                  .fields = (.fields // [])
                  | [.fields[].name] as $fieldNames
                  | . + ($overrides | with_entries(select(.key as $k | $fieldNames | index($k) == null)))
                  | .fields[] |= (. as $field | if $overrides | has($field.name) then .value = $overrides[$field.name] else . end)
                  | .name = $name
                  | .qualityProfileId = $qualityProfileId
                  ${optionalString isLidarr "| .metadataProfileId = $metadataProfileId"}
                  | .tags = $tags
                ')

              if [ -n "$EXISTING" ]; then
                LIST_ID=$(echo "$EXISTING" | ${jq} -r '.id')
                ${
                  mkSecureCurl cfg.config.apiKey {
                    url = "$BASE_URL/importlist/$LIST_ID?forceSave=true";
                    method = "PUT";
                    headers = {
                      "Content-Type" = "application/json";
                    };
                    data = "$BODY";
                    extraArgs = curlArgs;
                  }
                } >/dev/null
                echo "Import list ${list.name} updated"
              else
                ${
                  mkSecureCurl cfg.config.apiKey {
                    url = "$BASE_URL/importlist?forceSave=true";
                    method = "POST";
                    headers = {
                      "Content-Type" = "application/json";
                    };
                    data = "$BODY";
                    extraArgs = curlArgs;
                  }
                } >/dev/null
                echo "Import list ${list.name} created"
              fi
            fi
          ''
        ) cfg.config.importLists}

        echo "${capitalizedName} import lists configuration complete"
      '';
    };
  };
}
