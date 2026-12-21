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
  cfg = config.nixflix.${serviceName};
  inherit (import ./utils.nix { inherit lib pkgs serviceName; })
    isSonarr
    isRadarr
    capitalizedName
    mkSecureCurl
    ;
  # Lidarr's release profiles have no name, so undeclared ones cannot be told apart
  hasReleaseProfiles = isSonarr || isRadarr;
  jq = "${pkgs.jq}/bin/jq";
in
{
  options.nixflix.${serviceName}.config = optionalAttrs hasReleaseProfiles {
    releaseProfiles = mkOption {
      type = types.listOf (
        types.submodule {
          freeformType = types.attrsOf types.anything;
          options = {
            name = mkOption {
              type = types.strMatching ".+";
              description = "Name of the release profile. It identifies the profile, so it must be unique.";
            };
            enabled = mkOption {
              type = types.bool;
              default = true;
              description = "Whether the release profile is applied.";
            };
            required = mkOption {
              type = types.listOf types.str;
              default = [ ];
              example = [ "x265" ];
              description = "Terms or `/regular expressions/` of which a release must contain at least one.";
            };
            ignored = mkOption {
              type = types.listOf types.str;
              default = [ ];
              example = [ "/\\bCAM\\b/i" ];
              description = "Terms or `/regular expressions/` that reject a release when it contains any of them.";
            };
            tags = mkOption {
              type = types.listOf (types.strMatching "[a-z0-9-]+");
              default = [ ];
              description = ''
                Tags (by label) that restrict the profile to items with one of them. An empty list applies it to every
                item. Missing tags are created.
              '';
            };
          };
        }
      );
      default = [ ];
      example = literalExpression ''
        [
          {
            name = "No cam rips";
            ignored = [ "/\\bCAM\\b/i" "TELESYNC" ];
          }
          {
            name = "Anime from SubsPlease only";
            required = [ "SubsPlease" ];
            tags = [ "anime" ];
          }
        ]
      '';
      description = ''
        Release profiles to configure via the API /releaseprofile endpoint, matched by `name`.

        Any other attribute of an entry is sent to ${capitalizedName} as it is, such as `indexerId` or, in
        Sonarr v5, `airDateRestriction`. Settings that are not set keep ${capitalizedName}'s default.

        Release profiles that are not listed here are deleted, also when this is empty.
      '';
    };
  };

  config =
    mkIf (hasReleaseProfiles && config.nixflix.enable && cfg.enable && cfg.config.apiKey != null)
      {
        assertions = [
          {
            assertion = allUnique (map (p: p.name) cfg.config.releaseProfiles);
            message = "nixflix.${serviceName}.config.releaseProfiles has more than one profile with the same name.";
          }
        ];

        systemd.services."${serviceName}-releaseprofiles" = ready.mkSettingsService {
          description = "Configure ${serviceName} release profiles via API";

          script = ''
            set -eu

            BASE_URL="http://${cfg.connectionAddress}:${builtins.toString cfg.config.hostConfig.port}${cfg.config.hostConfig.urlBase}/api/${cfg.config.apiVersion}"

            echo "Fetching existing release profiles..."
            PROFILES=$(${
              mkSecureCurl cfg.config.apiKey {
                url = "$BASE_URL/releaseprofile";
                extraArgs = "-Sf";
              }
            })

            TAGS_FILE=$(mktemp)
            trap 'rm -f "$TAGS_FILE"' EXIT
            echo '[]' > "$TAGS_FILE"
            ${optionalString (concatMap (p: p.tags) cfg.config.releaseProfiles != [ ]) ''
              echo "Fetching tags..."
              ${
                mkSecureCurl cfg.config.apiKey {
                  url = "$BASE_URL/tag";
                  extraArgs = "-Sf";
                }
              } > "$TAGS_FILE"
            ''}

            resolve_tag_id() {
              local label="$1"
              local id
              id=$(${jq} -r --arg label "$label" '.[] | select(.label == $label) | .id' "$TAGS_FILE")
              if [ -z "$id" ]; then
                echo "Creating tag $label..." >&2
                local payload
                payload=$(${jq} -n --arg label "$label" '{label: $label}')
                local created
                created=$(${
                  mkSecureCurl cfg.config.apiKey {
                    url = "$BASE_URL/tag";
                    method = "POST";
                    headers = {
                      "Content-Type" = "application/json";
                    };
                    data = "$payload";
                    extraArgs = "-Sf";
                  }
                })
                id=$(echo "$created" | ${jq} -r '.id')
                ${jq} --argjson tag "$created" '. + [$tag]' "$TAGS_FILE" > "$TAGS_FILE.new"
                mv "$TAGS_FILE.new" "$TAGS_FILE"
              fi
              echo "$id"
            }

            CONFIGURED_NAMES=$(cat <<'EOF'
            ${builtins.toJSON (map (p: p.name) cfg.config.releaseProfiles)}
            EOF
            )

            echo "Removing release profiles not in configuration..."
            echo "$PROFILES" | ${jq} -r '.[] | @json' | while IFS= read -r profile; do
              PROFILE_NAME=$(echo "$profile" | ${jq} -r '.name // ""')
              PROFILE_ID=$(echo "$profile" | ${jq} -r '.id')

              if ! echo "$CONFIGURED_NAMES" | ${jq} -e --arg name "$PROFILE_NAME" 'index($name)' >/dev/null 2>&1; then
                echo "Deleting release profile not in config: $PROFILE_NAME (ID: $PROFILE_ID)"
                ${
                  mkSecureCurl cfg.config.apiKey {
                    url = "$BASE_URL/releaseprofile/$PROFILE_ID";
                    method = "DELETE";
                    extraArgs = "-Sf";
                  }
                } >/dev/null
              fi
            done

            ${concatMapStringsSep "\n" (
              profile:
              let
                declared = builtins.toJSON (removeAttrs profile [ "tags" ]);
              in
              ''
                echo "Processing release profile: ${profile.name}"

                TAG_IDS='[]'
                ${concatMapStringsSep "\n" (label: ''
                  TAG_IDS=$(echo "$TAG_IDS" | ${jq} -c --argjson id "$(resolve_tag_id ${escapeShellArg label})" '. + [$id]')
                '') profile.tags}

                EXISTING=$(echo "$PROFILES" | ${jq} -c --arg name ${escapeShellArg profile.name} 'first(.[] | select(.name == $name)) // empty')
                BODY=$(${jq} -cn --argjson existing "''${EXISTING:-null}" --argjson declared ${escapeShellArg declared} --argjson tags "$TAG_IDS" \
                  '($existing // {}) + $declared + {tags: $tags}')

                if [ -n "$EXISTING" ]; then
                  PROFILE_ID=$(echo "$EXISTING" | ${jq} -r '.id')
                  ${
                    mkSecureCurl cfg.config.apiKey {
                      url = "$BASE_URL/releaseprofile/$PROFILE_ID";
                      method = "PUT";
                      headers = {
                        "Content-Type" = "application/json";
                      };
                      data = "$BODY";
                      extraArgs = "-Sf";
                    }
                  } >/dev/null
                  echo "Release profile ${profile.name} updated"
                else
                  ${
                    mkSecureCurl cfg.config.apiKey {
                      url = "$BASE_URL/releaseprofile";
                      method = "POST";
                      headers = {
                        "Content-Type" = "application/json";
                      };
                      data = "$BODY";
                      extraArgs = "-Sf";
                    }
                  } >/dev/null
                  echo "Release profile ${profile.name} created"
                fi
              ''
            ) cfg.config.releaseProfiles}

            echo "${capitalizedName} release profiles configuration complete"
          '';
        };
      };
}
