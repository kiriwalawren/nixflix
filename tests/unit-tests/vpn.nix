{ evalConfig, assertTest, ... }:
let
  mkConfig =
    resolved:
    (evalConfig [
      {
        services.resolved.enable = resolved;
        nixflix = {
          enable = true;
          vpn = {
            enable = true;
            wgConfFile = "/etc/wireguard/test.conf";
          };
          radarr = {
            enable = true;
            vpn.enable = true;
            config = {
              hostConfig = {
                port = 7878;
                username = "admin";
                password._secret = "/run/secrets/radarr-pass";
              };
              apiKey._secret = "/run/secrets/radarr-api";
            };
          };
        };
      }
    ]).config;

  resolvBind = "/etc/netns/wg/resolv.conf:/run/systemd/resolve/stub-resolv.conf";
in
{
  # See modules/vpn.nix and tests/vm-tests/vpn-resolved-dns.nix
  vpn-resolved-stub-isolated =
    let
      sc = (mkConfig true).systemd.services.radarr.serviceConfig;
    in
    assertTest "vpn-resolved-stub-isolated" (
      sc.TemporaryFileSystem == [ "/run/systemd/resolve" ]
      && builtins.elem resolvBind sc.BindReadOnlyPaths
    );

  vpn-no-resolved-no-stub-isolation =
    let
      sc = (mkConfig false).systemd.services.radarr.serviceConfig;
    in
    assertTest "vpn-no-resolved-no-stub-isolation" (
      !(sc ? TemporaryFileSystem) && !(builtins.elem resolvBind sc.BindReadOnlyPaths)
    );
}
