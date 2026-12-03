{
  pkgs,
  lib,
  evalConfig,
  check,
  ...
}:
{
  maintainerr-bind-address =
    let
      bindsTo =
        bindAddress:
        let
          cfg =
            (evalConfig [
              {
                nixflix = {
                  enable = true;
                  maintainerr = {
                    enable = true;
                  }
                  // lib.optionalAttrs (bindAddress != null) { inherit bindAddress; };
                };
              }
            ]).config;
        in
        {
          host = cfg.systemd.services.maintainerr.environment.UI_HOSTNAME;
          inherit (cfg.nixflix.maintainerr) connectionAddress;
        };
      default = bindsTo null;
      all = bindsTo "0.0.0.0";
      lan = bindsTo "192.168.1.10";
    in
    pkgs.runCommand "unit-test-maintainerr-bind-address" { } ''
      ${check "default UI_HOSTNAME is 127.0.0.1" (default.host == "127.0.0.1")}
      ${check "default connectionAddress is 127.0.0.1" (default.connectionAddress == "127.0.0.1")}
      ${check "0.0.0.0 sets UI_HOSTNAME" (all.host == "0.0.0.0")}
      ${check "0.0.0.0 connects via 127.0.0.1" (all.connectionAddress == "127.0.0.1")}
      ${check "LAN IP sets UI_HOSTNAME" (lan.host == "192.168.1.10")}
      ${check "LAN IP is the connectionAddress" (lan.connectionAddress == "192.168.1.10")}
      echo 'PASS: maintainerr-bind-address' > $out
    '';
}
