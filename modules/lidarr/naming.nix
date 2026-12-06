{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  cfg = config.nixflix.lidarr;
  naming = cfg.config.naming;
  mkSecureCurl = import ../../lib/mk-secure-curl.nix { inherit lib pkgs; };
  mkWaitForApiScript = import ../arr-common/mkWaitForApiScript.nix { inherit lib pkgs; };
in
{
  options.nixflix.lidarr.config.naming = {
    renameTracks = mkOption {
      type = types.bool;
      default = true;
      description = ''
        Rename imported tracks using `standardTrackFormat` and `multiDiscTrackFormat`.

        Lidarr's own default is `false`. With renaming off, Lidarr keeps each file's original name
        and puts it directly in the artist folder, so Jellyfin and Navidrome cannot group tracks
        into albums.
      '';
    };

    standardTrackFormat = mkOption {
      type = types.str;
      default = "{Album Title} ({Release Year})/{Artist Name} - {Album Title} - {track:00} - {Track Title}";
      description = ''
        Path and file name for tracks on single-disc releases, relative to the artist folder.
        A `/` creates a subfolder.
      '';
    };

    multiDiscTrackFormat = mkOption {
      type = types.str;
      default = "{Album Title} ({Release Year})/{Medium Format} {medium:00}/{Artist Name} - {Album Title} - {track:00} - {Track Title}";
      example = "{Album Title} ({Release Year})/Disc {medium:00}/{Artist Name} - {Album Title} - {track:00} - {Track Title}";
      description = ''
        Path and file name for tracks on multi-disc releases, relative to the artist folder.

        The default uses Lidarr's `{Medium Format}`, which gives folder names like `CD 01` or
        `12 Vinyl 01`. Jellyfin only treats folders that start with words like `CD` or `Disc` as
        discs of one album, so it shows each vinyl side as a separate album. Use a fixed prefix
        such as `Disc {medium:00}` to avoid that.
      '';
    };
  };

  config = mkIf (config.nixflix.enable && cfg.enable && cfg.config.apiKey != null) {
    systemd.services."lidarr-naming" = {
      description = "Configure Lidarr track naming via API";
      after = [ "lidarr-config.service" ] ++ config.nixflix.serviceDependencies;
      requires = [ "lidarr-config.service" ] ++ config.nixflix.serviceDependencies;
      wantedBy = [ "multi-user.target" ];

      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStartPre = mkWaitForApiScript "lidarr" cfg.config;
      };

      script = ''
        set -eu

        BASE_URL="http://${cfg.config.hostConfig.bindAddress}:${builtins.toString cfg.config.hostConfig.port}${cfg.config.hostConfig.urlBase}/api/${cfg.config.apiVersion}"

        echo "Fetching current naming configuration..."
        CURRENT_CONFIG=$(${
          mkSecureCurl cfg.config.apiKey {
            url = "$BASE_URL/config/naming";
            extraArgs = "-Sf";
          }
        } 2>/dev/null)

        if [ -z "$CURRENT_CONFIG" ]; then
          echo "Failed to fetch naming configuration"
          exit 1
        fi

        CONFIG_ID=$(echo "$CURRENT_CONFIG" | ${pkgs.jq}/bin/jq -r '.id')

        DESIRED=$(${pkgs.jq}/bin/jq -n \
          --arg standardTrackFormat ${escapeShellArg naming.standardTrackFormat} \
          --arg multiDiscTrackFormat ${escapeShellArg naming.multiDiscTrackFormat} \
          '{
            renameTracks: ${boolToString naming.renameTracks},
            standardTrackFormat: $standardTrackFormat,
            multiDiscTrackFormat: $multiDiscTrackFormat
          }')

        NEW_CONFIG=$(${pkgs.jq}/bin/jq -n \
          --argjson current "$CURRENT_CONFIG" \
          --argjson desired "$DESIRED" \
          '$current * $desired')

        echo "Updating Lidarr naming configuration..."
        PUT_STATUS=$(${
          mkSecureCurl cfg.config.apiKey {
            url = "$BASE_URL/config/naming/$CONFIG_ID";
            method = "PUT";
            headers = {
              "Content-Type" = "application/json";
            };
            data = "$NEW_CONFIG";
            extraArgs = ''-So /tmp/put_response -w "%{http_code}"'';
          }
        })
        if [ "$PUT_STATUS" -ge 400 ]; then
          echo "PUT failed (HTTP $PUT_STATUS):"
          cat /tmp/put_response
          exit 1
        fi

        echo "Lidarr naming configuration complete"
      '';
    };
  };
}
