{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  secrets = import ../../lib/secrets { inherit lib; };
  ready = import ../../lib/readyTargets.nix { app = "cleanuparr"; };
  cfg = config.nixflix.cleanuparr;
  api = import ./api.nix { inherit lib pkgs cfg; };

  # The version Cleanuparr's UI offers for each type
  types' = {
    sonarr = 4;
    radarr = 6;
    lidarr = 3;
    readarr = 0.4;
    whisparr = 3;
    sportarr = 3;
    lazylibrarian = 1;
    chaptarr = 0.9;
  };

  fromNixflix =
    app: name:
    let
      appCfg = config.nixflix.${app};
      inherit (appCfg.config.hostConfig) port urlBase;
    in
    optionalAttrs (appCfg.enable or false) {
      ${name} = {
        url = "http://${appCfg.connectionAddress}:${toString port}${urlBase}";
        inherit (appCfg.config) apiKey;
        externalUrl =
          if config.nixflix.reverseProxy.enable then
            "${config.nixflix.reverseProxy.httpScheme}://${appCfg.subdomain}.${config.nixflix.reverseProxy.domain}${urlBase}"
          else
            null;
      };
    };

  defaults = {
    sonarr = fromNixflix "sonarr" "Sonarr" // fromNixflix "sonarr-anime" "Sonarr Anime";
    radarr = fromNixflix "radarr" "Radarr" // fromNixflix "radarr-anime" "Radarr Anime";
    lidarr = fromNixflix "lidarr" "Lidarr";
  };

  defaultsText = {
    sonarr = "Sonarr and Sonarr Anime, when `nixflix.sonarr` and `nixflix.sonarr-anime` are enabled";
    radarr = "Radarr and Radarr Anime, when `nixflix.radarr` and `nixflix.radarr-anime` are enabled";
    lidarr = "Lidarr, when `nixflix.lidarr` is enabled";
  };

  mkInstanceScript =
    type: name: instance:
    let
      jqSecrets = secrets.mkJqSecretArgs { inherit (instance) apiKey; };
    in
    ''
      PAYLOAD=$(${pkgs.jq}/bin/jq -n ${jqSecrets.flagsString} \
        --arg name ${escapeShellArg name} \
        --argjson rest ${
          escapeShellArg (
            builtins.toJSON {
              enabled = instance.enable;
              inherit (instance) url version externalUrl;
            }
          )
        } \
        '$rest + {name: $name, apiKey: ${jqSecrets.refs.apiKey}}')
      ID=$(echo "$CURRENT" | ${pkgs.jq}/bin/jq -r --arg name ${escapeShellArg name} \
        'first(.instances[] | select(.name == $name) | .id) // empty')
      if [ -n "$ID" ]; then
        echo "Updating ${type} instance ${name}..."
        printf '%s' "$PAYLOAD" | cleanuparr_request PUT "/api/configuration/${type}/instances/$ID"
      else
        echo "Adding ${type} instance ${name}..."
        printf '%s' "$PAYLOAD" | cleanuparr_request POST "/api/configuration/${type}/instances"
      fi
    '';

  mkTypeScript =
    type:
    let
      typeCfg = cfg.arrs.${type};
    in
    ''
      cleanuparr_request GET /api/configuration/${type}
      CURRENT="$BODY"

      for ID in $(echo "$CURRENT" | ${pkgs.jq}/bin/jq -r \
          --argjson declared ${escapeShellArg (builtins.toJSON (attrNames typeCfg.instances))} \
          '.instances[] | select(.name as $n | $declared | index($n) | not) | .id'); do
        echo "Deleting undeclared ${type} instance $ID..."
        cleanuparr_request DELETE "/api/configuration/${type}/instances/$ID"
      done

      ${concatStrings (mapAttrsToList (mkInstanceScript type) typeCfg.instances)}

      echo '${
        builtins.toJSON { inherit (typeCfg) failedImportMaxStrikes; }
      }' | cleanuparr_request PUT /api/configuration/${type}
    '';
in
{
  options.nixflix.cleanuparr.arrs = mapAttrs (
    type: _:
    mkOption {
      default = { };
      description = "Cleanuparr's ${type} settings.";
      type = types.submodule {
        options = {
          instances = mkOption {
            type = types.attrsOf (
              types.submodule {
                options = {
                  enable = mkOption {
                    type = types.bool;
                    default = true;
                    description = "Whether Cleanuparr uses this instance.";
                  };

                  url = mkOption {
                    type = types.str;
                    example = "http://127.0.0.1:8989";
                    description = "URL of the instance.";
                  };

                  apiKey = secrets.mkSecretOption { description = "API key of the instance."; };

                  version = mkOption {
                    type = types.number;
                    default = types'.${type};
                    description = "Version of the instance, as Cleanuparr's UI offers it. Only Whisparr has more than one.";
                  };

                  externalUrl = mkOption {
                    type = types.nullOr types.str;
                    default = null;
                    example = "https://sonarr.example.com";
                    description = "URL that Cleanuparr links to in its UI and notifications.";
                  };
                };
              }
            );
            default = { };
            example = literalExpression ''
              {
                "${type}" = {
                  url = "http://127.0.0.1:8989";
                  apiKey._secret = "/run/secrets/${type}-api-key";
                };
              }
            '';
            description = ''
              ${type} instances that Cleanuparr cleans up after, by name.
              ${optionalString (defaultsText ? ${type})
                "Nixflix adds ${defaultsText.${type}}, and settings declared for them are merged in. Use `lib.mkForce` to leave them out."
              }

              Instances in Cleanuparr that are not declared here are deleted, also when this is empty.
            '';
          };

          failedImportMaxStrikes = mkOption {
            type = types.addCheck (types.ints.between (-1) 32767) (n: n < 1 || n >= 3) // {
              description = "-1, 0, or an integer between 3 and 32767";
            };
            default = -1;
            description = ''
              Strikes before Cleanuparr removes a download that failed to import into ${type}.
              `-1` uses the queue cleaner's setting, and `0` never removes it.
            '';
          };
        };
      };
    }
  ) types';

  config = mkIf (config.nixflix.enable && cfg.enable) {
    nixflix.cleanuparr.arrs = mapAttrs (_: instances: {
      instances = mapAttrs (_: mapAttrs (_: mkDefault)) instances;
    }) defaults;

    systemd.services.cleanuparr-arrs = ready.mkSettingsService {
      description = "Configure Cleanuparr's *arr instances";

      script = ''
        set -euo pipefail

        BASE_URL="${api.baseUrl}"
        ${api.snippet}

        cleanuparr_login
        ${concatMapStrings mkTypeScript (attrNames types')}
      '';
    };
  };
}
