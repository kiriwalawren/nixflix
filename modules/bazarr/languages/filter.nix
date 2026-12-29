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

  codes = unique cfg.languages.filter;

  # Bazarr disables every language, then enables each code it is sent
  # (SystemSettings.post in bazarr/api/system/settings.py).
  formArgs = concatMapStringsSep " " (
    code: "--form-string ${escapeShellArg "languages-enabled=${code}"}"
  ) (if codes == [ ] then [ "" ] else codes); # send empty code to disable all languages
in
{
  options.nixflix.bazarr.languages.filter = mkOption {
    type = types.listOf languageType;
    default = [ ];
    example = [
      "en"
      "Portuguese (Brazil)"
    ];
    description = ''
      The Languages Filter in Bazarr's Settings → Languages: the languages
      that language profiles and other language settings can use.

      Each entry is a 2- or 3-letter code, such as `"en"` or `"eng"`, or the
      English name that Bazarr's web UI shows, such as `"Portuguese (Brazil)"`.
      Codes are the stable choice, as a Bazarr update can rename a language.
      The full list is in `modules/bazarr/languageDefs.nix`.

      Use an empty list `[]` to disable all languages.
    '';
  };

  config = mkIf (config.nixflix.enable && cfg.enable) {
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
