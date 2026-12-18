{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  ready = import ../../lib/readyTargets.nix { app = "seerr"; };
  inherit (config) nixflix;
  cfg = nixflix.seerr;
  mkSecureCurl = import ../../lib/mk-secure-curl.nix { inherit lib pkgs; };
  metadataUrl = "http://${cfg.connectionAddress}:${toString cfg.port}/api/v1/settings/metadatas";

  provider =
    kind:
    mkOption {
      type = types.enum [
        "tmdb"
        "tvdb"
      ];
      default = "tmdb";
      description = ''
        Where Seerr gets the seasons and episodes of ${kind}: `tmdb` for The Movie Database, or `tvdb` for TheTVDB.
        Movies always come from The Movie Database.

        Use `tvdb` when Sonarr and Jellyfin number episodes by TheTVDB, so that Seerr's seasons match theirs.

        Seerr tests the provider over the internet before it saves a change, so a change fails when Seerr cannot reach it.
      '';
    };
in
{
  options.nixflix.seerr.settings.metadata = mkOption {
    type = types.submodule {
      options = {
        tv = provider "TV shows";
        anime = provider "anime";
      };
    };
    default = { };
    description = "Metadata providers for TV shows and anime in Seerr, which Seerr calls \"Metadata Providers\".";
  };

  config = mkIf (nixflix.enable && cfg.enable) {
    systemd.services.seerr-metadata = ready.mkSettingsService {
      description = "Configure Seerr metadata providers";
      wantedBy = [ "multi-user.target" ];
      startLimitBurst = 2;
      startLimitIntervalSec = 90;

      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        Restart = "on-failure";
        RestartSec = 5;
        RestartMode = "direct";
        TimeoutStartSec = 25;
      };

      script = ''
        set -euo pipefail

        DESIRED=${escapeShellArg (builtins.toJSON cfg.settings.metadata)}

        CURRENT=$(${
          mkSecureCurl cfg.apiKey {
            url = metadataUrl;
            extraArgs = "-fS";
          }
        })

        if printf '%s\n' "$CURRENT" "$DESIRED" | ${pkgs.jq}/bin/jq -se '.[0] == .[1]' >/dev/null; then
          echo "Metadata providers are already up to date"
          exit 0
        fi

        echo "Configuring metadata providers..."

        PROVIDER_TEST="Seerr tests each provider over the internet before it saves them"

        if ! RESPONSE=$(printf '%s' "$DESIRED" | ${
          mkSecureCurl cfg.apiKey {
            url = metadataUrl;
            method = "PUT";
            headers."Content-Type" = "application/json";
            data = "@-";
            extraArgs = ''-S --max-time 20 -w "\n%{http_code}"'';
          }
        }); then
          echo "Failed to configure metadata providers: Seerr did not answer. $PROVIDER_TEST, which can take long when one is slow or unreachable." >&2
          exit 1
        fi

        HTTP_CODE=$(echo "$RESPONSE" | tail -n1)
        if [ "$HTTP_CODE" != "200" ]; then
          echo "Failed to configure metadata providers (HTTP $HTTP_CODE). $PROVIDER_TEST:" >&2
          echo "$RESPONSE" | head -n-1 >&2
          exit 1
        fi

        echo "Metadata providers configured"
      '';
    };
  };
}
