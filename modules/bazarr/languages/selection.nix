{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  cfg = config.nixflix.bazarr;
  ready = import ../../../lib/readyTargets.nix { app = "bazarr"; };
  mkSecureCurl = import ../../../lib/mk-secure-curl.nix { inherit lib pkgs; };

  # The settings API enables languages by their 2-letter code
  languageType = import ../languageType.nix { inherit lib; } "code2";

  codes = unique cfg.languages.selection.filter;

  unknownLanguageOptions = filterAttrs (_: language: language != "") {
    inherit (cfg.languages.selection) unknownAudioLanguage unknownEmbeddedSubtitlesLanguage;
  };

  # The target languages of languages.mappings, as 3-letter codes
  code2Of = mapAttrs' (_: language: nameValuePair language.code3 language.code2) (
    import ../languageDefs.nix
  );
  mappingTargets = unique (map (mapping: mapping.target) cfg.languages.mappings);

  # Bazarr disables every language, then enables each code it is sent
  # (SystemSettings.post in bazarr/api/system/settings.py).
  formArgs = concatMapStringsSep " " (
    code: "--form-string ${escapeShellArg "languages-enabled=${code}"}"
  ) (if codes == [ ] then [ "" ] else codes); # send empty code to disable all languages
in
{
  options.nixflix.bazarr.languages.selection.filter = mkOption {
    type = types.listOf languageType;
    default = [ ];
    example = [
      "en"
      "Portuguese (Brazil)"
    ];
    description = ''
      The Languages Filter in Bazarr's Settings → Languages → Selection →
      Subtitles Language: the languages that language profiles and other
      language settings can use.

      Each entry is a 2- or 3-letter code, such as `"en"` or `"eng"`, or the
      English name that Bazarr's web UI shows, such as `"Portuguese (Brazil)"`.
      Codes are the stable choice, as a Bazarr update can rename a language.
      The full list is in `modules/bazarr/languageDefs.nix`.

      Use an empty list `[]` to disable all languages.
    '';
  };

  config = mkIf (config.nixflix.enable && cfg.enable) {
    # Checks that relevant language settings only reference languages in this filter
    # Bazarr backend doesn't check this, but its UI doesn't display languages not in the filter
    assertions =
      mapAttrsToList (name: language: {
        assertion = elem language codes;
        message = "nixflix.bazarr.languages.selection.${name} is \"${language}\", which is not in nixflix.bazarr.languages.selection.filter.";
      }) unknownLanguageOptions
      ++ map (target: {
        assertion = elem code2Of.${target} codes;
        message = "nixflix.bazarr.languages.mappings has the target \"${target}\", which is not in nixflix.bazarr.languages.selection.filter.";
      }) mappingTargets;

    systemd.services.bazarr-language-filter = ready.mkSettingsService {
      description = "Configure Bazarr's Languages Filter";

      script = ''
        set -eu
        echo ${escapeShellArg "Enabling languages: ${if codes == [ ] then "none" else toString codes}"}
        ${mkSecureCurl cfg.settings.auth.apikey {
          url = "http://${cfg.connectionAddress}:${toString cfg.settings.general.port}${
            removeSuffix "/" (cfg.settings.general.base_url or "")
          }/api/system/settings";
          method = "POST";
          extraArgs = "-Sf --max-time 30 ${formArgs}";
        }}
      '';
    };
  };
}
