{ lib }:
let
  joined = "def joined($sep): if . == [] then null else map(tostring) | join($sep) end;";
in
{
  # Input: { keywords: { <name>: [<id>] }, genres: { radarr: [{ id, name }], sonarr: [...] }, languages: [...] },
  # what TMDB returned for the declared names and language codes. Output: { keywords, genres, errors }, with the names (in lower case)
  # mapped to their IDs.
  names =
    {
      genreNames,
      languageCodes ? [ ],
    }:
    lib.escapeShellArgs [
      "--argjson"
      "genreNames"
      (builtins.toJSON genreNames)
      "--argjson"
      "languageCodes"
      (builtins.toJSON languageCodes)
      "-c"
      ''
        def kindName: if . == "radarr" then "movie" else "series" end;
        . as $tmdb
        | {
            keywords: ($tmdb.keywords | with_entries(select(.value | length == 1) | .key |= ascii_downcase | .value |= .[0])),
            genres: ($genreNames | with_entries(.key as $kind | .value = (
              [$tmdb.genres[$kind][]? | { key: (.name | ascii_downcase), value: .id }] | from_entries))),
            errors: [
              ($tmdb.keywords | to_entries[]
                | if .value == [] then
                    "Error: TMDB has no keyword named \(.key). Use its ID, which is in the address of the keyword on themoviedb.org"
                  elif (.value | length) > 1 then
                    "Error: TMDB has \(.value | length) keywords named \(.key), with the IDs \(.value | map(tostring) | join(", ")). Use one of the IDs"
                  else empty end),
              ($genreNames | to_entries[] | .key as $kind | .value[]
                | select((ascii_downcase) as $n | [$tmdb.genres[$kind][]?.name | ascii_downcase] | index($n) | not)
                | "Error: TMDB has no \($kind | kindName) genre named \(.). Its \($kind | kindName) genres are: \([$tmdb.genres[$kind][]?.name] | join(", "))"),
              ($languageCodes[]
                | select(. as $code | [$tmdb.languages[]?.iso_639_1] | index($code) | not)
                | "Error: TMDB has no language with the ISO 639-1 code \(.)")
            ]
          }
      ''
    ];

  # Input: /service/<radarr|sonarr>/<id>, and the output of `names` as $names. Output: { rules, warnings },
  # the declared rules of that server (with their `index` in nixflix.seerr.settings.overrideRules) in
  # Seerr's form.
  resolve =
    { field, rules }:
    lib.escapeShellArgs [
      "--arg"
      "field"
      field
      "--argjson"
      "rules"
      (builtins.toJSON rules)
      "-c"
      ''
        ${joined}
        def path: rtrimstr("/");
        def ids($map): map(if type == "string" then $map[ascii_downcase] else . end);
        ($field | rtrimstr("ServiceId")) as $kind
        | . as $service
        | [
            $rules[]
            | . as $r
            | (if $r.qualityProfile == null then null
               else first($service.profiles[] | select(.name == $r.qualityProfile) | .id) // false
               end) as $profileId
            | [
                (if $profileId == false then "quality profile \($r.qualityProfile)" else empty end),
                (if $r.rootFolder != null and ([$service.rootFolders[].path | path] | index($r.rootFolder | path) | not)
                 then "root folder \($r.rootFolder)" else empty end),
                ($r.tags[] as $label | select([$service.tags[].label] | index($label) | not) | "tag \($label)")
              ] as $missing
            | if $missing != [] then
                { warning: "Warning: skipping override rule \($r.index) (for \($r.service)), its \($missing | join(", ")) does not exist" }
              else
                { rule: {
                    radarrServiceId: (if $field == "radarrServiceId" then $service.server.id else null end),
                    sonarrServiceId: (if $field == "sonarrServiceId" then $service.server.id else null end),
                    users: null,
                    genre: ($r.genres | ids($names.genres[$kind]) | joined(",")),
                    language: ($r.languages | joined("|")),
                    keywords: ($r.keywords | ids($names.keywords) | joined(",")),
                    profileId: $profileId,
                    rootFolder: $r.rootFolder,
                    tags: ([$r.tags[] as $label | first($service.tags[] | select(.label == $label) | .id)] | joined(","))
                  } }
              end
          ]
        | { rules: [.[].rule // empty], warnings: [.[].warning // empty] }
      ''
    ];

  # Input: /overrideRule, and the resolved rules as $desired. Output: { delete, create }, the IDs to delete and
  # the rules to create.
  diff = lib.escapeShellArgs [
    "-c"
    ''
      def norm: {radarrServiceId, sonarrServiceId, users, genre, language, keywords, profileId, rootFolder, tags}
        | map_values(if . == "" then null else . end);
      reduce .[] as $existing ({ delete: [], create: $desired };
        (.create | index([$existing | norm])) as $i
        | if $i == null then .delete += [$existing.id] else .create |= .[:$i] + .[$i + 1:] end)
    ''
  ];
}
