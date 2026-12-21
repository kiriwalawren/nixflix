{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  ready = import ../../lib/readyTargets.nix { app = "cleanuparr"; };
  cfg = config.nixflix.cleanuparr;
  api = import ./api.nix { inherit lib pkgs cfg; };
  jsonFormat = pkgs.formats.json { };

  clientSettingOption =
    what: endpoint:
    mkOption {
      inherit (jsonFormat) type;
      default = { };
      description = ''
        Cleanuparr's ${what} settings for this download client, as its API names them. Run
        `curl -H "X-Api-Key: <key>" http://127.0.0.1:11011${endpoint}/<client id>` to see them.
        Settings that are not declared get Cleanuparr's default.
      '';
    };

  mkSeedingRulesScript =
    name: rules:
    let
      write = rule: ''
        RULE_ID=$(echo "$RULES" | ${pkgs.jq}/bin/jq -r --arg name ${escapeShellArg rule.name} \
          'first(.[] | select(.name == $name) | .id) // empty')
        if [ -n "$RULE_ID" ]; then
          ${api.json "seeding-rule" rule} | cleanuparr_request PUT "/api/seeding-rules/$RULE_ID"
        else
          ${api.json "seeding-rule" rule} | cleanuparr_request POST "/api/seeding-rules/$ID"
        fi
      '';
    in
    ''
      echo "Applying the seeding rules of ${name}..."
      cleanuparr_request GET "/api/seeding-rules/$ID"
      RULES="$BODY"
      for RULE_ID in $(echo "$RULES" | ${pkgs.jq}/bin/jq -r \
          --argjson declared ${escapeShellArg (builtins.toJSON (map (r: r.name) rules))} \
          '.[] | select(.name as $n | $declared | index($n) | not) | .id'); do
        echo "Deleting undeclared seeding rule $RULE_ID..."
        cleanuparr_request DELETE "/api/seeding-rules/$RULE_ID"
      done

      ${concatMapStrings write rules}
      ${optionalString (rules != [ ]) ''
        cleanuparr_request GET "/api/seeding-rules/$ID"
        echo "$BODY" | ${pkgs.jq}/bin/jq -c \
            --argjson order ${escapeShellArg (builtins.toJSON (map (r: r.name) rules))} \
            '. as $rules | {orderedIds: [$order[] as $n | $rules[] | select(.name == $n) | .id]}' \
          | cleanuparr_request PUT "/api/seeding-rules/$ID/reorder"
      ''}
    '';

  mkClientScript = name: client: ''
    ID=$(echo "$CLIENTS" | ${pkgs.jq}/bin/jq -r --arg name ${escapeShellArg name} \
      'first(.clients[] | select(.name == $name) | .id)')
    echo "Applying the download cleaner settings of ${name}..."
    ${api.json "unlinked" client.unlinked} | cleanuparr_request PUT "/api/unlinked-config/$ID"
    ${api.json "dead-torrent" client.deadTorrent} | cleanuparr_request PUT "/api/dead-torrent-config/$ID"
    ${
      if client.orphanedFiles != { } then
        ''${api.json "orphaned-files" client.orphanedFiles} | cleanuparr_request PUT "/api/orphaned-files-config/$ID"''
      else
        ''
          echo "$CLEANER" | ${pkgs.jq}/bin/jq -c --arg id "$ID" \
              'first(.clients[] | select(.downloadClientId == $id) | .orphanedFilesConfig | select(.enabled) | .enabled = false) // empty' \
            | while IFS= read -r CONFIG; do
                printf '%s' "$CONFIG" | cleanuparr_request PUT "/api/orphaned-files-config/$ID"
              done
        ''
    }
    ${optionalString (client.type != "Sabnzbd") (mkSeedingRulesScript name client.seedingRules)}
  '';
in
{
  options.nixflix.cleanuparr = {
    settings.downloadCleaner = api.settingsOption {
      what = "download cleaner";
      service = "cleanuparr-download-cleaner";
      endpoint = "/api/configuration/download_cleaner";
      example = {
        enabled = true;
        cronExpression = "0 0 * * * ?";
      };
    };

    downloadClients = mkOption {
      type = types.attrsOf (
        types.submodule {
          options = {
            seedingRules = mkOption {
              type = types.listOf (
                types.submodule {
                  freeformType = jsonFormat.type;
                  options.name = mkOption {
                    type = types.str;
                    description = "Name of the seeding rule.";
                  };
                }
              );
              default = [ ];
              example = [
                {
                  name = "Movies";
                  categories = [ "radarr" ];
                  maxRatio = 2;
                  maxSeedTime = 336;
                }
              ];
              description = ''
                Seeding rules of this torrent client, with the fields as Cleanuparr's API names them.
                The first rule that matches a torrent applies, so their order is their priority.

                Rules in Cleanuparr that are not declared here are deleted, also when this is empty.
                SABnzbd has none.
              '';
            };

            unlinked = clientSettingOption "unlinked download" "/api/unlinked-config";
            deadTorrent = clientSettingOption "dead torrent" "/api/dead-torrent-config";
            orphanedFiles = clientSettingOption "orphaned file" "/api/orphaned-files-config" // {
              description = ''
                Cleanuparr's orphaned file settings for this download client, as its API names them. Run
                `curl -H "X-Api-Key: <key>" http://127.0.0.1:11011/api/configuration/download_cleaner` to see them.
                Settings that are not declared get Cleanuparr's default.

                Cleanuparr needs `orphanedDirectory` whenever it saves these, so when this is empty Nixflix only
                turns orphaned file handling off.
              '';
            };
          };
        }
      );
    };
  };

  config = mkIf (config.nixflix.enable && cfg.enable) {
    assertions =
      mapAttrsToList (name: client: {
        assertion = client.type == "Sabnzbd" -> client.seedingRules == [ ];
        message = "`nixflix.cleanuparr.downloadClients.${name}` is a SABnzbd client, which has no seeding rules.";
      }) cfg.downloadClients
      ++ mapAttrsToList (name: client: {
        assertion = length (unique (map (r: r.name) client.seedingRules)) == length client.seedingRules;
        message = "`nixflix.cleanuparr.downloadClients.${name}.seedingRules` has two rules with the same name.";
      }) cfg.downloadClients;

    systemd.services.cleanuparr-download-cleaner = ready.mkSettingsService {
      description = "Configure Cleanuparr's download cleaner";
      after = [ "cleanuparr-download-clients.service" ];
      requires = [ "cleanuparr-download-clients.service" ];
      script = api.script ''
        echo "Applying download cleaner settings..."
        ${api.json "download-cleaner" cfg.settings.downloadCleaner} \
          | cleanuparr_request PUT /api/configuration/download_cleaner

        cleanuparr_request GET /api/configuration/download_client
        CLIENTS="$BODY"
        cleanuparr_request GET /api/configuration/download_cleaner
        CLEANER="$BODY"
        ${concatStrings (mapAttrsToList mkClientScript cfg.downloadClients)}
      '';
    };
  };
}
