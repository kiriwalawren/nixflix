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
  langCode3Type = import ./languageType.nix { inherit lib; } "code3";
  subtitleTypes = [
    "standard"
    "hi"
    "forced"
  ];
  # The `source:target` entries Bazarr's Mappings tab saves for a mapping: all
  # three subtitle types when neither type is set, otherwise one entry
  mappingEntries =
    mapping:
    let
      mappingSide = language: type: language + optionalString (type != "standard") "@${type}";
      typeOr = type: if type == null then "standard" else type;
    in
    if mapping.sourceType == null && mapping.targetType == null then
      map (type: "${mappingSide mapping.source type}:${mappingSide mapping.target type}") subtitleTypes
    else
      [
        "${mappingSide mapping.source (typeOr mapping.sourceType)}:${mappingSide mapping.target (typeOr mapping.targetType)}"
      ];
  mkSubtitleTypeOption =
    side:
    mkOption {
      type = types.nullOr (types.enum subtitleTypes);
      default = null;
      description = ''
        The subtitle type of `${side}`. When neither `sourceType` nor
        `targetType` is set, the mapping applies to every type. When only one
        is set, the other is `"standard"`. HI and forced cannot be mapped to
        each other.
      '';
    };
  mkUndLanguageOption =
    { description, job }:
    mkOption {
      type = types.nullOr langCode2Type;
      default = null;
      example = "en";
      description = ''
        ${description}

        A language code or name, as in `languages.filter`. `null`
        leaves the language unknown.

        Changing it in the web UI makes Bazarr ${job} right away. Changing it
        here does not, so existing items only change when Bazarr next does
        that on its own schedule.
      '';
    };

  settingsOptions = {
    general = {
      ip = network.mkBindAddressOption "Bind address for Bazarr Web UI.";
      port = mkOption {
        type = types.port;
        description = "Port Number";
        default = 6767;
      };
      parse_embedded_audio_track = mkOption {
        type = types.bool;
        default = false;
        description = ''
          Whether to deeply analyze media file to get audio tracks language. 
          When turned on, enables `general.default_und_audio_lang` to be used 
          by Bazarr.
        '';
      };
      default_und_audio_lang = mkUndLanguageOption {
        description = ''
          The language to treat unknown language auto track as. shown when 
          `general.parse_embedded_audio_track` is on. 
        '';
        job = "recalculate missing subtitles";
      };
      default_und_embedded_subtitles_lang = mkUndLanguageOption {
        description = ''
          The language to treat unknown language embedded subtitles track as. 
        '';
        job = "index all existing subtitles again";
      };
      language_equals = mkOption {
        type = types.listOf (
          types.submodule {
            options = {
              source = mkOption {
                type = langCode3Type;
                example = "Spanish (Latino)";
                description = "The language Bazarr accepts in place of `target`.";
              };
              target = mkOption {
                type = langCode3Type;
                example = "Spanish";
                description = ''
                  The language a language profile asks for. It must be in
                  `languages.filter`.
                '';
              };
              sourceType = mkSubtitleTypeOption "source";
              targetType = mkSubtitleTypeOption "target";
            };
          }
        );
        default = [ ];
        apply = concatMap mappingEntries;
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
          only change when Bazarr next does that on its own schedule.
        '';
      };
    };
    auth = {
      type = mkOption {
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
            configured with the `auth.oidc_*` settings.

          `"basic"` and `"form"` need `auth.username` and `auth.password`.
          Bazarr only enforces this when settings are saved in its web UI, not
          at startup, so without them nobody can log in.

          The API always requires `auth.apikey`, whatever this is set to.
        '';
      };
      apikey = secrets.mkSecretOption {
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
        description = "Username for Bazarr";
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
    };
  };

  # language_equals entries are `source:target`, each side a 3-letter code
  # with an optional `@hi` or `@forced`. Bazarr's web UI refuses mappings
  # between HI and forced subtitles, but its backend accepts them.
  subtitleTypeOf =
    side:
    let
      parts = splitString "@" side;
    in
    if length parts > 1 then last parts else "standard";
  hiForcedMappings = filter (
    entry:
    sort lessThan (map subtitleTypeOf (splitString ":" entry)) == [
      "forced"
      "hi"
    ]
  ) cfg.settings.general.language_equals;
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

    settings = mkOption {
      type = types.submodule {
        freeformType = (pkgs.formats.yaml { }).type;
        options = settingsOptions;
      };
      description = ''
        See https://github.com/morpheus65535/bazarr/blob/master/bazarr/app/config.py
      '';
      default = { };
    };
  };

  config = {
    assertions = [
      {
        assertion = hiForcedMappings == [ ];
        message = "nixflix.bazarr.settings.general.language_equals maps between HI and forced subtitles (${concatStringsSep ", " hiForcedMappings}).";
      }
    ];
  };
}
