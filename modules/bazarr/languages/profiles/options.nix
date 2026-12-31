{ lib, ... }:
with lib;
let
  mkDefaultProfileOption =
    item: app: label:
    mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "English";
      description = ''
        Settings → Languages → Default Language Profiles For Newly Added Shows →
        ${label} → Profile.

        The name of the language profile that ${item}s get when Bazarr first
        adds them from ${app}. `null` gives them no profile. Nixflix sets 
        `nixflix.bazarr.settings.general.${item}_default_enabled` from this.

        Existing ${item}s are not changed. Use a profile's `tag` to give them
        a profile.
      '';
    };
in
{
  options.nixflix.bazarr.languages.profiles = {
    profiles = mkOption {
      type = types.attrsOf (
        types.submodule {
          options = {
            groups = mkOption {
              type = types.listOf (
                types.submodule {
                  options = {
                    operator = mkOption {
                      type = types.enum [
                        "AND"
                        "OR"
                      ];
                      default = "AND";
                      description = ''
                        - `"AND"`: All languages.
                        - `"OR"`: Any language.
                      '';
                    };
                    languages = mkOption {
                      type = types.listOf (
                        types.submodule {
                          options = {
                            language = mkOption {
                              type = import ../../languageType.nix { inherit lib; } "code2";
                              example = "en";
                              description = ''
                                A language code or name. It must be in `languages.selection.filter`.
                              '';
                            };
                            type = mkOption {
                              type = types.enum [
                                "normal"
                                "hi"
                                "nonHi"
                                "forced"
                              ];
                              default = "normal";
                              description = ''
                                Subtitle type:

                                - `"normal"`: Full subtitles · hearing-impaired allowed.
                                - `"hi"`: Hearing-impaired required.
                                - `"nonHi"`: Exclude hearing-impaired.
                                - `"forced"`: Forced subtitles · foreign dialogue only.
                              '';
                            };
                            audio = mkOption {
                              type = types.enum [
                                "always"
                                "matching"
                                "notMatching"
                              ];
                              default = "always";
                              description = ''
                                Search only when:

                                - `"always"`: Always.
                                - `"matching"`: Only when a matching audio track is present.
                                - `"notMatching"`: Only when no matching audio track is present.
                              '';
                            };
                          };
                        }
                      );
                      example = literalExpression ''[ { language = "en"; type = "forced"; } ]'';
                      description = "The languages of the group. A group needs at least one.";
                    };
                  };
                }
              );
              example = literalExpression ''
                [
                  { languages = [ { language = "en"; } ]; }
                  { operator = "OR"; languages = [ { language = "ja"; } { language = "zt"; } ]; }
                ]
              '';
              description = ''
                The profile's subtitle requirements. A profile needs at least one group.
              '';
            };
            cutoff = mkOption {
              type = types.nullOr (types.either (types.enum [ "any" ]) types.ints.positive);
              default = null;
              example = 1;
              description = ''
                When Bazarr should stop searching:

                - `null`: keep searching until every group is satisfied.
                - `"any"`: stop as soon as any group is satisfied.
                - A number: stop once the group is satisfied. The number is the index of the group 
                  in `groups`, starting from 1.
              '';
            };
            mustContain = mkOption {
              type = types.listOf types.str;
              default = [ ];
              example = [ "WEB" ];
              description = ''
                Regular expressions that a subtitle's release name must
                all match, ignoring case. Subtitles without a release name are kept.
              '';
            };
            mustNotContain = mkOption {
              type = types.listOf types.str;
              default = [ ];
              example = [ "YTS" ];
              description = ''
                Regular expressions that reject a subtitle when its
                release name matches any of them, ignoring case.
              '';
            };
            originalFormat = mkOption {
              type = types.bool;
              default = false;
              description = ''
                Keep the original subtitle format that the provider gives,
                such as `.ass`, instead of converting to `.srt`.
              '';
            };
            tag = mkOption {
              type = types.nullOr types.str;
              default = null;
              example = "anime";
              description = ''
                A Sonarr or Radarr tag. Series and movies with this tag get this
                profile on every sync when `languages.profiles.tagBasedSelection.series` or
                `movies` is on.
              '';
            };
          };
        }
      );
      default = { };
      example = literalExpression ''
        {
          English.groups = [ { languages = [ { language = "en"; } ]; } ];
          # English or Japanese, whichever is found first
          Anime = {
            groups = [
              { languages = [ { language = "en"; } ]; }
              { languages = [ { language = "ja"; } ]; }
            ];
            cutoff = "any";
            tag = "anime";
          };
        }
      '';
      description = ''
        Settings → Languages → Languages Profile, by Profile name.

        Profiles that are not declared are deleted. A profile is identified 
        by its name, so renaming one deletes it and creates a new one. 
        Series and movies that had a deleted profile lose the profile.
      '';
    };

    defaultProfiles = {
      series = mkDefaultProfileOption "serie" "Sonarr" "Series";
      movies = mkDefaultProfileOption "movie" "Radarr" "Movies";
    };
  };
}
