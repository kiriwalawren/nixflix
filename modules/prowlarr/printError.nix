# Prints why Prowlarr refused a request. The full response can contain API keys, in URLs and in rejected values.
{ pkgs }:
pkgs.writeShellScript "prowlarr-print-error" ''
  ${pkgs.jq}/bin/jq -r '
    (if type == "array" then .[].errorMessage else .message end)
    | strings
    | gsub("(?<scheme>https?://)([^/?\\s\\]]*@)?(?<site>[^/?\\s\\]]+)[^\\s\\]]*"; "\(.scheme)\(.site)/...")
  ' "$1" 2>/dev/null || echo "Prowlarr did not return a readable error"
''
