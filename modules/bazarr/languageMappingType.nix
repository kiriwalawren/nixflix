{ lib }:
with lib;
let
  langCode3Type = import ./languageType.nix { inherit lib; } "code3";
  subtitleTypes = [
    "standard"
    "hi"
    "forced"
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

  # The entries Bazarr's Mappings tab saves for a mapping. With neither type
  # set, it saves one entry per subtitle type. Otherwise it saves one entry, and
  # an unset type is standard.
  entriesOf =
    mapping:
    let
      entry = sourceType: targetType: {
        source = {
          language = mapping.source;
          type = sourceType;
        };
        target = {
          language = mapping.target;
          type = targetType;
        };
      };
      orStandard = type: if type == null then "standard" else type;
    in
    if mapping.sourceType == null && mapping.targetType == null then
      [
        (entry "standard" "standard")
        (entry "hi" "hi")
        (entry "forced" "forced")
      ]
    else
      [ (entry (orStandard mapping.sourceType) (orStandard mapping.targetType)) ];
  entries = concatMap entriesOf;

  # Bazarr's `source:target` form, such as `spl@hi:spa@hi`. Each side is a
  # 3-letter code, followed by `@hi` or `@forced` unless it is standard.
  formatSide =
    side: if side.type == "standard" then side.language else "${side.language}@${side.type}";
  formatEntry = entry: "${formatSide entry.source}:${formatSide entry.target}";
in
{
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
            `languages.selection.filter`.
          '';
        };
        sourceType = mkSubtitleTypeOption "source";
        targetType = mkSubtitleTypeOption "target";
      };
    }
  );

  # The value of Bazarr's general.language_equals setting
  toSetting = mappings: map formatEntry (entries mappings);

  # The rules of Bazarr's Mappings tab. Its UI rejects these mappings, but backend accepts them.
  # Bazarr applies one mapping per subtitle, the first whose source matches, so these type of mappings
  # silently change what Bazarr counts as missing and what it downloads.
  assertions =
    option: mappings:
    let
      all = entries mappings;

      # The source and target are the same language and type
      isSelf = entry: entry.source == entry.target;

      # HI subtitles become forced, or forced become HI
      isHiForced =
        entry:
        (entry.source.type == "hi" && entry.target.type == "forced")
        || (entry.source.type == "forced" && entry.target.type == "hi");

      # The same entry appears more than once
      isDuplicate = entry: count (other: other == entry) all > 1;

      # Another entry has the same source but a different target
      isConflicting =
        entry: any (other: other.source == entry.source && other.target != entry.target) all;

      # Another entry's target is this entry's source, or another entry's
      # source is this entry's target. Self mappings are reported on their own.
      isChained =
        entry:
        !(isSelf entry)
        && any (
          other: !(isSelf other) && (other.target == entry.source || other.source == entry.target)
        ) all;

      mkAssertion = problem: isProblem: {
        assertion = !(any isProblem all);
        message = "${option} ${problem} (${concatStringsSep ", " (unique (map formatEntry (filter isProblem all)))}).";
      };
    in
    [
      (mkAssertion "maps subtitles to the same language and type, which does nothing" isSelf)
      (mkAssertion "maps between HI and forced subtitles" isHiForced)
      (mkAssertion "has the same mapping more than once" isDuplicate)
      (mkAssertion "maps one source to several targets, of which Bazarr only uses the first" isConflicting)
      (mkAssertion "chains mappings, where one's target is another's source, which Bazarr does not follow" isChained)
    ];
}
