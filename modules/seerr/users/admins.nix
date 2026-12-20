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
  mkRetry = import ../../../lib/mkRetry.nix { inherit lib; };
  jq = "${pkgs.jq}/bin/jq";

  seerrUrl = "http://${cfg.connectionAddress}:${toString cfg.port}/api/v1";
  jellyfinUrl = "${
    if cfg.jellyfin.useSsl then "https" else "http"
  }://${cfg.jellyfin.hostname}:${toString cfg.jellyfin.port}${cfg.jellyfin.urlBase}";

  adminPermission = 2;
  demotedPermissions = bitAnd cfg.settings.users.defaultPermissions (bitNot adminPermission);

  seerrCurl = args: mkSecureCurl cfg.apiKey ({ extraArgs = "-fS --max-time 10"; } // args);
  seerrPost =
    url:
    seerrCurl {
      inherit url;
      method = "POST";
      headers."Content-Type" = "application/json";
      data = "@-";
    };
in
{
  config = mkIf (nixflix.enable && cfg.enable && cfg.settings.users.syncJellyfinAdmins) {
    assertions = [
      {
        assertion = cfg.jellyfin.apiKey != null;
        message = "`nixflix.seerr.settings.users.syncJellyfinAdmins` reads Jellyfin's administrators with `nixflix.seerr.jellyfin.apiKey`. Set it, or enable `nixflix.jellyfin` with an `apiKey`.";
      }
    ];

    systemd.services.seerr-admins = ready.mkSettingsService {
      description = "Give Jellyfin administrators admin permissions in Seerr";
      wantedBy = [ "multi-user.target" ];
      after = [
        "seerr-users.service"
        "seerr-jellyfin.service"
      ];
      requires = [
        "seerr-users.service"
        "seerr-jellyfin.service"
      ];

      serviceConfig = {
        RemainAfterExit = false;
        TimeoutStartSec = 90;
      };

      script = mkRetry { what = "sync Seerr admins with Jellyfin"; } ''
        set -euo pipefail

        JELLYFIN_ADMINS=$(${
          mkSecureCurl cfg.jellyfin.apiKey {
            url = "${jellyfinUrl}/Users";
            apiKeyHeader = "Authorization";
            apiKeyTemplate = ''MediaBrowser Token=\"{{apiKey:trim}}\"'';
            extraArgs = "-fS --max-time 10";
          }
        } | ${jq} -c '[.[] | select(.Policy.IsAdministrator) | .Id | gsub("-"; "") | ascii_downcase]')

        seerr_users() {
          ${seerrCurl { url = "${seerrUrl}/user?take=1000000"; }} \
            | ${jq} -c '[.results[] | select(.jellyfinUserId != null)
                | { id, permissions, jellyfinUserId: (.jellyfinUserId | gsub("-"; "") | ascii_downcase) }]'
        }

        USERS=$(seerr_users)

        MISSING=$(printf '%s\n' "$JELLYFIN_ADMINS" "$USERS" | ${jq} -sc '.[0] - [.[1][].jellyfinUserId]')
        if [ "$MISSING" != "[]" ]; then
          echo "Importing $(printf '%s' "$MISSING" | ${jq} length) Jellyfin administrators into Seerr..."
          printf '%s' "$MISSING" | ${jq} -c '{ jellyfinUserIds: . }' \
            | ${seerrPost "${seerrUrl}/user/import-from-jellyfin"} >/dev/null
          USERS=$(seerr_users)
        fi

        CHANGES=$(printf '%s\n' "$JELLYFIN_ADMINS" "$USERS" | ${jq} -rs --argjson demoted ${toString demotedPermissions} '
          .[0] as $admins
          | .[1][]
          | select(.id != 1)
          | ((.permissions / ${toString adminPermission} | floor) % 2 == 1) as $seerrAdmin
          | (.jellyfinUserId | IN($admins[])) as $jellyfinAdmin
          | if $jellyfinAdmin and ($seerrAdmin | not) then "\(.id) \(.permissions + ${toString adminPermission})"
            elif $seerrAdmin and ($jellyfinAdmin | not) then "\(.id) \($demoted)"
            else empty
            end')

        if [ -z "$CHANGES" ]; then
          echo "Seerr admins are already up to date"
          exit 0
        fi

        while read -r id permissions; do
          echo "Setting the permissions of Seerr user $id to $permissions"
          printf '{"permissions": %s}' "$permissions" \
            | ${seerrPost "${seerrUrl}/user/$id/settings/permissions"} >/dev/null
        done <<<"$CHANGES"

        echo "Seerr admins synced"
      '';
    };

    systemd.timers.seerr-admins = {
      wantedBy = [ "timers.target" ];
      timerConfig.OnCalendar = "hourly";
    };
  };
}
