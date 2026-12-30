{
  pkgs,
  lib,
  evalConfig,
  check,
  ...
}:
let
  apiKey = "0123456789abcdef0123456789abcdef";

  evalWith =
    bazarr:
    (evalConfig [
      {
        nixflix = {
          enable = true;
          bazarr = {
            enable = true;
          }
          // bazarr;
        };
      }
    ]).config;

  # Bazarr with an API key, so only the assertions under test fail
  evalBazarr =
    bazarr: evalWith (lib.recursiveUpdate { application.general.security.apiKey = apiKey; } bazarr);

  failuresOf =
    config: map (assertion: assertion.message) (lib.filter (a: !a.assertion) config.assertions);

  # The failed assertion messages that contain needle
  failuresMatching =
    bazarr: needle: lib.filter (lib.hasInfix needle) (failuresOf (evalBazarr bazarr));

  fails = bazarr: needle: failuresMatching bazarr needle != [ ];
in
{
  # The declared options write into settings, which become DYNACONF_* env vars
  bazarr-settings-forwarding =
    let
      config = evalBazarr {
        application.general = {
          host.port = 7000;
          security.authentication.form = {
            username = "admin";
            password = "hash";
          };
        };
        languages = {
          selection = {
            filter = [
              "en"
              "es"
            ];
            unknownAudioLanguage = "English";
          };
          mappings = [
            {
              source = "Spanish (Latino)";
              target = "Spanish";
            }
          ];
          profiles = {
            profiles.English.groups = [ { languages = [ { language = "en"; } ]; } ];
            defaultProfiles.series = "English";
          };
        };
      };
      inherit (config.nixflix.bazarr.settings) general auth;
    in
    pkgs.runCommand "unit-test-bazarr-settings-forwarding" { } ''
      ${check "application.general.host sets general" (general.port == 7000)}
      ${check "application.general.security sets auth" (auth.type == "form")}
      ${check "languages.selection sets general as 2-letter codes" (
        general.default_und_audio_lang == "en"
      )}
      ${check "languages.mappings sets general.language_equals in Bazarr form" (
        general.language_equals == [
          "spl:spa"
          "spl@hi:spa@hi"
          "spl@forced:spa@forced"
        ]
      )}
      ${check "languages.profiles.defaultProfiles sets general.*_default_enabled" (
        general.serie_default_enabled && !general.movie_default_enabled
      )}
      ${check "settings reach the service as DYNACONF_* env vars" (
        config.systemd.services.bazarr.environment.DYNACONF_general__port == "@json 7000"
      )}
      ${check "valid settings fail no Bazarr assertion" (
        !lib.any (lib.hasInfix "nixflix.bazarr") (failuresOf config)
      )}
      echo 'PASS: bazarr-settings-forwarding' > $out
    '';

  # A value set directly in settings takes precedence over the declared options
  bazarr-settings-override =
    let
      inherit
        ((evalBazarr {
          application.general.host.port = 7000;
          languages.mappings = [
            {
              source = "Spanish (Latino)";
              target = "Spanish";
            }
          ];
          settings.general = {
            port = 7100;
            language_equals = [ "por:pob" ];
          };
        }).nixflix.bazarr.settings
        )
        general
        ;
    in
    pkgs.runCommand "unit-test-bazarr-settings-override" { } ''
      ${check "settings.general.port overrides host.port" (general.port == 7100)}
      ${check "settings.general.language_equals overrides languages.mappings" (
        general.language_equals == [ "por:pob" ]
      )}
      echo 'PASS: bazarr-settings-override' > $out
    '';

  # Bazarr reads the OIDC client secret from a file, loaded as a credential
  bazarr-oidc-client-secret =
    let
      secretFile = "/run/secrets/bazarr-oidc";
      withOidc =
        oidc:
        evalBazarr {
          application.general.security.authentication.oidc = {
            issuer = "https://auth.example.com";
            clientId = "bazarr";
            redirectUri = "https://bazarr.example.com/auth/oidc/callback";
            allowedSubjects = [ "248289761001" ];
          }
          // oidc;
        };
      config = withOidc { clientSecret._secret = secretFile; };
      service = config.systemd.services.bazarr;
      fileOf = config: config.nixflix.bazarr.settings.auth.oidc_client_secret_file;
    in
    pkgs.runCommand "unit-test-bazarr-oidc-client-secret" { } ''
      ${check "the client secret is loaded as a credential" (
        lib.elem "oidc_client_secret_file:${secretFile}" service.serviceConfig.LoadCredential
      )}
      ${check "auth.oidc_client_secret_file points at the credential" (
        fileOf config == "/run/credentials/bazarr.service/oidc_client_secret_file"
      )}
      ${check "the secret path is not in the environment" (
        !lib.any (lib.hasInfix secretFile) (lib.attrValues service.environment)
      )}
      ${check "a public client without a secret leaves the file empty" (fileOf (withOidc { }) == "")}
      echo 'PASS: bazarr-oidc-client-secret' > $out
    '';

  # The API key can be set as an option or directly in settings, but not left out
  bazarr-requires-api-key =
    let
      # Evaluates the API key that Bazarr gets, which fails when it is unset
      evaluates =
        config:
        (builtins.tryEval (builtins.deepSeq config.nixflix.bazarr.settings.auth.apikey true)).success;
    in
    pkgs.runCommand "unit-test-bazarr-requires-api-key" { } ''
      ${check "no API key fails evaluation" (!evaluates (evalWith { }))}
      ${check "security.apiKey satisfies it" (evaluates (evalBazarr { }))}
      ${check "settings.auth.apikey satisfies it" (
        evaluates (evalWith {
          settings.auth.apikey = apiKey;
        })
      )}
      echo 'PASS: bazarr-requires-api-key' > $out
    '';

  # Language settings must only use languages in languages.selection.filter
  bazarr-language-filter =
    let
      notInFilter = "which is not in nixflix.bazarr.languages.selection.filter.";
      failsWith =
        languages:
        fails {
          languages = {
            selection.filter = [ "en" ];
          }
          // languages;
        };
    in
    pkgs.runCommand "unit-test-bazarr-language-filter" { } ''
      ${check "an unknown language outside the filter fails" (
        failsWith {
          selection = {
            filter = [ "en" ];
            unknownAudioLanguage = "ja";
          };
        } ''languages.selection.unknownAudioLanguage is "ja", ${notInFilter}''
      )}
      ${check "a mapping target outside the filter fails" (
        failsWith {
          mappings = [
            {
              source = "Spanish (Latino)";
              target = "Spanish";
            }
          ];
        } ''languages.mappings has the target "spa", ${notInFilter}''
      )}
      ${check "a profile language outside the filter fails" (
        failsWith {
          profiles.profiles.Japanese.groups = [ { languages = [ { language = "ja"; } ]; } ];
        } ''languages.profiles.profiles.Japanese has the language "ja", ${notInFilter}''
      )}
      echo 'PASS: bazarr-language-filter' > $out
    '';

  # The mappings that Bazarr's Mappings tab rejects
  bazarr-language-mappings =
    let
      failsWith = mappings: fails { languages.mappings = mappings; };
      spanish = {
        source = "Spanish (Latino)";
        target = "Spanish";
      };
    in
    pkgs.runCommand "unit-test-bazarr-language-mappings" { } ''
      ${check "a mapping to the same language and type fails" (
        failsWith [
          {
            source = "English";
            target = "English";
          }
        ] "maps subtitles to the same language and type"
      )}
      ${check "a mapping between HI and forced fails" (
        failsWith [
          (
            spanish
            // {
              sourceType = "hi";
              targetType = "forced";
            }
          )
        ] "maps between HI and forced subtitles"
      )}
      ${check "the same mapping twice fails" (
        failsWith [
          spanish
          spanish
        ] "has the same mapping more than once"
      )}
      ${check "one source with several targets fails" (
        failsWith [
          spanish
          (spanish // { target = "Portuguese"; })
        ] "maps one source to several targets"
      )}
      ${check "chained mappings fail" (
        failsWith [
          spanish
          {
            source = "Spanish";
            target = "Portuguese";
          }
        ] "chains mappings"
      )}
      echo 'PASS: bazarr-language-mappings' > $out
    '';

  bazarr-language-profiles =
    let
      failsWith =
        languages:
        fails {
          languages = {
            selection.filter = [ "en" ];
          }
          // languages;
        };
      english.languages = [ { language = "en"; } ];
    in
    pkgs.runCommand "unit-test-bazarr-language-profiles" { } ''
      ${check "a profile without groups fails" (
        failsWith { profiles.profiles.Empty.groups = [ ]; } "profiles.profiles.Empty.groups is empty"
      )}
      ${check "a group without languages fails" (
        failsWith {
          profiles.profiles.English.groups = [ { languages = [ ]; } ];
        } "profiles.profiles.English.groups has no languages in group 1"
      )}
      ${check "a cutoff past the last group fails" (
        failsWith {
          profiles.profiles.English = {
            groups = [ english ];
            cutoff = 2;
          };
        } "profiles.profiles.English.cutoff is 2, but the profile has 1 group."
      )}
      ${check "a default profile that is not declared fails" (
        failsWith
          {
            profiles = {
              profiles.English.groups = [ english ];
              defaultProfiles.series = "Missing";
            };
          }
          ''defaultProfiles.series is "Missing", which is not in nixflix.bazarr.languages.profiles.profiles.''
      )}
      echo 'PASS: bazarr-language-profiles' > $out
    '';

  bazarr-notification-providers = pkgs.runCommand "unit-test-bazarr-notification-providers" { } ''
    ${check "a known provider passes" (
      !fails { notifications.providers.Discord.url = "discord://id/token"; } "unknown provider"
    )}
    ${check "an unknown provider fails" (
      fails {
        notifications.providers.Nope.url = "nope://";
      } ''nixflix.bazarr.notifications.providers has an unknown provider: "Nope".''
    )}
    echo 'PASS: bazarr-notification-providers' > $out
  '';

  # The chosen login method's type requires its fields
  bazarr-login =
    let
      evaluates =
        authentication:
        (builtins.tryEval (
          builtins.deepSeq
            (evalBazarr { application.general.security = { inherit authentication; }; })
            .nixflix.bazarr.settings.auth
            true
        )).success;
      credentials = {
        username = "admin";
        password = "hash";
      };
      oidc = {
        issuer = "https://auth.example.com";
        clientId = "bazarr";
        redirectUri = "https://bazarr.example.com/auth/oidc/callback";
        allowedSubjects = [ "248289761001" ];
      };
    in
    pkgs.runCommand "unit-test-bazarr-login" { } ''
      ${check "form login with a username and password evaluates" (evaluates {
        form = credentials;
      })}
      ${check "form login without a password fails" (!evaluates { form.username = "admin"; })}
      ${check "two login methods at once fail" (
        !evaluates {
          form = credentials;
          basic = credentials;
        }
      )}
      ${check "a complete OIDC setup evaluates" (evaluates {
        inherit oidc;
      })}
      ${check "OIDC without an issuer fails" (!evaluates { oidc = removeAttrs oidc [ "issuer" ]; })}
      ${check "OIDC without allowed subjects fails" (
        !evaluates {
          oidc = oidc // {
            allowedSubjects = [ ];
          };
        }
      )}
      echo 'PASS: bazarr-login' > $out
    '';

}
