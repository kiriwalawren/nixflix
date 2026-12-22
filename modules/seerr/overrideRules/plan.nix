{ lib }:
let
  joined = "def joined($sep): if . == [] then null else map(tostring) | join($sep) end;";
in
{
  # Input: /service/<radarr|sonarr>/<id>. Output: { rules, warnings }, the declared rules of that server
  # (with their `index` in nixflix.seerr.settings.overrideRules) in Seerr's form.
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
        . as $service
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
                    genre: ($r.genres | joined(",")),
                    language: ($r.languages | joined("|")),
                    keywords: ($r.keywords | joined(",")),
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
