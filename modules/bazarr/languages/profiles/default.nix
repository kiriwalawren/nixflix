{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  cfg = config.nixflix.bazarr;
  inherit (cfg.languages.profiles) defaultProfiles;
  declaredProfiles = removeAttrs cfg.languages.profiles [
    "defaultProfiles"
    "tagBasedSelection"
  ];
  profiles = filterAttrs (_: profile: profile.enable) declaredProfiles;
  ready = import ../../../../lib/readyTargets.nix { app = "bazarr"; };
  mkSecureCurl = import ../../../../lib/mk-secure-curl.nix { inherit lib pkgs; };
  jq = getExe pkgs.jq;

  apiCurl =
    path: extra:
    mkSecureCurl cfg.settings.auth.apikey (
      {
        url = "http://${cfg.connectionAddress}:${toString cfg.settings.general.port}${
          removeSuffix "/" (cfg.settings.general.base_url or "")
        }/api/${path}";
        extraArgs = "-Sf --max-time 30";
      }
      // extra
    );

  # Bazarr's string booleans for each choice, as its web UI maps them
  typeFlags = {
    normal = {
      hi = "False";
      forced = "False";
    };
    hi = {
      hi = "True";
      forced = "False";
    };
    nonHi = {
      hi = "Excluded";
      forced = "False";
    };
    forced = {
      hi = "False";
      forced = "True";
    };
  };
  audioFlags = {
    always = {
      audio_exclude = "False";
      audio_only_include = "False";
    };
    matching = {
      audio_exclude = "False";
      audio_only_include = "True";
    };
    notMatching = {
      audio_exclude = "True";
      audio_only_include = "False";
    };
  };

  toApi =
    name: profile:
    let
      firstLanguageId =
        groupId:
        1 + foldl' (sum: group: sum + length group.languages) 0 (take (groupId - 1) profile.groups);
      langToApi =
        groupId: offset: language:
        {
          id = firstLanguageId groupId + offset;
          inherit (language) language;
        }
        // typeFlags.${language.type}
        // audioFlags.${language.audio};
    in
    {
      inherit name;
      inherit (profile) mustContain mustNotContain tag;
      # Bazarr stores it as an int and lists it as 0 or 1
      originalFormat = if profile.originalFormat then 1 else 0;
      profileType = "enhanced";
      cutoff = if profile.cutoff == "any" then 65535 else profile.cutoff;
      items.groups = imap1 (index: group: {
        id = index;
        inherit (group) operator;
        items = imap0 (langToApi index) group.languages;
      }) profile.groups;
    };

  profileAssertions =
    name: profile:
    let
      option = showOption [
        "nixflix"
        "bazarr"
        "languages"
        "profiles"
        name
      ];
      groupCount = length profile.groups;
      codes = unique (
        concatMap (group: map (language: language.language) group.languages) profile.groups
      );
    in
    [
      {
        assertion = profile.groups != [ ];
        message = "${option}.groups is empty. A profile needs at least one group.";
      }
      {
        assertion = !(isInt profile.cutoff) || profile.cutoff <= groupCount;
        message = "${option}.cutoff is ${toString profile.cutoff}, but the profile has ${toString groupCount} group${
          optionalString (groupCount != 1) "s"
        }.";
      }
    ]
    ++ imap1 (index: group: {
      assertion = group.languages != [ ];
      message = "${option}.groups has no languages in group ${toString index}. A group needs at least one.";
    }) profile.groups
    # Bazarr's backend doesn't check this, but its UI doesn't show languages
    # that are not in the filter
    ++ map (code: {
      assertion = elem code cfg.languages.selection.filter;
      message = "${option} has the language \"${code}\", which is not in nixflix.bazarr.languages.selection.filter.";
    }) codes;
in
{
  imports = [ ./options.nix ];

  config = mkIf (config.nixflix.enable && cfg.enable) {
    assertions =
      concatLists (mapAttrsToList profileAssertions profiles)
      ++ mapAttrsToList (option: name: {
        assertion = name == null || profiles ? ${name};
        message =
          if declaredProfiles ? ${name} then
            "nixflix.bazarr.languages.profiles.defaultProfiles.${option} is \"${name}\", but nixflix.bazarr.languages.profiles.${name}.enable is false."
          else
            "nixflix.bazarr.languages.profiles.defaultProfiles.${option} is \"${name}\", which is not a profile in nixflix.bazarr.languages.profiles.";
      }) defaultProfiles;

    systemd.services.bazarr-language-profiles = ready.mkSettingsService {
      description = "Configure Bazarr's language profiles";

      script = ''
        set -eu

        existing=$(${apiCurl "system/languages/profiles" { }})
        # A profile keeps the id of the first existing profile with that name,
        # so its series and movies keep it. Other names get ids above the highest
        # existing one.
        profiles=$(echo "$existing" | ${jq} -c \
          --argjson declared ${escapeShellArg (toJSON (mapAttrsToList toApi profiles))} \
          '. as $existing
          | reduce $declared[] as $profile (
              { next: (($existing | map(.profileId) | max) // 0) + 1, profiles: [] };
              (first($existing[] | select(.name == $profile.name) | .profileId) // null) as $id
              | if $id == null then
                  .profiles += [ $profile + { profileId: .next } ] | .next += 1
                else
                  .profiles += [ $profile + { profileId: $id } ]
                end
            )
          | .profiles')
        names=$(echo "$profiles" | ${jq} -r \
          'if . == [] then "none" else map("\(.name) (id \(.profileId))") | join(", ") end')

        # Saving profiles makes Bazarr recompute the missing subtitles of every
        # series and movie, so skip it when nothing changed.
        #
        # Converts each of Bazarr's profiles to the shape toApi produces, then
        # compares the two lists sorted by profileId. GET lists an enhanced
        # profile's languages twice (update_profile_id_list in app/database.py):
        # `groups`, as saved, and `items`, every language of every group in one
        # flat list. The settings API takes `items = { groups = [ ... ]; }`
        # instead, so the new object rebuilds `items` from `groups` and copies only
        # the fields toApi sets, which drops the flat list.
        #
        # A basic profile has no `groups`, so its rebuilt `items.groups` is null.
        # It never matches, and the save converts it to an enhanced profile.
        if printf '%s\n%s\n' "$existing" "$profiles" | ${jq} -s -e '
          (.[0] | map({
            profileId, name, profileType, cutoff, mustContain, mustNotContain, originalFormat, tag,
            items: { groups: .groups }
          }) | sort_by(.profileId))
          == (.[1] | sort_by(.profileId))
        ' >/dev/null; then
          echo "Language profiles are already up to date: $names"
        else
          echo "Saving language profiles: $names"
          # send the whole set of profiles, because Bazarr deletes the profiles that are not in it
          # sent on its own, because Bazarr always writes profiles to its database before it validates other fields
          ${apiCurl "system/settings" {
            method = "POST";
            extraArgs = ''-Sf --max-time 30 --form-string "languages-profiles=$profiles"'';
          }}
        fi

        # The default profiles hold an id, so they are set here and not as
        # DYNACONF_* env vars. An empty string means no profile.
        profile_id() {
          echo "$profiles" | ${jq} -r --argjson name "$1" \
            'first(.[] | select(.name == $name) | .profileId) // ""'
        }
        series_id=$(profile_id ${escapeShellArg (toJSON defaultProfiles.series)})
        movies_id=$(profile_id ${escapeShellArg (toJSON defaultProfiles.movies)})
        echo "Default profiles: series ''${series_id:-none}, movies ''${movies_id:-none}"
        ${apiCurl "system/settings" {
          method = "POST";
          extraArgs = concatStringsSep " " [
            "-Sf --max-time 30"
            ''--form-string "settings-general-serie_default_profile=$series_id"''
            ''--form-string "settings-general-movie_default_profile=$movies_id"''
          ];
        }}
      '';
    };
  };
}
