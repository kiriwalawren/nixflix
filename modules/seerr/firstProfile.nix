{ lib, nixflix }:
anime:
let
  recyclarrProfiles = lib.optionals nixflix.recyclarr.enable nixflix.recyclarr.cleanupUnmanagedProfiles.managedProfiles;
  isAnime = ''.name | ascii_downcase | contains("anime")'';
  match = if anime then isAnime else "${isAnime} | not";
in
lib.escapeShellArgs [
  "--argjson"
  "recyclarr"
  (builtins.toJSON recyclarrProfiles)
  "-c"
  "[(.profiles[] | select(.name | IN($recyclarr[])) | select(${match})), (.profiles[] | select(${match})), .profiles[0]] | first"
]
