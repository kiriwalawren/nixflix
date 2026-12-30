{
  config,
  pkgs,
  lib,
  ...
}:

with lib;
let
  secrets = import ../../lib/secrets { inherit lib; };
  network = import ../../lib/network.nix {
    inherit lib config;
    app = "bazarr";
    name = "Bazarr";
  };
  cfg = config.nixflix.bazarr;
in
{
  options.nixflix.bazarr = {
    enable = mkEnableOption "Bazarr";
    package = mkPackageOption pkgs "bazarr" { };

    user = mkOption {
      type = types.str;
      default = "bazarr";
      description = "User under which Bazarr runs.";
    };

    group = mkOption {
      type = types.str;
      default = "media";
      description = "Group under which Bazarr runs.";
    };

    dataDir = mkOption {
      type = types.path;
      default = "${config.nixflix.stateDir}/bazarr";
      defaultText = literalExpression ''"''${nixflix.stateDir}/bazarr"'';
      description = "Directory containing Bazarr state.";
    };

    connectionAddress = network.mkConnectionAddressOption (
      cfg.settings.general.ip or cfg.application.general.host.bindAddress
    );

    application = {
      general = {
        host = {
          bindAddress = network.mkBindAddressOption ''
            Bind address for Bazarr Web UI.
          '';
          port = mkOption {
            type = types.port;
            default = 6767;
            description = ''
              Port Number
            '';
          };
          allowedHosts = mkOption {
            type = types.listOf types.str;
            default = [ ];
            example = [
              "bazarr.lan"
              ".example.com"
            ];
            description = ''
              Host names Bazarr answers to. `[ ]` accepts any, which leaves it
              open to DNS rebinding.
            '';
          };
          baseUrl = mkOption {
            type = types.str;
            default = "";
            example = "/bazarr";
            description = ''
              Base URL, for a reverse proxy that serves Bazarr under a path.
            '';
          };
          instanceName = mkOption {
            type = types.str;
            default = "Bazarr";
            description = ''
              Instance name, shown in the browser tab.
            '';
          };
          hostname = mkOption {
            type = types.nullOr types.str;
            default = null;
            example = "bazarr.example.com";
            description = ''
              Host name or IP address Bazarr is reached at, used for webhook
              security. `null` leaves it to Bazarr and the web UI.
            '';
          };
        };

        security = {
          authentication = mkOption {
            type = types.nullOr (
              types.enum [
                "basic"
                "form"
                "oidc"
              ]
            );
            default = null;
            description = ''
              How Bazarr's web UI asks users to log in:

              - `null`: no login. Anyone who can reach the web UI can use it, and
                the page also gives them the API key.
              - `"basic"`: HTTP basic authentication (the browser's login prompt).
              - `"form"`: Bazarr's own login page.
              - `"oidc"`: single sign-on through an OpenID Connect provider,
                configured with `security.oidc`. It turns off password login,
                but the API key still works.

              `"basic"` and `"form"` need `security.username` and
              `security.password`. Bazarr only enforces this when settings are
              saved in its web UI, not at startup, so without them nobody can log
              in.

              The API always requires `security.apiKey`, whatever this is set to.
            '';
          };
          apiKey = secrets.mkSecretOption {
            default = null;
            description = ''
              API key for Bazarr. Can be created by running:

              ```bash
              openssl rand -hex 16
              ```
            '';
          };
          username = secrets.mkSecretOption {
            default = null;
            nullable = true;
            description = ''
              Username for Bazarr
            '';
          };
          password = secrets.mkSecretOption {
            default = null;
            nullable = true;
            description = ''
              Password hash for Bazarr web UI login.
              Nixflix does not hash this value; supply a salted PBKDF2 hash in the
              format Bazarr stores (`pbkdf2:sha256:600000$<salt>$<hash>`).

              You can generate a hash with:
              ```bash
              nix run nixpkgs#python3 -- -c 'import getpass, hashlib, secrets; pw = getpass.getpass().encode(); salt = secrets.token_hex(8); print("pbkdf2:sha256:600000$" + salt + "$" + hashlib.pbkdf2_hmac("sha256", pw, salt.encode(), 600000).hex())'
              ```

              Or set the password once in Bazarr's web UI and copy `auth.password`
              from `config.yaml`.
            '';
          };
          corsHeader = mkOption {
            type = types.bool;
            default = false;
            description = ''
              Whether to send CORS headers, so other sites can use the API.
            '';
          };
          allowIframeEmbedding = mkOption {
            type = types.bool;
            default = false;
            description = ''
              Whether login keeps working when Bazarr is embedded in another
              site. Weakens protection against cross-site request forgery.
            '';
          };
          oidc = {
            issuer = mkOption {
              type = types.str;
              default = "";
              example = "https://auth.example.com";
              description = ''
                Issuer URL.
              '';
            };
            clientId = secrets.mkSecretOption {
              default = "";
              description = ''
                Client ID.
              '';
            };
            clientSecret = secrets.mkSecretOption {
              default = null;
              nullable = true;
              description = ''
                Client secret. `null` for a public client.
              '';
            };
            redirectUri = mkOption {
              type = types.str;
              default = "";
              example = "https://bazarr.example.com/auth/oidc/callback";
              description = ''
                Redirect URI: Bazarr's public HTTPS URL, including `host.baseUrl`,
                followed by `/auth/oidc/callback`.
              '';
            };
            allowedSubjects = mkOption {
              type = types.listOf types.str;
              default = [ ];
              example = [ "248289761001" ];
              description = ''
                Subject (`sub`) values of the accounts that may log in, each with
                full administrator access. Required for `"oidc"`.
              '';
            };
          };
          trustedNetworks = mkOption {
            type = types.listOf types.str;
            default = [ ];
            example = [
              "127.0.0.1"
              "172.17.0.0/16"
            ];
            description = ''
              Addresses or CIDR networks of reverse proxies whose forwarded
              headers Bazarr trusts.
            '';
          };
        };

        jobsManager = {
          jobs = mkOption {
            type = types.nullOr (types.ints.between 1 12);
            default = null;
            example = 4;
            description = ''
              Number of concurrent jobs. `null` leaves it to Bazarr and the web UI.
            '';
          };
        };

        webhooks = {
          enableExternalWebhook = mkOption {
            type = types.bool;
            default = false;
            description = ''
              Whether to call `webhooks.webhookUrl` after subtitles are added or
              deleted.
            '';
          };
          webhookUrl = secrets.mkSecretOption {
            default = "";
            example = "http://localhost:2875/triggers/bazarr";
            description = ''
              Webhook URL.
            '';
          };
          username = secrets.mkSecretOption {
            default = null;
            nullable = true;
            description = ''
              Webhook username. `null` leaves it to Bazarr and the web UI.
            '';
          };
          password = secrets.mkSecretOption {
            default = null;
            nullable = true;
            description = ''
              Webhook password. `null` leaves it to Bazarr and the web UI.
            '';
          };
        };

        proxy = {
          type = mkOption {
            type = types.nullOr (
              types.enum [
                "http"
                "socks5"
                "socks5h"
              ]
            );
            default = null;
            description = ''
              Proxy for Bazarr's outgoing requests.
            '';
          };
          host = mkOption {
            type = types.str;
            default = "";
            example = "proxy.example.com";
            description = ''
              Proxy host.
            '';
          };
          port = mkOption {
            type = types.nullOr types.port;
            default = null;
            example = 8080;
            description = ''
              Proxy port.
            '';
          };
          username = secrets.mkSecretOption {
            default = "";
            description = ''
              Proxy username. Only used together with `proxy.password`.
            '';
          };
          password = secrets.mkSecretOption {
            default = "";
            description = ''
              Proxy password. Only used together with `proxy.username`.
            '';
          };
          ignoredAddresses = mkOption {
            type = types.listOf types.str;
            default = [
              "localhost"
              "127.0.0.1"
            ];
            description = ''
              Domains or IP addresses that bypass the proxy. `".example.com"`
              includes its subdomains. Wildcards, regular expressions and CIDR
              are not supported.
            '';
          };
        };

        analytics = {
          enable = mkOption {
            type = types.bool;
            default = false;
            description = ''
              Whether to send anonymous usage data. Off by default, unlike in
              Bazarr.
            '';
          };
        };
      };

      ui = {
        listView.pageSize = mkOption {
          type = types.enum [
            25
            50
            100
            250
            500
            1000
          ];
          default = 25;
          description = ''
            Number of items per page.
          '';
        };
        style.theme = mkOption {
          type = types.enum [
            "auto"
            "light"
            "dark"
          ];
          default = "auto";
          description = ''
            Web UI theme. `"auto"` follows the browser.
          '';
        };
        badgeDisplay.showLiveBadge = mkOption {
          type = types.bool;
          default = true;
          description = ''
            Whether to show the "LIVE" badge while Bazarr is connected to Sonarr
            or Radarr.
          '';
        };
      };

      scheduler =
        let
          # A dropdown choice, set by name and passed to Bazarr as the value it stores
          enumFromAttrs =
            choices:
            types.coercedTo (types.enum (attrNames choices)) (name: choices.${name}) (
              types.enum (attrValues choices)
            );

          # Bazarr stores "Manually" as 100 years, in minutes or hours
          syncInterval = enumFromAttrs {
            manually = 52560000;
            "15m" = 15;
            "1h" = 60;
            "3h" = 180;
            "6h" = 360;
            "12h" = 720;
            "24h" = 1440;
            weekly = 10080;
          };
          searchInterval = enumFromAttrs {
            manually = 876000;
            "6h" = 6;
            "12h" = 12;
            "24h" = 24;
            weekly = 168;
          };

          mkScheduleOptions =
            {
              what,
              frequency,
              hour,
            }:
            {
              frequency = mkOption {
                type = enumFromAttrs {
                  manually = "Manually";
                  daily = "Daily";
                  weekly = "Weekly";
                };
                default = frequency;
                description = "How often to ${what}.";
              };
              dayOfWeek = mkOption {
                type = enumFromAttrs {
                  monday = 0;
                  tuesday = 1;
                  wednesday = 2;
                  thursday = 3;
                  friday = 4;
                  saturday = 5;
                  sunday = 6;
                };
                default = "sunday";
                description = "Day to ${what}, when `frequency` is `\"weekly\"`.";
              };
              timeOfDay = mkOption {
                type = types.ints.between 0 23;
                default = hour;
                description = "Hour to ${what}.";
              };
            };
        in
        {
          sync = {
            sonarr = mkOption {
              type = syncInterval;
              default = "1h";
              description = "How often to sync with Sonarr.";
            };
            radarr = mkOption {
              type = syncInterval;
              default = "1h";
              description = "How often to sync with Radarr.";
            };
          };

          diskIndexing = {
            episodes =
              mkScheduleOptions {
                what = "update all episode subtitles from disk";
                frequency = "daily";
                hour = 4;
              }
              // {
                useCachedParserResults = mkOption {
                  type = types.bool;
                  default = true;
                  description = "Whether to reuse the embedded subtitles parser's results.";
                };
              };
            movies =
              mkScheduleOptions {
                what = "update all movie subtitles from disk";
                frequency = "daily";
                hour = 4;
              }
              // {
                useCachedParserResults = mkOption {
                  type = types.bool;
                  default = true;
                  description = "Whether to reuse the embedded subtitles parser's results.";
                };
              };
          };

          searchAndUpgrade = {
            missingSeries = mkOption {
              type = searchInterval;
              default = "6h";
              description = "How often to search for missing series subtitles.";
            };
            missingMovies = mkOption {
              type = searchInterval;
              default = "6h";
              description = "How often to search for missing movie subtitles.";
            };
            upgradePrevious = mkOption {
              type = searchInterval;
              default = "12h";
              description = "How often to upgrade previously downloaded subtitles.";
            };
          };

          backups =
            mkScheduleOptions {
              what = "back up the database and configuration file";
              frequency = "weekly";
              hour = 3;
            }
            // {
              folder = mkOption {
                type = types.str;
                default = "${cfg.dataDir}/backup";
                defaultText = literalExpression ''"''${config.nixflix.bazarr.dataDir}/backup"'';
                description = "Absolute path of the backup folder.";
              };
              retention = mkOption {
                type = types.ints.unsigned;
                default = 31;
                description = "Days to keep backups.";
              };
            };
        };

      maintenance.logging = {
        debug = mkOption {
          type = types.bool;
          default = false;
          description = "Whether to log debug messages. Only enable temporarily.";
        };
        includeFilter = mkOption {
          type = types.str;
          default = "";
          description = "Only show log entries that contain this in the web UI.";
        };
        excludeFilter = mkOption {
          type = types.str;
          default = "";
          description = "Hide log entries that contain this in the web UI.";
        };
        useRegex = mkOption {
          type = types.bool;
          default = false;
          description = "Whether the filters are regular expressions.";
        };
        ignoreCase = mkOption {
          type = types.bool;
          default = false;
          description = "Whether the filters ignore case.";
        };
      };
    };

    languages =
      let
        langCode2Type = import ./languageType.nix { inherit lib; } "code2";
        languageMappings = import ./languageMappingType.nix { inherit lib; };

        mkUnknownLanguageOption =
          { description, job }:
          mkOption {
            type = types.nullOr langCode2Type;
            default = null;
            example = "en";
            description = ''
              ${description}

              A language code or name mentioned in `languages.selection.filter`. `null`
              leaves the language unknown.

              Changing it in the web UI makes Bazarr ${job} right away. Changing it
              here does not, so existing items only change when Bazarr next does
              that on its own schedule.
            '';
          };
      in
      {
        selection = {
          singleLanguage = mkOption {
            type = types.bool;
            default = false;
            description = ''
              Whether to download a single subtitle file, without the language
              code in its file name. Only for media players that need it.
            '';
          };
          deepAnalyzeMedia = mkOption {
            type = types.bool;
            default = false;
            description = ''
              Whether to deeply analyze media file to get audio tracks language.
              When turned on, enables `languages.selection.unknownAudioLanguage` to
              be used by Bazarr.
            '';
          };
          unknownAudioLanguage = mkUnknownLanguageOption {
            description = ''
              The language to treat unknown language auto track as. shown when
              `languages.selection.deepAnalyzeMedia` is on.
            '';
            job = "recalculate missing subtitles";
          };
          unknownEmbeddedSubtitlesLanguage = mkUnknownLanguageOption {
            description = ''
              The language to treat unknown language embedded subtitles track as.
            '';
            job = "index all existing subtitles again";
          };
        };

        profiles.tagBasedSelection = {
          series = mkOption {
            type = types.bool;
            default = false;
            description = "Whether series get the profile whose `tag` they have on every sync.";
          };
          movies = mkOption {
            type = types.bool;
            default = false;
            description = "Whether movies get the profile whose `tag` they have on every sync.";
          };
          removeProfileTags = mkOption {
            type = types.listOf types.str;
            default = [ ];
            example = [ "no-subtitles" ];
            description = "Sonarr or Radarr tags that remove an item's language profile.";
          };
        };

        mappings = mkOption {
          inherit (languageMappings) type;
          default = [ ];
          example = literalExpression ''
            [
              # Language alias: Spanish (Latino) subtitles count as Spanish
              { source = "Spanish (Latino)"; target = "Spanish"; }
              # Subtitle-type fallback: English HI subtitles count as English
              { source = "English"; sourceType = "hi"; target = "English"; }
            ]
          '';
          description = ''
            The language mappings in Bazarr's Settings → Languages → Mappings.

            The web UI's three kinds of mapping are:
            - Language alias: set neither `sourceType` nor `targetType`, and the
              mapping applies to Standard, HI and Forced subtitles alike.
            - Subtitle-type fallback: the same language as `source` and
              `target`, with `sourceType = "hi"` or `"forced"`.
            - Advanced exact mapping: set both types.

            Changing them in the web UI makes Bazarr recalculate missing
            subtitles right away. Changing them here does not, so existing items
            only change when Bazarr does that on its own schedule.
          '';
        };
      };

    subtitles =
      let
        bool =
          default: description:
          mkOption {
            type = types.bool;
            inherit default description;
          };
        oneOf =
          choices: default: description:
          mkOption {
            type = types.enum choices;
            inherit default description;
          };
        # A score threshold that turns its feature off when null
        threshold =
          description:
          mkOption {
            type = types.nullOr (types.ints.between 0 100);
            default = null;
            example = 90;
            description = "${description} `null` turns the threshold off.";
          };
      in
      {
        files = {
          folder =
            oneOf [ "current" "relative" "absolute" ] "current"
              "Where subtitles are saved: next to the media file, or in `customFolder`, relative to it or absolute.";
          customFolder = mkOption {
            type = types.str;
            default = "";
            description = "Subtitle folder when `folder` is `\"relative\"` or `\"absolute\"`.";
          };
          hiExtension = oneOf [ "hi" "sdh" "cc" ] "hi" "File extension of hearing-impaired subtitles.";
          m49RegionTags = bool false "Whether to save subtitles with UN M.49 region tags, such as `es-419`.";
          utf8Encode = bool true "Whether to re-encode downloaded subtitles to UTF-8.";
          permissions = mkOption {
            type = types.nullOr (types.strMatching "[0-7]{4}");
            default = null;
            example = "0640";
            description = "File mode to set on downloaded subtitles. `null` leaves it unchanged.";
          };

          embedded = {
            strmSupport = bool false "Whether to read embedded tracks from the stream URLs in `.strm` files.";
            treatAsDownloaded = bool true "Whether embedded subtitles count as downloaded.";
            parser = oneOf [
              "ffprobe"
              "mediainfo"
            ] "ffprobe" "Parser for embedded subtitles. `\"mediainfo\"` needs mediainfo installed.";
            ignorePgs = bool false "Whether to ignore embedded PGS subtitles.";
            ignoreVobSub = bool false "Whether to ignore embedded VobSub subtitles.";
            ignoreAss = bool false "Whether to ignore embedded ASS subtitles.";
            showOnlyDesiredLanguages = bool true "Whether to hide embedded subtitles in languages that are not desired.";
          };
        };

        search = {
          upgrading = {
            enable = bool true "Whether to upgrade subtitles that Bazarr downloaded before.";
            days = mkOption {
              type = types.ints.between 0 30;
              default = 7;
              description = "Days to go back in history to upgrade subtitles.";
            };
            manual = bool true "Whether to also upgrade manually downloaded or translated subtitles.";
          };

          minimumScore = {
            episodes = mkOption {
              type = types.ints.between 0 100;
              default = 90;
              description = "Minimum score of episode subtitles that are downloaded automatically.";
            };
            movies = mkOption {
              type = types.ints.between 0 100;
              default = 70;
              description = "Minimum score of movie subtitles that are downloaded automatically.";
            };
          };

          performance = {
            adaptiveSearching = {
              enable = bool true "Whether to skip providers for subtitles that were searched recently.";
              delay = oneOf [
                "1w"
                "2w"
                "3w"
                "4w"
              ] "3w" "Time from the first search until adaptive searching starts.";
              delta = oneOf [ "3d" "1w" "2w" "3w" "4w" ] "1w" "Time between searches in adaptive searching.";
            };
            searchProvidersSimultaneously = bool true "Whether to search all enabled providers at once.";
            skipHashing = bool false "Whether to skip hashing video files, which keeps sleeping disks asleep but can lower scores.";
          };
        };

        processing = {
          whisperFallback = {
            automated = bool false "Whether to use Whisper as fallback for automated searches.";
            singleSeries = bool false "Whether to use Whisper as fallback for single series searches.";
            imports = bool false "Whether to use Whisper as fallback for searches triggered by imports.";
          };

          subZero = {
            hearingImpaired = bool false "Whether to remove text meant for hearing-impaired people.";
            removeTags = bool false "Whether to remove style tags, such as font, bold and color.";
            removeEmoji = bool false "Whether to remove emoji.";
            ocrFixes = bool false "Whether to fix issues from converting bitmap subtitles to text.";
            commonFixes = bool false "Whether to fix common, whitespace and punctuation issues.";
            fixUppercase = bool false "Whether to make all-uppercase subtitles readable.";
            reverseRtl = bool false "Whether to reverse punctuation in right-to-left subtitles.";
            color = mkOption {
              type = types.nullOr (
                types.enum [
                  "white"
                  "light-gray"
                  "red"
                  "green"
                  "yellow"
                  "blue"
                  "magenta"
                  "cyan"
                  "black"
                  "dark-red"
                  "dark-green"
                  "dark-yellow"
                  "dark-blue"
                  "dark-magenta"
                  "dark-cyan"
                  "dark-grey"
                ]
              );
              default = null;
              description = "Color to add to subtitles, for players that support color tags. `null` adds none.";
            };
          };

          audioSync = {
            enable = bool false "Whether to synchronize subtitles with the audio after downloading them.";
            concurrentSyncs = mkOption {
              type = types.ints.positive;
              default = 1;
              description = "Maximum number of synchronizations at the same time.";
            };
            engine = oneOf [ "ffsubsync" "lapse" ] "ffsubsync" "Synchronization engine.";
            lapseUrl = mkOption {
              type = types.str;
              default = "";
              description = "URL of a LAPSE container. When set, `lapsePath` is not used.";
            };
            lapsePath = mkOption {
              type = types.str;
              default = "";
              description = "Path of the LAPSE executable. `\"\"` looks for it in `PATH`.";
            };
            seriesThreshold = threshold "Only synchronize episode subtitles with a score at or below this.";
            moviesThreshold = threshold "Only synchronize movie subtitles with a score at or below this.";
            excludedProviders = mkOption {
              type = types.listOf types.str;
              default = [ ];
              example = [ "opensubtitlescom" ];
              description = "Providers whose subtitles are not synchronized automatically.";
            };
            # excludedLanguages: subsync.checker.blacklisted_languages not used yet by Bazarr

            reference = oneOf [
              "subtitles"
              "audio"
            ] "subtitles" "Whether to synchronize to the embedded subtitles or the audio track.";
            useOriginalLanguage = bool false "Whether manual synchronization uses the audio track in the original language.";
            autoUseOriginalLanguage = bool false "Whether automatic synchronization uses the audio track in the original language.";
            doNotFixFramerate = bool true "Whether to leave framerate mismatches unfixed.";
            goldenSectionSearch = bool true "Whether to search for the best framerate ratio with golden-section search.";
            maxFramerateDeviation = oneOf [
              0.05
              0.1
              0.15
              0.2
              0.3
            ] 0.1 "Maximum framerate deviation of a synchronization.";

            qualityChecks = {
              minScore = oneOf [
                0.0
                0.1
                0.2
                0.3
                0.4
                0.5
                0.6
                0.7
                0.8
                0.9
                1.0
              ] 0.0 "Minimum alignment score of a synchronization.";
              maxOffsetSeconds = oneOf [
                5
                10
                15
                20
                30
                45
                60
                120
                300
                600
              ] 30 "Maximum offset of a synchronization, in seconds.";
              maxSegmentOffsetSeconds = oneOf [
                60
                120
                300
                600
              ] 60 "Maximum offset of any subtitle segment, in seconds.";
              debug = bool false "Whether to create a debug file next to the media instead of synchronizing.";
            };
          };

          postProcessing = {
            enable = bool false "Whether to run `command` after downloading a subtitle.";
            command = mkOption {
              type = types.str;
              default = "";
              description = "Post-processing command.";
            };
            seriesThreshold = threshold "Only post-process episode subtitles with a score below this.";
            moviesThreshold = threshold "Only post-process movie subtitles with a score below this.";
          };
        };
      };

    notifications = {
      silentForManualActions = mkOption {
        type = types.bool;
        default = false;
        description = "Whether to skip notifications for manually downloaded or uploaded subtitles.";
      };
      notifyWhenNoMissingSubtitles = mkOption {
        type = types.bool;
        default = false;
        description = "Whether to notify when an episode or movie synced by a LIVE event has no missing subtitles.";
      };
    };

    settings = mkOption {
      type = types.submodule { freeformType = (pkgs.formats.yaml { }).type; };
      description = ''
        Bazarr's settings in `config.yaml`. See
        [config.py](https://github.com/morpheus65535/bazarr/blob/master/bazarr/app/config.py)
        for every setting.

        Each value is passed to Bazarr as a `DYNACONF_*` environment variable,
        such as `DYNACONF_general__port` for `general.port`. Bazarr reads these
        over `config.yaml` on every start, so a setting set here cannot be
        changed in the web UI. Secrets can be given as
        `{ _secret = /path/to/file; }` at any depth.

        Options such as `nixflix.bazarr.application.general.host.port` set the
        matching setting here with `mkDefault`. A value set directly here
        takes precedence over them. Nixflix's checks only look at those
        options, but Bazarr still validates every value here when it starts.
      '';
      default = { };
    };
  };
}
