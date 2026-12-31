{
  config,
  pkgs,
  lib,
  ...
}:

with lib;
let
  secrets = import ../../lib/secrets { inherit lib; };
  cfg = config.nixflix.bazarr;
  ready = import ../../lib/readyTargets.nix { app = "bazarr"; };
  languageMappings = import ./languageMappingType.nix { inherit lib; };
  isSecretRef = x: x != null && secrets.isSecretRef x;
  toEnvVarName = path: "DYNACONF_${toCredName path}";
  toCredName = path: concatMapStringsSep "__" toString path;
  mkBazarrSettingsEnvVars =
    settings:
    pipe settings [
      (mapAttrsRecursiveCond (value: !(isSecretRef value)) (
        path: value:
        # skips secrets or list containing secrets
        optionalAttrs (secrets.collectSecretRefsRec [ ] value == [ ]) {
          name = toEnvVarName path;
          value = "@json ${toJSON value}";
        }
      ))
      (collect (x: isString x.name or false && isString x.value or false))
      listToAttrs
    ];
  secretRefs = secrets.collectSecretRefsRec [ ] cfg.settings;

  # The name and the fields of the option chosen in a union (types.attrTag),
  # or null and {} when it is null
  choiceOf = union: if union == null then null else head (attrNames union);
  fieldsOf = union: if union == null then { } else union.${choiceOf union};

  inherit (cfg.application.general.security) authentication;
  login = fieldsOf authentication;

  # oidc client secret is a file path
  oidcClientSecret = if authentication ? oidc then authentication.oidc.clientSecret else "";
  oidcClientCredential = "oidc_client_secret_file";
  oidcClientSecretSource =
    if secrets.isSecretRef oidcClientSecret then
      toString oidcClientSecret._secret
    else
      pkgs.writeText "bazarr-oidc-client-secret" oidcClientSecret;

  credentials =
    map (ref: "${toCredName ref.path}:${ref.file}") secretRefs
    ++ optional (oidcClientSecret != "") "${oidcClientCredential}:${oidcClientSecretSource}";

  # Bazarr resets settings that fail validation to their defaults and only
  # logs it, so the start script runs this first to fail on a bad Nix value.
  # It is Bazarr's own wrapper running check-settings.py instead of bazarr.py,
  # so it gets the same Python, PYTHONPATH and PATH (ffmpeg, unrar).
  checkSettings = pkgs.runCommand "bazarr-check-settings" { } ''
    install -Dm755 ${getExe cfg.package} $out/bin/bazarr-check-settings
    substituteInPlace $out/bin/bazarr-check-settings \
      --replace-fail ${cfg.package}/lib/bazarr/bazarr.py \
        "${./check-settings.py} ${cfg.package}/lib/bazarr"
  '';

  # path of setting up to its first index
  envPathOf = path: take (lists.findFirstIndex isInt (length path) path) path;

  mkSecretEnvVar =
    refs:
    let
      envPath = envPathOf (head refs).path;
      template = secrets.stripSecretRefs (getAttrFromPath envPath cfg.settings);
      rawfile = ref: ''--rawfile ${toCredName ref.path} "$CREDENTIALS_DIRECTORY/${toCredName ref.path}"'';
      fill =
        ref:
        ''setpath(${toJSON (drop (length envPath) ref.path)}; $ARGS.named[${toJSON (toCredName ref.path)}] | sub("\n+$"; ""))'';
    in
    ''
      ${toEnvVarName envPath}="@json $(${getExe pkgs.jq} --compact-output \
        ${concatMapStringsSep " " rawfile refs} \
        ${escapeShellArg (concatMapStringsSep " | " fill refs)} \
        <<<${escapeShellArg (toJSON template)})"
      export ${toEnvVarName envPath}
    '';

  secretEnvVars = map mkSecretEnvVar (
    attrValues (groupBy (ref: toCredName (envPathOf ref.path)) secretRefs)
  );

in
{
  imports = [
    ./options.nix
    ./languages
    ./library.nix
    ./notificationProviders
    ./subtitleProviders
  ];

  config = mkIf (config.nixflix.enable && cfg.enable) {
    nixflix.bazarr.settings =
      let
        general = cfg.application.general;
        inherit (cfg.languages) selection;
        inherit (cfg.languages.profiles) defaultProfiles tagBasedSelection;
        inherit (cfg.application) scheduler;
        inherit (cfg.application.maintenance) logging;
        inherit (cfg.subtitles) files search processing;
        inherit (cfg.providers) translation protection;
        inherit (translation) translator;
        captcha = protection.antiCaptchaProvider;
        inherit (cfg.providers.metadata) anidb;
        inherit (processing) subZero audioSync postProcessing;
        inherit (general) proxy webhooks;
        # Bazarr stores the Sub-Zero mods it applies as one comma-separated string
        subzeroMods = attrValues (
          filterAttrs (option: _: subZero.${option}) {
            hearingImpaired = "remove_HI";
            removeTags = "remove_tags";
            removeEmoji = "emoji";
            ocrFixes = "OCR_fixes";
            commonFixes = "common";
            fixUppercase = "fix_uppercase";
            reverseRtl = "reverse_rtl";
          }
        );
        # Disk indexing of episodes or movies, in the sonarr or radarr section
        diskIndexing = indexing: {
          full_update = mkDefault indexing.frequency;
          full_update_day = mkDefault indexing.dayOfWeek;
          full_update_hour = mkDefault indexing.timeOfDay;
          use_ffprobe_cache = mkDefault indexing.useCachedParserResults;
        };
      in
      {
        # Two types of values
        # mkDefault config - most values
        # mkif guard (mkDefault config) - values under an attrTag submodule;
        # guard checks if the relevant submodule exists, so the option is in use
        general = {
          ip = mkDefault general.host.bindAddress;
          port = mkDefault general.host.port;
          allowed_hosts = mkDefault general.host.allowedHosts;
          base_url = mkDefault general.host.baseUrl;
          instance_name = mkDefault general.host.instanceName;
          hostname = mkDefault general.host.hostname;
          trusted_proxy = mkDefault general.security.trustedNetworks;
          concurrent_jobs = mkDefault general.jobsManager.jobs;
          use_external_webhook = mkDefault (webhooks != null);
          external_webhook_url = mkIf (webhooks != null) (mkDefault webhooks.url);
          external_webhook_username = mkIf (webhooks != null) (mkDefault webhooks.username);
          external_webhook_password = mkIf (webhooks != null) (mkDefault webhooks.password);
          single_language = mkDefault selection.singleLanguage;
          parse_embedded_audio_track = mkDefault selection.deepAnalyzeMedia;
          default_und_audio_lang = mkDefault selection.unknownAudioLanguage;
          default_und_embedded_subtitles_lang = mkDefault selection.unknownEmbeddedSubtitlesLanguage;
          language_equals = mkDefault (languageMappings.toSetting cfg.languages.mappings);
          # Whether series and movies that Bazarr adds get a default profile.
          # The profile itself is set through the API in languages/profiles.
          serie_default_enabled = mkDefault (defaultProfiles.series != null);
          movie_default_enabled = mkDefault (defaultProfiles.movies != null);
          serie_tag_enabled = mkDefault tagBasedSelection.series;
          movie_tag_enabled = mkDefault tagBasedSelection.movies;
          remove_profile_tags = mkDefault tagBasedSelection.removeProfileTags;
          subfolder = mkDefault (choiceOf files.folder);
          subfolder_custom = mkIf (files.folder ? relative || files.folder ? absolute) (
            mkDefault (fieldsOf files.folder).path
          );
          hi_extension = mkDefault files.hiExtension;
          use_m49_language_tag = mkDefault files.m49RegionTags;
          utf8_encode = mkDefault files.utf8Encode;
          chmod_enabled = mkDefault (files.permissions != null);
          chmod = mkIf (files.permissions != null) (mkDefault files.permissions);
          enable_strm_support = mkDefault files.embedded.strmSupport;
          use_embedded_subs = mkDefault files.embedded.treatAsDownloaded;
          embedded_subtitles_parser = mkDefault files.embedded.parser;
          ignore_pgs_subs = mkDefault files.embedded.ignorePgs;
          ignore_vobsub_subs = mkDefault files.embedded.ignoreVobSub;
          ignore_ass_subs = mkDefault files.embedded.ignoreAss;
          embedded_subs_show_desired = mkDefault files.embedded.showOnlyDesiredLanguages;
          upgrade_subs = mkDefault search.upgrading.enable;
          days_to_upgrade_subs = mkDefault search.upgrading.days;
          upgrade_manual = mkDefault search.upgrading.manual;
          minimum_score = mkDefault search.minimumScore.episodes;
          minimum_score_movie = mkDefault search.minimumScore.movies;
          adaptive_searching = mkDefault search.performance.adaptiveSearching.enable;
          adaptive_searching_delay = mkDefault search.performance.adaptiveSearching.delay;
          adaptive_searching_delta = mkDefault search.performance.adaptiveSearching.delta;
          multithreading = mkDefault search.performance.searchProvidersSimultaneously;
          skip_hashing = mkDefault search.performance.skipHashing;
          # Bazarr stores no captcha service as null
          anti_captcha_provider = mkDefault (
            if captcha == null then
              null
            else
              {
                antiCaptcha = "anti-captcha";
                deathByCaptcha = "death-by-captcha";
                captchaAi = "captchaai";
              }
              .${choiceOf captcha}
          );
          disable_all_providers_ssl_verify = mkDefault cfg.providers.advanced.disableHttpsValidation;
          enabled_integrations = mkDefault (optional anidb.enable "anidb");
          use_whisper_fallback = mkDefault processing.whisperFallback.automated;
          use_whisper_fallback_series = mkDefault processing.whisperFallback.singleSeries;
          use_whisper_fallback_on_import = mkDefault processing.whisperFallback.imports;
          subzero_mods = mkDefault (
            concatStringsSep "," (
              subzeroMods ++ optional (subZero.color != null) "color(name=${subZero.color})"
            )
          );
          use_postprocessing = mkDefault (postProcessing != null);
          postprocessing_cmd = mkIf (postProcessing != null) (mkDefault postProcessing.command);
          use_postprocessing_threshold = mkDefault (
            postProcessing != null && postProcessing.seriesThreshold != null
          );
          postprocessing_threshold = mkIf (postProcessing != null && postProcessing.seriesThreshold != null) (
            mkDefault postProcessing.seriesThreshold
          );
          use_postprocessing_threshold_movie = mkDefault (
            postProcessing != null && postProcessing.moviesThreshold != null
          );
          postprocessing_threshold_movie = mkIf (
            postProcessing != null && postProcessing.moviesThreshold != null
          ) (mkDefault postProcessing.moviesThreshold);
          page_size = mkDefault cfg.application.ui.listView.pageSize;
          theme = mkDefault cfg.application.ui.style.theme;
          show_live_badge = mkDefault cfg.application.ui.badgeDisplay.showLiveBadge;
          wanted_search_frequency = mkDefault scheduler.searchAndUpgrade.missingSeries;
          wanted_search_frequency_movie = mkDefault scheduler.searchAndUpgrade.missingMovies;
          upgrade_frequency = mkDefault scheduler.searchAndUpgrade.upgradePrevious;
          debug = mkDefault logging.debug;
          dont_notify_manual_actions = mkDefault cfg.notifications.silentForManualActions;
          notify_if_nothing_is_missing_for_signalr_event = mkDefault cfg.notifications.notifyWhenNoMissingSubtitles;
        };
        auth = {
          type = mkDefault (choiceOf authentication);
          apikey = mkDefault general.security.apiKey;
          username = mkIf (authentication ? basic || authentication ? form) (mkDefault login.username);
          password = mkIf (authentication ? basic || authentication ? form) (mkDefault login.password);
          allow_iframe_embedding = mkDefault general.security.allowIframeEmbedding;
          oidc_issuer = mkIf (authentication ? oidc) (mkDefault authentication.oidc.issuer);
          oidc_client_id = mkIf (authentication ? oidc) (mkDefault authentication.oidc.clientId);
          # "" for a public client, which has no secret
          oidc_client_secret_file = mkIf (authentication ? oidc) (
            mkDefault (
              optionalString (oidcClientSecret != "") "/run/credentials/bazarr.service/${oidcClientCredential}"
            )
          );
          oidc_redirect_uri = mkIf (authentication ? oidc) (mkDefault authentication.oidc.redirectUri);
          oidc_allowed_subjects = mkIf (authentication ? oidc) (
            mkDefault authentication.oidc.allowedSubjects
          );
        };
        proxy = {
          # Bazarr stores no proxy as a null type
          type = mkDefault (if proxy == null then null else proxy.type);
          url = mkIf (proxy != null) (mkDefault proxy.host);
          port = mkIf (proxy != null) (mkDefault proxy.port);
          username = mkIf (proxy != null) (mkDefault proxy.username);
          password = mkIf (proxy != null) (mkDefault proxy.password);
          exclude = mkIf (proxy != null) (mkDefault proxy.ignoredAddresses);
        };
        cors.enabled = mkDefault general.security.corsHeader;
        analytics.enabled = mkDefault general.analytics.enable;
        sonarr = diskIndexing scheduler.diskIndexing.episodes // {
          series_sync = mkDefault scheduler.sync.sonarr;
        };
        radarr = diskIndexing scheduler.diskIndexing.movies // {
          movies_sync = mkDefault scheduler.sync.radarr;
        };
        backup = {
          folder = mkDefault scheduler.backups.folder;
          retention = mkDefault scheduler.backups.retention;
          frequency = mkDefault scheduler.backups.frequency;
          day = mkDefault scheduler.backups.dayOfWeek;
          hour = mkDefault scheduler.backups.timeOfDay;
        };
        translator = {
          default_score = mkDefault translation.defaultScore;
          translator_type =
            mkDefault
              {
                googleTranslate = "google_translate";
                gemini = "gemini";
                lingarr = "lingarr";
                openaiCompatible = "openai_compatible";
              }
              .${choiceOf translator};
          gemini_model = mkIf (translator ? gemini) (mkDefault translator.gemini.model);
          gemini_batch_size = mkIf (translator ? gemini) (mkDefault translator.gemini.batchSize);
          gemini_keys = mkIf (translator ? gemini) (mkDefault translator.gemini.keys);
          lingarr_url = mkIf (translator ? lingarr) (mkDefault translator.lingarr.url);
          lingarr_token = mkIf (translator ? lingarr) (mkDefault translator.lingarr.token);
          lingarr_timeout = mkIf (translator ? lingarr) (mkDefault translator.lingarr.timeout);
          openai_base_url = mkIf (translator ? openaiCompatible) (
            mkDefault translator.openaiCompatible.baseUrl
          );
          openai_model = mkIf (translator ? openaiCompatible) (mkDefault translator.openaiCompatible.model);
          openai_api_key = mkIf (translator ? openaiCompatible) (
            mkDefault translator.openaiCompatible.apiKey
          );
          openai_batch_size = mkIf (translator ? openaiCompatible) (
            mkDefault translator.openaiCompatible.batchSize
          );
          openai_timeout = mkIf (translator ? openaiCompatible) (
            mkDefault translator.openaiCompatible.timeout
          );
          translate_fallback_enabled = mkDefault translation.fallback.enable;
          translate_fallback_source_language = mkDefault translation.fallback.sourceLanguage;
          translator_info = mkDefault translation.addTranslationInfo;
        };
        anticaptcha.anti_captcha_key = mkIf (captcha ? antiCaptcha) (
          mkDefault captcha.antiCaptcha.accountKey
        );
        deathbycaptcha = {
          username = mkIf (captcha ? deathByCaptcha) (mkDefault captcha.deathByCaptcha.username);
          password = mkIf (captcha ? deathByCaptcha) (mkDefault captcha.deathByCaptcha.password);
        };
        captchaai.captchaai_key = mkIf (captcha ? captchaAi) (mkDefault captcha.captchaAi.accountKey);
        anidb = {
          api_client = mkIf anidb.enable (mkDefault anidb.apiClient);
          api_client_ver = mkIf anidb.enable (mkDefault anidb.apiClientVersion);
        };
        subsync = {
          use_subsync = mkDefault audioSync.enable;
          concurrent_syncs = mkDefault audioSync.concurrentSyncs;
          engine = mkDefault (choiceOf audioSync.engine);
          lapse_url = mkIf (audioSync.engine ? lapse) (mkDefault audioSync.engine.lapse.url);
          lapse_path = mkIf (audioSync.engine ? lapse) (mkDefault audioSync.engine.lapse.path);
          use_subsync_threshold = mkDefault (audioSync.seriesThreshold != null);
          subsync_threshold = mkIf (audioSync.seriesThreshold != null) (mkDefault audioSync.seriesThreshold);
          use_subsync_movie_threshold = mkDefault (audioSync.moviesThreshold != null);
          subsync_movie_threshold = mkIf (audioSync.moviesThreshold != null) (
            mkDefault audioSync.moviesThreshold
          );
          checker.blacklisted_providers = mkDefault audioSync.excludedProviders;
          force_audio = mkDefault (audioSync.reference == "audio");
          use_original_language = mkDefault audioSync.useOriginalLanguage;
          auto_use_original_language = mkDefault audioSync.autoUseOriginalLanguage;
          no_fix_framerate = mkDefault audioSync.doNotFixFramerate;
          gss = mkDefault audioSync.goldenSectionSearch;
          quality_max_framerate_deviation = mkDefault audioSync.maxFramerateDeviation;
          quality_min_score = mkDefault audioSync.qualityChecks.minScore;
          quality_max_offset_seconds = mkDefault audioSync.qualityChecks.maxOffsetSeconds;
          max_offset_seconds = mkDefault audioSync.qualityChecks.maxSegmentOffsetSeconds;
          debug = mkDefault audioSync.qualityChecks.debug;
        };
        log = {
          include_filter = mkDefault logging.includeFilter;
          exclude_filter = mkDefault logging.excludeFilter;
          use_regex = mkDefault logging.useRegex;
          ignore_case = mkDefault logging.ignoreCase;
        };
      };

    assertions = languageMappings.assertions "nixflix.bazarr.languages.mappings" cfg.languages.mappings;

    users.users.${cfg.user} = {
      inherit (cfg) group;
      isSystemUser = true;
      home = cfg.dataDir;
    }
    // optionalAttrs (config.nixflix.globals.uids ? ${cfg.user}) {
      uid = mkForce config.nixflix.globals.uids.${cfg.user};
    };
    users.groups.${cfg.group} = optionalAttrs (config.nixflix.globals.gids ? ${cfg.group}) {
      gid = mkForce config.nixflix.globals.gids.${cfg.group};
    };

    systemd.tmpfiles.settings."10-bazarr" = {
      "${cfg.dataDir}".d = {
        inherit (cfg) user group;
        mode = "0700";
      };
    };

    systemd.targets = ready.mkTargets "Bazarr";

    systemd.services.bazarr = {
      enable = true;
      after = [
        "network.target"
        "nixflix-setup-dirs.service"
      ]
      ++ config.nixflix.serviceDependencies;
      requires = [ "nixflix-setup-dirs.service" ] ++ config.nixflix.serviceDependencies;
      wantedBy = [ "multi-user.target" ];

      serviceConfig = {
        Type = "simple";
        User = cfg.user;
        Group = cfg.group;
        UMask = "0002";
        ExecStart = pkgs.writeShellScript "bazarr-start" ''
          set -euo pipefail
          ${concatStrings secretEnvVars}
          ${checkSettings}/bin/bazarr-check-settings
          exec ${getExe cfg.package} ${
            cli.toCommandLineShellGNU { } {
              config = cfg.dataDir;
              no-update = true;
            }
          }
        '';
        ExecStartPost = import ../../lib/mkWaitForApi.nix { inherit pkgs; } {
          app = "bazarr";
          name = "Bazarr";
          url = "http://${cfg.connectionAddress}:${toString cfg.settings.general.port}${
            removeSuffix "/" (cfg.settings.general.base_url or "")
          }/api/system/ping";
        };
        TimeoutStartSec = 180;
        Restart = "on-failure";
        KillSignal = "SIGINT";
        SuccessExitStatus = "0 156";

        # Hardening
        CapabilityBoundingSet = "";
        LockPersonality = true;
        NoNewPrivileges = true;
        PrivateDevices = true;
        PrivateIPC = true;
        PrivateTmp = "disconnected";
        PrivateUsers = true;
        ProcSubset = "pid";
        ProtectClock = true;
        ProtectControlGroups = "strict";
        ProtectHome = true;
        ProtectHostname = true;
        ProtectKernelLogs = true;
        ProtectKernelModules = true;
        ProtectKernelTunables = true;
        ProtectProc = "invisible";
        ProtectSystem = "full";
        RemoveIPC = true;
        RestrictAddressFamilies = [
          "AF_INET"
          "AF_INET6"
          "AF_UNIX"
        ];
        RestrictNamespaces = true;
        RestrictRealtime = true;
        RestrictSUIDSGID = true;
        SystemCallArchitectures = "native";
        SystemCallErrorNumber = "EPERM";
        SystemCallFilter = [
          "@system-service"
          "~@privileged"
          "~@resources"
        ];
      }
      // optionalAttrs (credentials != [ ]) { LoadCredential = credentials; };

      environment = mkBazarrSettingsEnvVars cfg.settings;
      unitConfig.RequiresMountsFor = [ cfg.dataDir ];
    };
  };
}
