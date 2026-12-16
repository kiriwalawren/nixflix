{
  system ? builtins.currentSystem,
  pkgs ? import <nixpkgs> { inherit system; },
  nixosModules,
}:
# Port mappings must not DNAT traffic the host only forwards (exit node, router).
# Test key pair (generated offline, for test use only — never use in production)
let
  clientPrivateKey = "mMkEkIbJRFXPIIvAaZqxqOIkS/jf1AAXU1yBPH2b9Wo=";
  serverPublicKey = "HbV4JZx1qOD+iOHQnuIbhl066vwliUYo39UA6/7ypBU=";
  port = 7878;

  httpServer =
    marker: bind:
    let
      root = pkgs.writeTextDir "index.html" marker;
    in
    "${pkgs.python3}/bin/python3 -m http.server ${toString port} --bind ${bind} --directory ${root}";
in
pkgs.testers.runNixOSTest {
  name = "vpn-forwarded-dnat-test";

  # Node addresses are 192.168.<vlan>.<node number, by sorted name>:
  # lanclient 192.168.2.1, router 192.168.1.2 / 192.168.2.2, server 192.168.1.3
  nodes = {
    # Remote host listening on the same port as the confined service
    server = _: {
      networking.enableIPv6 = false;
      virtualisation.vlans = [ 1 ];
      networking.interfaces.eth1.ipv4.routes = [
        {
          address = "192.168.2.0";
          prefixLength = 24;
          via = "192.168.1.2";
        }
      ];
      networking.firewall.allowedTCPPorts = [ port ];
      systemd.services.remote-http = {
        wantedBy = [ "multi-user.target" ];
        serviceConfig.ExecStart = httpServer "remote" "0.0.0.0";
      };
    };

    # Forwards lanclient's traffic, like a Tailscale exit node
    router = _: {
      imports = [ nixosModules ];

      networking.enableIPv6 = false;
      virtualisation.vlans = [
        1
        2
      ];

      nixflix = {
        enable = true;
        vpn = {
          enable = true;
          wgConfFile = pkgs.writeText "wg0.conf" ''
            [Interface]
            Address = 10.100.0.2/24
            PrivateKey = ${clientPrivateKey}
            DNS = 10.100.0.1

            [Peer]
            PublicKey = ${serverPublicKey}
            Endpoint = 192.168.1.3:51820
            AllowedIPs = 0.0.0.0/0
          '';
          allowedIngress = [ "192.168.2.0/24" ];
        };
      };

      vpnNamespaces.wg.portMappings = [
        {
          from = port;
          to = port;
          protocol = "tcp";
        }
      ];

      systemd.services.confined-http = {
        wantedBy = [ "multi-user.target" ];
        vpnConfinement = {
          enable = true;
          vpnNamespace = "wg";
        };
        serviceConfig.ExecStart = httpServer "namespace" "192.168.15.1";
      };
    };

    lanclient = { pkgs, ... }: {
      networking.enableIPv6 = false;
      virtualisation.vlans = [ 2 ];
      networking.interfaces.eth1.ipv4.routes = [
        {
          address = "192.168.1.0";
          prefixLength = 24;
          via = "192.168.2.2";
        }
      ];
      environment.systemPackages = [ pkgs.curl ];
    };
  };

  testScript = ''
    start_all()

    server.wait_for_unit("remote-http.service")
    server.wait_for_open_port(${toString port})
    router.wait_for_unit("wg.service", timeout=60)
    router.wait_for_unit("nixflix-wg-dnat-local-only.service")
    router.wait_for_unit("confined-http.service")
    router.wait_for_open_port(${toString port}, addr="192.168.15.1", timeout=60)

    def fetch(addr):
        return lanclient.succeed(f"curl -sf --max-time 5 http://{addr}:${toString port}/").strip()

    def assert_scoped(when):
        got = fetch("192.168.1.3")
        assert got == "remote", f"{when}: forwarded traffic was DNAT'd into the namespace (got {got!r})"
        got = fetch("192.168.2.2")
        assert got == "namespace", f"{when}: port mapping to the host no longer reaches the namespace (got {got!r})"

    assert_scoped("after boot")

    # Without the rule, the forwarded connection is hijacked: the test detects the bug
    router.succeed("iptables -w -t nat -D wg-prerouting -m addrtype ! --dst-type LOCAL -j RETURN")
    got = fetch("192.168.1.3")
    assert got == "namespace", f"expected hijack without the rule, got {got!r}"

    # Reloading the namespace refills its chain; the rule must come back
    router.succeed("systemctl reload wg.service")
    # The propagated reload runs after wg's reload returns
    router.wait_until_succeeds("test \"$(systemctl show -p ActiveState --value nixflix-wg-dnat-local-only)\" = active", timeout=30)
    assert_scoped("after reload")

    router.succeed("systemctl restart wg.service")
    router.wait_for_unit("nixflix-wg-dnat-local-only.service")
    router.wait_for_open_port(${toString port}, addr="192.168.15.1", timeout=60)
    assert_scoped("after restart")

    # A switch that adds the unit to a running system leaves wg untouched and only
    # starts active targets
    router.succeed("systemctl stop nixflix-wg-dnat-local-only.service")
    router.succeed("iptables -w -t nat -D wg-prerouting -m addrtype ! --dst-type LOCAL -j RETURN")
    router.succeed("systemctl start multi-user.target")
    router.wait_for_unit("nixflix-wg-dnat-local-only.service")
    assert_scoped("after a switch")

    rules = router.succeed("iptables -w -t nat -S wg-prerouting")
    assert rules.count("--dst-type LOCAL") == 1, f"rule duplicated or missing: {rules}"
  '';
}
