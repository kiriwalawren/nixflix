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

  rulesOption =
    kind: example:
    mkOption {
      type = types.attrsOf (
        types.submodule {
          freeformType = jsonFormat.type;
          options.enabled = mkOption {
            type = types.bool;
            default = true;
            description = "Whether Cleanuparr applies this rule.";
          };
        }
      );
      default = { };
      inherit example;
      description = ''
        ${kind} rules of the queue cleaner, by name, with the other fields as Cleanuparr's API names them.
        Run `curl -H "X-Api-Key: <key>" http://127.0.0.1:11011/api/queue-rules/${toLower kind}` to see them.

        Rules in Cleanuparr that are not declared here are deleted, also when this is empty.
      '';
    };

  # Pass 1 writes every rule disabled: Cleanuparr rejects enabled rules whose ranges overlap, also for a moment
  mkRulesScript =
    kind: rules:
    let
      path = "/api/queue-rules/${kind}";
      payload =
        name: rule: enabled:
        "${
          api.json "${kind}-rule" (rule // { inherit name; })
        } | ${pkgs.jq}/bin/jq -c '.enabled = ${boolToString enabled}'";
      write = name: rule: enabled: ''
        ID=$(echo "$CURRENT" | ${pkgs.jq}/bin/jq -r --arg name ${escapeShellArg name} \
          'first(.[] | select(.name == $name) | .id) // empty')
        if [ -n "$ID" ]; then
          ${payload name rule enabled} | cleanuparr_request PUT "${path}/$ID"
        else
          ${payload name rule enabled} | cleanuparr_request POST "${path}"
          cleanuparr_request GET "${path}"
          CURRENT="$BODY"
        fi
      '';
    in
    ''
      echo "Applying ${kind} rules..."
      cleanuparr_request GET "${path}"
      CURRENT="$BODY"

      for ID in $(echo "$CURRENT" | ${pkgs.jq}/bin/jq -r \
          --argjson declared ${escapeShellArg (builtins.toJSON (attrNames rules))} \
          '.[] | select(.name as $n | $declared | index($n) | not) | .id'); do
        echo "Deleting undeclared ${kind} rule $ID..."
        cleanuparr_request DELETE "${path}/$ID"
      done

      ${concatStrings (mapAttrsToList (name: rule: write name rule false) rules)}
      ${concatStrings (
        mapAttrsToList (name: rule: optionalString rule.enabled (write name rule true)) rules
      )}
    '';
in
{
  options.nixflix.cleanuparr = {
    settings.queueCleaner = api.settingsOption {
      what = "queue cleaner";
      service = "cleanuparr-queue-cleaner";
      endpoint = "/api/configuration/queue_cleaner";
      example = {
        enabled = true;
        cronExpression = "0 0/5 * * * ?";
        failedImport.maxStrikes = 3;
      };
    };

    queueRules = {
      stall = rulesOption "Stall" {
        "Stalled torrents" = {
          maxStrikes = 6;
          privacyType = "Both";
          minCompletionPercentage = 0;
          maxCompletionPercentage = 100;
        };
      };

      slow = rulesOption "Slow" {
        "Slow public torrents" = {
          maxStrikes = 3;
          minSpeed = "100KB";
          maxCompletionPercentage = 100;
        };
      };
    };
  };

  config = mkIf (config.nixflix.enable && cfg.enable) {
    systemd.services.cleanuparr-queue-cleaner = ready.mkSettingsService {
      description = "Configure Cleanuparr's queue cleaner";
      script = api.script ''
        echo "Applying queue cleaner settings..."
        ${api.json "queue-cleaner" cfg.settings.queueCleaner} \
          | cleanuparr_request PUT /api/configuration/queue_cleaner

        ${mkRulesScript "stall" cfg.queueRules.stall}
        ${mkRulesScript "slow" cfg.queueRules.slow}
      '';
    };
  };
}
