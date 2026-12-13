{
  lib,
  evalConfig,
  assertTest,
  ...
}:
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

  resolvBinds = map (path: "/etc/netns/wg/resolv.conf:${path}:norbind") [
    "/etc/resolv.conf"
    "/run/systemd/resolve/stub-resolv.conf"
    "/run/systemd/resolve/resolv.conf"
  ];

  isolated =
    resolved:
    let
      sc = (mkConfig resolved).systemd.services.radarr.serviceConfig;
    in
    sc.TemporaryFileSystem == [ "/run/systemd/resolve:ro" ]
    && lib.all (b: builtins.elem b sc.BindReadOnlyPaths) resolvBinds;
in
{
  # Provided by VPN-Confinement. See tests/vm-tests/vpn-resolved-dns.nix
  vpn-resolved-stub-isolated = assertTest "vpn-resolved-stub-isolated" (isolated true);

  vpn-no-resolved-stub-isolated = assertTest "vpn-no-resolved-stub-isolated" (isolated false);
}
