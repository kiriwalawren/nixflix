{ lib }:
to:
with lib;
let
  languages = mapAttrsToList (name: language: language // { inherit name; }) (
    import ./languageDefs.nix
  );
  # Names never equal another language's code, so one lookup is enough
  byKey = listToAttrs (
    concatMap (
      language:
      map (key: nameValuePair key language) [
        language.code2
        language.code3
        (toLower language.name)
      ]
    ) languages
  );
in
types.coercedTo
  (
    types.addCheck types.str (key: byKey ? ${toLower key})
    // {
      description = "Bazarr language code or name";
    }
  )
  (key: byKey.${toLower key}.${to})
  (
    types.enum (map (language: language.${to}) languages)
    // {
      description = "Bazarr ${if to == "code2" then "2" else "3"}-letter language code";
    }
  )
