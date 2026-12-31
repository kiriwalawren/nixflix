# Settings → Library → Sonarr and Radarr: Bazarr's connections to them, and
# a service for each that checks Bazarr can reach it.
{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  secrets = import ../../lib/secrets { inherit lib; };
  cfg = config.nixflix.bazarr;
  ready = import ../../lib/readyTargets.nix { app = "bazarr"; };
  mkSecureCurl = import ../../lib/mk-secure-curl.nix { inherit lib pkgs; };
  mkRetry = import ../../lib/mkRetry.nix { inherit lib; };

  inherit (cfg.library) sonarr radarr;

  boolOpt =
    default: description:
    mkOption {
      type = types.bool;
      inherit default description;
    };
  enumOpt =
    choices: default: description:
    mkOption {
      # A null default also allows null
      type = (if default == null then types.nullOr else id) (types.enum choices);
      inherit default description;
    };
in
{
  options.nixflix.bazarr.library =
    let
      mkLibrary =
        {
          app,
          name,
          items,
          extraOptions,
        }:
        let
          fromArr = attr: {
            default = getAttrFromPath (splitString "." attr) config.nixflix.${app};
            defaultText = literalExpression "config.nixflix.${app}.${attr}";
          };
        in
        {
          enable = mkOption (
            fromArr "enable"
            // {
              type = types.bool;
              description = "Whether Bazarr connects to ${name}.";
            }
          );

          host = {
            address = mkOption (
              fromArr "connectionAddress"
              // {
                type = types.nonEmptyStr;
                description = "Host name or IPv4 address of ${name}.";
              }
            );
            port = mkOption (
              fromArr "config.hostConfig.port"
              // {
                type = types.port;
                description = "Port of ${name}.";
              }
            );
            baseUrl = mkOption (
              fromArr "config.hostConfig.urlBase"
              // {
                type = types.str;
                example = "/${app}";
                description = "Base URL of ${name}, when it is served under a path.";
              }
            );
            httpTimeout = enumOpt [
              60
              120
              180
              240
              300
              600
            ] 60 "Seconds to wait for ${name} to answer a request.";
            apiKey = secrets.mkSecretOption {
              nullable = true;
              type = types.nonEmptyStr;
              default = if config.nixflix.${app}.enable then config.nixflix.${app}.config.apiKey else null;
              defaultText = literalExpression "config.nixflix.${app}.config.apiKey when nixflix.${app} is enabled locally, or null";
              description = ''
                API key of ${name}. Must be set explicitly when using a remote
                ${name} instance.
              '';
            };
            ssl = boolOpt false "Whether to connect to ${name} over HTTPS.";
          };

          syncOnLiveConnection = boolOpt true ''
            Whether to sync ${items} whenever Bazarr connects or reconnects to
            ${name}'s live feed, so it is up to date.
          '';
          excludedTags = mkOption {
            # Bazarr resets the list to [ ] when a tag has other characters
            type = types.listOf (types.strMatching "[a-z0-9_-]+");
            default = [ ];
            example = [ "no-subtitles" ];
            description = ''
              ${name} tags whose ${items} get no subtitles downloaded
              automatically. Tags are lowercase, as ${name} stores them.
            '';
          };
          downloadOnlyMonitored = boolOpt false ''
            Whether to download subtitles automatically only for ${items}
            that are monitored in ${name}.
          '';
          deferSearch = boolOpt false ''
            Whether to wait for the scheduled search, instead of searching for
            subtitles as soon as ${items} are imported. A search can still be
            triggered through Bazarr's `/api/webhooks/${app}` endpoint.
          '';
          pathMappings = mkOption {
            type = types.listOf (
              types.submodule {
                options = {
                  ${app} = mkOption {
                    type = types.nonEmptyStr;
                    example = "/data/${app}";
                    description = "Part of a path as ${name} reports it.";
                  };
                  bazarr = mkOption {
                    type = types.nonEmptyStr;
                    example = "/mnt/${app}";
                    description = "What Bazarr replaces it with.";
                  };
                };
              }
            );
            default = [ ];
            example = literalExpression ''[ { ${app} = "D:\\Media"; bazarr = "/data/media"; } ]'';
            description = ''
              Substitutions that turn the file paths ${name} reports into
              paths Bazarr can open. Only needed when the two see the same
              files under different paths, such as on different hosts or in
              containers with different mounts.

              Mappings that are not declared are deleted, also when this is
              empty.
            '';
          };
        }
        // extraOptions;
    in
    {
      sonarr = mkLibrary {
        app = "sonarr";
        name = "Sonarr";
        items = "episodes";
        extraOptions = {
          excludedSeriesTypes = mkOption {
            type = types.listOf (
              types.enum [
                "standard"
                "anime"
                "daily"
              ]
            );
            default = [ ];
            example = [ "anime" ];
            description = ''
              Sonarr series types whose episodes get no subtitles downloaded
              automatically.
            '';
          };
          syncOnlyMonitored = enumOpt [ "series" "episodes" ] null ''
            Which series and episodes Bazarr syncs from Sonarr:

            - `null`: all of them.
            - `"series"`: only monitored series.
            - `"episodes"`: only monitored episodes of monitored series, which
              helps with long series that have many seasons.

            To sync changes to an unmonitored item, monitor it again in Sonarr.
          '';
          excludeSeasonZero = boolOpt false ''
            Whether episodes of season zero (extras) get no subtitles downloaded
            automatically.
          '';
        };
      };

      radarr = mkLibrary {
        app = "radarr";
        name = "Radarr";
        items = "movies";
        extraOptions = {
          syncOnlyMonitored = boolOpt false ''
            Whether Bazarr syncs only movies that are monitored in Radarr. To
            sync changes to an unmonitored movie, monitor it again in Radarr.
          '';
        };
      };
    };

  config = mkIf (config.nixflix.enable && cfg.enable) {
    assertions =
      map
        ({ app, name }: {
          assertion = cfg.library.${app}.enable -> cfg.settings.${app}.apikey != null;
          message = "Bazarr needs the API key of the ${name} it connects to. Either enable `nixflix.${app}`, set `nixflix.bazarr.library.${app}.host.apiKey`, or turn off `nixflix.bazarr.library.${app}.enable`.";
        })
        [
          {
            app = "sonarr";
            name = "Sonarr";
          }
          {
            app = "radarr";
            name = "Radarr";
          }
        ];

    nixflix.bazarr.settings =
      let
        connection = library: {
          ip = mkIf library.enable (mkDefault library.host.address);
          port = mkIf library.enable (mkDefault library.host.port);
          base_url = mkIf library.enable (mkDefault library.host.baseUrl);
          http_timeout = mkIf library.enable (mkDefault library.host.httpTimeout);
          apikey = mkIf library.enable (mkDefault library.host.apiKey);
          ssl = mkIf library.enable (mkDefault library.host.ssl);
          excluded_tags = mkIf library.enable (mkDefault library.excludedTags);
          only_monitored = mkIf library.enable (mkDefault library.downloadOnlyMonitored);
          defer_search_signalr = mkIf library.enable (mkDefault library.deferSearch);
        };

        # Bazarr stores each path mapping as [ from to ]
        pathMappings =
          app: library:
          mkIf library.enable (
            mkDefault (
              map (mapping: [
                mapping.${app}
                mapping.bazarr
              ]) library.pathMappings
            )
          );
      in
      {
        general = {
          use_sonarr = mkDefault sonarr.enable;
          use_radarr = mkDefault radarr.enable;
          path_mappings = pathMappings "sonarr" sonarr;
          path_mappings_movie = pathMappings "radarr" radarr;
        };
        sonarr = connection sonarr // {
          series_sync_on_live = mkIf sonarr.enable (mkDefault sonarr.syncOnLiveConnection);
          excluded_series_types = mkIf sonarr.enable (mkDefault sonarr.excludedSeriesTypes);
          exclude_season_zero = mkIf sonarr.enable (mkDefault sonarr.excludeSeasonZero);
          sync_only_monitored_series = mkIf sonarr.enable (mkDefault (sonarr.syncOnlyMonitored != null));
          sync_only_monitored_episodes = mkIf sonarr.enable (
            mkDefault (sonarr.syncOnlyMonitored == "episodes")
          );
        };
        radarr = connection radarr // {
          movies_sync_on_live = mkIf radarr.enable (mkDefault radarr.syncOnLiveConnection);
          sync_only_monitored_movies = mkIf radarr.enable (mkDefault radarr.syncOnlyMonitored);
        };
      };

    systemd.services =
      let
        # Fails until Bazarr gets a version from the library app's API, which needs the
        # host and API key that Bazarr has.
        mkCheckService =
          app: name:
          let
            # Waits for the library app, which has to be configured first
            arrTargets = optional config.nixflix.${app}.enable "${app}-ready.target";
          in
          ready.mkSettingsService {
            description = "Check that Bazarr reaches ${name}";
            after = arrTargets;
            requires = arrTargets;
            serviceConfig.TimeoutStartSec = 120;

            script = ''
              set -euo pipefail
              ${mkRetry
                {
                  what = "reach ${name} from Bazarr";
                  attempts = 3;
                  delaySec = 10;
                }
                ''
                  version=$(${
                    mkSecureCurl cfg.settings.auth.apikey {
                      url = "http://${cfg.connectionAddress}:${toString cfg.settings.general.port}${
                        removeSuffix "/" (cfg.settings.general.base_url or "")
                      }/api/system/status";
                      extraArgs = "-Sf --max-time 30";
                    }
                  } | ${getExe pkgs.jq} -r '.data.${app}_version')
                  if [ -z "$version" ] || [ "$version" = unknown ]; then
                    echo ${escapeShellArg "Bazarr cannot reach ${name} at ${cfg.settings.${app}.ip}:${toString cfg.settings.${app}.port}, check nixflix.bazarr.library.${app}.host"} >&2
                    exit 1
                  fi
                  echo "Bazarr reaches ${name} $version"
                ''
              }
            '';
          };
      in
      mkMerge [
        (mkIf sonarr.enable { bazarr-sonarr = mkCheckService "sonarr" "Sonarr"; })
        (mkIf radarr.enable { bazarr-radarr = mkCheckService "radarr" "Radarr"; })
      ];
  };
}
