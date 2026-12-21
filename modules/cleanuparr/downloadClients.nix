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
  downloadarr = config.nixflix.downloadarr;

  nullableSecret =
    description:
    secrets.mkSecretOption {
      nullable = true;
      inherit description;
    };

  fromDownloadarr =
    client: type: extra:
    let
      d = downloadarr.${client};
    in
    optionalAttrs d.enable {
      ${d.name} = {
        inherit type;
        host = "http://${d.host}:${toString d.port}";
        urlBase = if d.urlBase == "" then null else d.urlBase;
      }
      // extra d;
    };

  defaultClients =
    fromDownloadarr "sabnzbd" "Sabnzbd" (d: {
      inherit (d) apiKey;
    })
    // fromDownloadarr "qbittorrent" "qBittorrent" (d: {
      inherit (d) username password;
    })
    // fromDownloadarr "rtorrent" "rTorrent" (d: {
      inherit (d) username password;
    })
    // fromDownloadarr "deluge" "Deluge" (d: {
      inherit (d) password;
    })
    // fromDownloadarr "transmission" "Transmission" (d: {
      inherit (d) username password;
    });

  mkClientScript =
    name: client:
    let
      jqSecrets = secrets.mkJqSecretArgs {
        inherit (client) username password apiKey;
        httpAuthUsername = client.httpAuth.username;
        httpAuthPassword = client.httpAuth.password;
      };
      orNull = field: "(${jqSecrets.refs.${field}} | if . == \"\" then null else . end)";
    in
    ''
      PAYLOAD=$(${pkgs.jq}/bin/jq -n ${jqSecrets.flagsString} \
        --arg name ${escapeShellArg name} \
        --argjson rest ${
          escapeShellArg (
            builtins.toJSON {
              enabled = client.enable;
              typeName = client.type;
              httpAuthType = client.httpAuth.type;
              inherit (client) host urlBase externalUrl;
              downloadDirectorySource = client.downloadDirectory.source;
              downloadDirectoryTarget = client.downloadDirectory.target;
            }
          )
        } \
        '$rest + {
          name: $name,
          username: ${orNull "username"},
          password: ${orNull "password"},
          apiKey: ${orNull "apiKey"},
          httpAuthUsername: ${orNull "httpAuthUsername"},
          httpAuthPassword: ${orNull "httpAuthPassword"}
        }')
      ID=$(echo "$CURRENT" | ${pkgs.jq}/bin/jq -r --arg name ${escapeShellArg name} \
        'first(.clients[] | select(.name == $name) | .id) // empty')
      if [ -n "$ID" ]; then
        echo "Updating download client ${name}..."
        printf '%s' "$PAYLOAD" | cleanuparr_request PUT "/api/configuration/download_client/$ID"
      else
        echo "Adding download client ${name}..."
        printf '%s' "$PAYLOAD" | cleanuparr_request POST /api/configuration/download_client
      fi
    '';
in
{
  options.nixflix.cleanuparr.downloadClients = mkOption {
    type = types.attrsOf (
      types.submodule {
        options = {
          enable = mkOption {
            type = types.bool;
            default = true;
            description = "Whether Cleanuparr uses this download client.";
          };

          type = mkOption {
            type = types.enum [
              "qBittorrent"
              "Deluge"
              "Transmission"
              "uTorrent"
              "rTorrent"
              "Sabnzbd"
            ];
            description = "Type of the download client.";
          };

          host = mkOption {
            type = types.str;
            example = "http://127.0.0.1:8080";
            description = "URL of the download client, without `urlBase`.";
          };

          urlBase = mkOption {
            type = types.nullOr types.str;
            default = null;
            example = "transmission";
            description = "Path of the download client under `host`. For rTorrent, the path of its XML-RPC endpoint.";
          };

          username = nullableSecret "Username for the download client.";
          password = nullableSecret "Password for the download client.";
          apiKey = nullableSecret "API key for the download client. SABnzbd needs one.";

          httpAuth = {
            type = mkOption {
              type = types.enum [
                "Basic"
                "Digest"
              ];
              default = "Basic";
              description = "HTTP authentication scheme of a reverse proxy in front of the download client.";
            };

            username = nullableSecret "HTTP authentication username of a reverse proxy in front of the download client.";
            password = nullableSecret "HTTP authentication password of a reverse proxy in front of the download client.";
          };

          externalUrl = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = "URL that Cleanuparr links to in its UI and notifications.";
          };

          downloadDirectory = {
            source = mkOption {
              type = types.nullOr types.str;
              default = null;
              example = "/downloads";
              description = "Download directory as the download client sees it, when Cleanuparr sees it at another path.";
            };

            target = mkOption {
              type = types.nullOr types.str;
              default = null;
              example = "/data/downloads";
              description = "Download directory as Cleanuparr sees it. Replaces `downloadDirectory.source` in paths.";
            };
          };
        };
      }
    );
    default = { };
    example = literalExpression ''
      {
        qBittorrent = {
          type = "qBittorrent";
          host = "http://127.0.0.1:8080";
          username = "admin";
          password._secret = "/run/secrets/qbittorrent-password";
        };
      }
    '';
    description = ''
      Download clients that Cleanuparr cleans up, by name. Nixflix adds the SABnzbd, qBittorrent,
      rTorrent, Deluge and Transmission clients that are enabled in `nixflix.downloadarr`, with the same
      names and connection settings, and settings declared for them are merged in. Use `lib.mkForce` to
      leave them out.

      Download clients in Cleanuparr that are not declared here are deleted, also when this is empty.
      Deleting one also deletes its seeding rules and its other download cleaner settings.
    '';
  };

  config = mkIf (config.nixflix.enable && cfg.enable) {
    nixflix.cleanuparr.downloadClients = mapAttrs (_: mapAttrs (_: mkDefault)) defaultClients;

    systemd.services.cleanuparr-download-clients = ready.mkSettingsService {
      description = "Configure Cleanuparr's download clients";

      script = ''
        set -euo pipefail

        BASE_URL="${api.baseUrl}"
        ${api.snippet}

        cleanuparr_login
        cleanuparr_request GET /api/configuration/download_client
        CURRENT="$BODY"

        for ID in $(echo "$CURRENT" | ${pkgs.jq}/bin/jq -r \
            --argjson declared ${escapeShellArg (builtins.toJSON (attrNames cfg.downloadClients))} \
            '.clients[] | select(.name as $n | $declared | index($n) | not) | .id'); do
          echo "Deleting undeclared download client $ID..."
          cleanuparr_request DELETE "/api/configuration/download_client/$ID"
        done

        ${concatStrings (mapAttrsToList mkClientScript cfg.downloadClients)}
      '';
    };
  };
}
