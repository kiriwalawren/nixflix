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

  langCode2Type = import ./languageType.nix { inherit lib; } "code2";
  languageMappings = import ./languageMappingType.nix { inherit lib; };
  mkUndLanguageOption =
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

    connectionAddress = network.mkConnectionAddressOption cfg.settings.general.ip;

    application = {
      general = {
        host = {
          bindAddress = network.mkBindAddressOption ''
            Bind address for Bazarr Web UI.

            Sets `nixflix.bazarr.settings.general.ip`.
          '';
          port = mkOption {
            type = types.port;
            default = 6767;
            description = ''
              Port Number

              Sets `nixflix.bazarr.settings.general.port`.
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
                configured with the `nixflix.bazarr.settings.auth.oidc_*` settings.

              `"basic"` and `"form"` need `security.username` and
              `security.password`. Bazarr only enforces this when settings are
              saved in its web UI, not at startup, so without them nobody can log
              in.

              The API always requires `security.apiKey`, whatever this is set to.

              Sets `nixflix.bazarr.settings.auth.type`.
            '';
          };
          apiKey = secrets.mkSecretOption {
            default = null;
            description = ''
              API key for Bazarr. Can be created by running:

              ```bash
              openssl rand -hex 16
              ```

              Sets `nixflix.bazarr.settings.auth.apikey`.
            '';
          };
          username = secrets.mkSecretOption {
            default = null;
            nullable = true;
            description = ''
              Username for Bazarr

              Sets `nixflix.bazarr.settings.auth.username`.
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

              Sets `nixflix.bazarr.settings.auth.password`.
            '';
          };
        };
      };
    };

    languages = {
      selection = {
        deepAnalyzeMedia = mkOption {
          type = types.bool;
          default = false;
          description = ''
            Whether to deeply analyze media file to get audio tracks language.
            When turned on, enables `languages.selection.unknownAudioLanguage` to
            be used by Bazarr.

            Sets `nixflix.bazarr.settings.general.parse_embedded_audio_track`.
          '';
        };
        unknownAudioLanguage = mkUndLanguageOption {
          description = ''
            The language to treat unknown language auto track as. shown when
            `languages.selection.deepAnalyzeMedia` is on.

            Sets `nixflix.bazarr.settings.general.default_und_audio_lang`.
          '';
          job = "recalculate missing subtitles";
        };
        unknownEmbeddedSubtitlesLanguage = mkUndLanguageOption {
          description = ''
            The language to treat unknown language embedded subtitles track as.

            Sets `nixflix.bazarr.settings.general.default_und_embedded_subtitles_lang`.
          '';
          job = "index all existing subtitles again";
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

          Sets `nixflix.bazarr.settings.general.language_equals`.
        '';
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

  config = {
    assertions = languageMappings.assertions "nixflix.bazarr.languages.mappings" cfg.languages.mappings;

    # Unconditional, so cfg.settings.general.{ip,port} exist for
    # connectionAddress even when Bazarr is disabled.
    nixflix.bazarr.settings =
      let
        general = cfg.application.general;
        inherit (cfg.languages) selection defaultProfile;
      in
      {
        general = {
          ip = mkDefault general.host.bindAddress;
          port = mkDefault general.host.port;
          parse_embedded_audio_track = mkDefault selection.deepAnalyzeMedia;
          default_und_audio_lang = mkDefault selection.unknownAudioLanguage;
          default_und_embedded_subtitles_lang = mkDefault selection.unknownEmbeddedSubtitlesLanguage;
          language_equals = mkDefault (languageMappings.toSetting cfg.languages.mappings);
          # Whether series and movies that Bazarr adds get a default profile.
          # The profile itself is set through the API in languages/profiles.
          serie_default_enabled = mkDefault (defaultProfile.series != null);
          movie_default_enabled = mkDefault (defaultProfile.movies != null);
        };
        auth = {
          type = mkDefault general.security.authentication;
          apikey = mkDefault general.security.apiKey;
          username = mkDefault general.security.username;
          password = mkDefault general.security.password;
        };
      };
  };
}
