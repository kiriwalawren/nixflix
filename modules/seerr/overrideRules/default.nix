{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  ready = import ../../../lib/readyTargets.nix { app = "seerr"; };
  inherit (config) nixflix;
  cfg = nixflix.seerr;
  mkSecureCurl = import ../../../lib/mk-secure-curl.nix { inherit lib pkgs; };
  plan = import ./plan.nix { inherit lib; };
  jq = "${pkgs.jq}/bin/jq";
  seerrUrl = "http://${cfg.connectionAddress}:${toString cfg.port}/api/v1";

  seerrCurl = args: mkSecureCurl cfg.apiKey ({ extraArgs = "-fS --max-time 30"; } // args);

  rules = imap1 (index: rule: rule // { inherit index; }) cfg.settings.overrideRules;
  kindOf = service: if cfg.radarr ? ${service} then "radarr" else "sonarr";

  resolveServers =
    kind:
    let
      byService = groupBy (r: r.service) (filter (r: kindOf r.service == kind) rules);
    in
    optionalString (byService != { }) ''
      SERVERS=$(${seerrCurl { url = "${seerrUrl}/settings/${kind}"; }})
      ${concatStringsSep "\n" (
        mapAttrsToList (service: serviceRules: ''
          SERVER_ID=$(echo "$SERVERS" | ${jq} -r --arg name ${escapeShellArg service} 'first(.[] | select(.name == $name) | .id) // empty')
          if [ -z "$SERVER_ID" ]; then
            echo "Error: Seerr has no ${kind} server named ${service}" >&2
            exit 1
          fi
          RESOLVED=$(${seerrCurl { url = "${seerrUrl}/service/${kind}/$SERVER_ID"; }} | ${jq} ${
            plan.resolve {
              field = "${kind}ServiceId";
              rules = serviceRules;
            }
          })
          echo "$RESOLVED" | ${jq} -r '.warnings[]' >&2
          DESIRED=$(echo "$RESOLVED" | ${jq} -c --argjson desired "$DESIRED" '$desired + .rules')
        '') byService
      )}
    '';
in
{
  imports = [ ./options.nix ];

  config = mkIf (nixflix.enable && cfg.enable) {
    assertions = map (r: {
      assertion = cfg.radarr ? ${r.service} != cfg.sonarr ? ${r.service};
      message = "`nixflix.seerr.settings.overrideRules` has a rule for the service `${r.service}`, which must be the name of exactly one server in `nixflix.seerr.radarr` or `nixflix.seerr.sonarr`.";
    }) cfg.settings.overrideRules;

    systemd.services.seerr-overriderules = ready.mkSettingsService {
      description = "Configure Seerr override rules";
      after = [
        "seerr-radarr.service"
        "seerr-sonarr.service"
      ];
      requires = [
        "seerr-radarr.service"
        "seerr-sonarr.service"
      ];

      serviceConfig.TimeoutStartSec = 120;

      script = ''
        set -euo pipefail

        DESIRED='[]'
        ${resolveServers "radarr"}
        ${resolveServers "sonarr"}

        PLAN=$(${
          seerrCurl { url = "${seerrUrl}/overrideRule"; }
        } | ${jq} --argjson desired "$DESIRED" ${plan.diff})

        if [ "$(echo "$PLAN" | ${jq} '(.delete | length) + (.create | length)')" = 0 ]; then
          echo "Override rules are already up to date"
          exit 0
        fi

        for id in $(echo "$PLAN" | ${jq} -r '.delete[]'); do
          echo "Deleting override rule $id"
          ${
            seerrCurl {
              url = "${seerrUrl}/overrideRule/$id";
              method = "DELETE";
            }
          } >/dev/null
        done

        echo "$PLAN" | ${jq} -c '.create[]' | while read -r rule; do
          echo "Creating override rule: $rule"
          printf '%s' "$rule" | ${
            seerrCurl {
              url = "${seerrUrl}/overrideRule";
              method = "POST";
              headers."Content-Type" = "application/json";
              data = "@-";
            }
          } >/dev/null
        done

        echo "Override rules configured"
      '';
    };
  };
}
