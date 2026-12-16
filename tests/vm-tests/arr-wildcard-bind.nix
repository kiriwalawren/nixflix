{
  system ? builtins.currentSystem,
  pkgs ? import <nixpkgs> { inherit system; },
  nixosModules,
}:
let
  pkgsUnfree = import pkgs.path {
    inherit system;
    config.allowUnfree = true;
  };
in
pkgsUnfree.testers.runNixOSTest {
  name = "arr-wildcard-bind-test";

  nodes.machine = { pkgs, ... }: {
    imports = [ nixosModules ];

    virtualisation.cores = 4;

    nixflix = {
      enable = true;

      radarr = {
        enable = true;
        # Binds to 0.0.0.0.
        openFirewall = true;
        mediaDirs = [ "/media/movies" ];
        # With Allowed Hosts set, Radarr's host filter rejects `Host: 0.0.0.0`
        # with a 400, so nixflix's own API calls must not go to the wildcard
        # address.
        settings.server.allowedHosts = "radarr.example.com";
        config = {
          hostConfig = {
            port = 7878;
            username = "admin";
            password._secret = pkgs.writeText "radarr-password" "testpassword123";
          };
          apiKey._secret = pkgs.writeText "radarr-apikey" "abcd1234abcd1234abcd1234abcd1234";
        };
      };
    };
  };

  testScript = ''
    start_all()

    RADARR_KEY = "abcd1234abcd1234abcd1234abcd1234"

    machine.wait_for_unit("radarr.service", timeout=180)
    machine.wait_for_open_port(7878, timeout=180)

    # Each of these waits for the API first, then configures Radarr through it.
    machine.wait_for_unit("radarr-config.service", timeout=180)
    machine.wait_for_unit("radarr.service", timeout=60)
    machine.wait_for_open_port(7878, timeout=60)
    machine.wait_for_unit("radarr-rootfolders.service", timeout=120)
    machine.wait_for_unit("radarr-delayprofiles.service", timeout=60)
    machine.wait_for_unit("radarr-mediamanagement.service", timeout=60)
    machine.wait_for_unit("radarr-metadata.service", timeout=60)

    # The scenario under test: Radarr listens on the wildcard address...
    machine.succeed("ss -Htln 'sport = :7878' | grep -F '0.0.0.0:7878'")

    # ...and its host filter is active.
    def status(host):
        return machine.succeed(
            f"curl -s -o /dev/null -w '%{{http_code}}' -H 'Host: {host}' "
            f"-H 'X-Api-Key: {RADARR_KEY}' http://127.0.0.1:7878/api/v3/system/status"
        ).strip()

    assert status("0.0.0.0:7878") == "400", "Expected Host 0.0.0.0 to be rejected"
    assert status("radarr.example.com") == "200", "Expected the allowed host to pass"
    assert status("127.0.0.1:7878") == "200", "Expected 127.0.0.1 to pass"

    folders = machine.succeed(
        f"curl -sf -H 'X-Api-Key: {RADARR_KEY}' http://127.0.0.1:7878/api/v3/rootfolder"
    )
    assert "/media/movies" in folders, "Root folder not created"
  '';
}
