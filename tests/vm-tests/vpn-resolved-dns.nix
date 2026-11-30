{
  system ? builtins.currentSystem,
  pkgs ? import <nixpkgs> { inherit system; },
  nixosModules,
}:
# Confined services must keep VPN DNS after resolved rewrites stub-resolv.conf.
# Test key pairs (generated offline, for test use only — never use in production)
let
  serverPrivateKey = "OHuizKpqnG0fWUfIbQZpk3lm5VVDO3EbcJGJLbJcWHk=";
  serverPublicKey = "HbV4JZx1qOD+iOHQnuIbhl066vwliUYo39UA6/7ypBU=";
  clientPrivateKey = "mMkEkIbJRFXPIIvAaZqxqOIkS/jf1AAXU1yBPH2b9Wo=";
  clientPublicKey = "ok6MHFQbiCwnNFmZJ8RKfhNBegjCIWFreEuX+4NRySQ=";
in
pkgs.testers.runNixOSTest {
  name = "vpn-resolved-dns-test";

  nodes = {
    server = _: {
      networking.enableIPv6 = false;

      networking.wireguard.interfaces.wg0 = {
        ips = [ "10.100.0.1/24" ];
        listenPort = 51820;
        privateKey = serverPrivateKey;
        peers = [
          {
            publicKey = clientPublicKey;
            allowedIPs = [ "10.100.0.2/32" ];
          }
        ];
      };

      networking.firewall.allowedUDPPorts = [
        51820
        53
      ];

      services.dnsmasq = {
        enable = true;
        settings = {
          interface = "wg0";
          bind-interfaces = true;
          listen-address = "10.100.0.1";
          address = [ "/test.vpn.local/10.100.0.1" ];
        };
      };
      systemd.services.dnsmasq = {
        after = [ "wireguard-wg0.service" ];
        wants = [ "wireguard-wg0.service" ];
      };
    };

    client = { pkgs, ... }: {
      imports = [ nixosModules ];

      networking.enableIPv6 = false;
      services.resolved.enable = true;

      # Force IPv4 WireGuard endpoint (see vpn-integration.nix)
      environment.etc."gai.conf".text = "precedence ::ffff:0:0/96  100\n";

      virtualisation.cores = 4;

      networking.firewall.extraCommands = ''
        iptables -t nat -A POSTROUTING -s 192.168.15.0/24 -j MASQUERADE
      '';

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
            Endpoint = server:51820
            AllowedIPs = 0.0.0.0/0
          '';
          allowedIngress = [ "192.168.1.0/24" ];
        };

        radarr = {
          enable = true;
          vpn.enable = true;
          config = {
            hostConfig = {
              username = "admin";
              password._secret = pkgs.writeText "radarr-password" "testpass";
            };
            apiKey._secret = pkgs.writeText "radarr-apikey" "radarr11111111111111111111111111";
          };
        };
      };
    };
  };

  testScript = ''
    start_all()

    server.wait_for_unit("wireguard-wg0.service")
    server.wait_for_unit("dnsmasq.service")
    client.wait_for_unit("wg.service", timeout=60)
    client.wait_for_unit("systemd-resolved.service")
    client.wait_for_unit("radarr.service", timeout=120)
    # radarr-config restarts radarr once
    client.wait_for_unit("radarr-config.service", timeout=120)
    client.wait_for_unit("radarr.service", timeout=120)
    client.wait_until_succeeds("ip netns exec wg ping -c1 -W2 10.100.0.1", timeout=30)

    client.succeed("test \"$(readlink -f /etc/resolv.conf)\" = /run/systemd/resolve/stub-resolv.conf")

    radarr_pid = client.succeed("systemctl show radarr -p MainPID --value").strip()

    def radarr(cmd):
        return client.succeed(f"nsenter -t {radarr_pid} -n -m {cmd}").strip()

    def assert_vpn_dns(when):
        resolv = radarr("cat /etc/resolv.conf")
        assert "nameserver 10.100.0.1" in resolv, f"{when}: radarr is not using VPN DNS: {resolv}"
        addr = radarr("getent hosts test.vpn.local")
        assert addr.startswith("10.100.0.1"), f"{when}: radarr failed to resolve via VPN DNS: {addr}"

    assert_vpn_dns("before resolved rewrite")

    # resolved only replaces the file when its content changes
    inode_before = client.succeed("stat -c %i /run/systemd/resolve/stub-resolv.conf").strip()
    client.succeed("resolvectl domain eth1 regression.test")
    client.wait_until_succeeds("grep -q regression.test /run/systemd/resolve/stub-resolv.conf", timeout=10)
    inode_after = client.succeed("stat -c %i /run/systemd/resolve/stub-resolv.conf").strip()
    assert inode_before != inode_after, "resolved did not replace stub-resolv.conf; test trigger is ineffective"

    pid_now = client.succeed("systemctl show radarr -p MainPID --value").strip()
    assert pid_now == radarr_pid, f"radarr restarted during the test ({radarr_pid} -> {pid_now})"
    assert_vpn_dns("after resolved rewrite")
  '';
}
