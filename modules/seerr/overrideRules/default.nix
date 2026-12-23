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
  mkRetry = import ../../../lib/mkRetry.nix { inherit lib; };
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
          RESOLVED=$(${
            seerrCurl { url = "${seerrUrl}/service/${kind}/$SERVER_ID"; }
          } | ${jq} --argjson names "$NAMES" ${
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

  keywordNames = unique (filter isString (concatMap (r: r.keywords) rules));
  genreNames = filterAttrs (_: names: names != [ ]) (
    genAttrs [ "radarr" "sonarr" ] (
      kind:
      unique (filter isString (concatMap (r: r.genres) (filter (r: kindOf r.service == kind) rules)))
    )
  );
  tmdbCurl =
    url:
    seerrCurl {
      inherit url;
      extraArgs = "-fS --max-time 15";
    };

  languageCodes = unique (concatMap (r: r.languages) rules);

  # Seerr asks TMDB for these, so only rules that use names or languages need the internet
  lookUpNames = mkRetry { what = "look up TMDB keywords, genres and languages in Seerr"; } ''
    LOOKUP='{"keywords": {}, "genres": {}}'
    ${concatMapStrings (name: ''
      MATCHES='[]'
      QUERY=$(${jq} -rn --arg name ${escapeShellArg name} '$name | @uri')
      PAGE=1
      while :; do
        RESULTS=$(${tmdbCurl "${seerrUrl}/search/keyword?query=$QUERY&page=$PAGE"})
        MATCHES=$(echo "$RESULTS" | ${jq} -c --argjson matches "$MATCHES" --arg name ${escapeShellArg name} \
          '$matches + [.results[] | select((.name | ascii_downcase) == ($name | ascii_downcase)) | .id]')
        if [ "$PAGE" -ge "$(echo "$RESULTS" | ${jq} '.total_pages')" ] || [ "$PAGE" -ge 5 ]; then
          break
        fi
        PAGE=$((PAGE + 1))
      done
      LOOKUP=$(echo "$LOOKUP" | ${jq} -c --arg name ${escapeShellArg name} --argjson ids "$MATCHES" '.keywords[$name] = $ids')
    '') keywordNames}
    ${concatMapStrings (kind: ''
      GENRES=$(${tmdbCurl "${seerrUrl}/genres/${if kind == "radarr" then "movie" else "tv"}?language=en"})
      LOOKUP=$(echo "$LOOKUP" | ${jq} -c --argjson genres "$GENRES" '.genres.${kind} = $genres')
    '') (attrNames genreNames)}
    ${optionalString (languageCodes != [ ]) ''
      LANGUAGES=$(${tmdbCurl "${seerrUrl}/languages"})
      LOOKUP=$(echo "$LOOKUP" | ${jq} -c --argjson languages "$LANGUAGES" '.languages = $languages')
    ''}
    echo "$LOOKUP" > "$LOOKUP_FILE"
  '';
  needsLookup = keywordNames != [ ] || genreNames != { } || languageCodes != [ ];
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

        ${
          if needsLookup then
            ''
              LOOKUP_FILE=$(mktemp)
              trap 'rm -f "$LOOKUP_FILE"' EXIT
              ${lookUpNames}
              NAMES=$(${jq} ${plan.names { inherit genreNames languageCodes; }} "$LOOKUP_FILE")
              if [ "$(echo "$NAMES" | ${jq} '.errors | length')" != 0 ]; then
                echo "$NAMES" | ${jq} -r '.errors[]' >&2
                exit 1
              fi
            ''
          else
            ''
              NAMES='{"keywords": {}, "genres": {}}'
            ''
        }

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
