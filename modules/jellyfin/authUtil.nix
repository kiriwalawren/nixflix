{
  lib,
  pkgs,
  cfg,
}:
let
  secrets = import ../../lib/secrets { inherit lib; };

  tokenFile = "/run/jellyfin/auth-token";
  token = {
    _secret = tokenFile;
  };
in
{
  inherit token;

  authScript = pkgs.writeShellScript "jellyfin-auth" ''
    set -eu

    API_KEY=${secrets.toShellValue cfg.apiKey}
    TOKEN_TMP=$(mktemp "${tokenFile}.XXXXXX")
    printf 'MediaBrowser Client="nixflix", Device="NixOS", DeviceId="nixflix-auth", Version="1.0.0", Token="%s"' "$API_KEY" > "$TOKEN_TMP"
    mv "$TOKEN_TMP" "${tokenFile}"
  '';
}
