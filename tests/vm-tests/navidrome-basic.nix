{
  system ? builtins.currentSystem,
  pkgs ? import <nixpkgs> { inherit system; },
  nixosModules,
}:
pkgs.testers.runNixOSTest {
  name = "navidrome-users";

  nodes.machine = {
    imports = [ nixosModules ];

    virtualisation = {
      diskSize = 2 * 1024;
      memorySize = 2048;
    };

    nixflix = {
      enable = true;

      navidrome = {
        enable = true;

        libraries.Extra.path = "/data/media/extra";

        plugins = {
          "lyrics".enable = true;
          "apple-music" = {
            enable = true;
            config = {
              cache_ttl_days = 14;
              countries = "us,ca";
              enable_album_images = false;
            };
          };
          "audiomuseai" = {
            enable = true;
            config = {
              apiUrl = "http://audiomuseai.example.com:8000";
              apiToken._secret = pkgs.writeText "audiomuseai_api_token" "test-audiomuseai-secret-token";
            };
          };
        };

        users = {
          kiri = {
            userName = "kiri";
            isAdmin = true;
            mutable = false;
            password._secret = pkgs.writeText "kiri_password" "321password";
            email = "kiri@example.com";
          };

          bob = {
            userName = "bob";
            isAdmin = false;
            mutable = false;
            password = "password123";
            email = "bob@example.com";
          };
        };
      };
    };
  };

  testScript = { nodes, ... }: ''
    start_all()

    import json

    port = 4533
    machine.wait_for_unit("navidrome.service", timeout=180)
    machine.wait_for_open_port(port, timeout=180)

    machine.wait_for_unit("navidrome-create-admin.service", timeout=180)
    machine.wait_for_unit("navidrome-users.service", timeout=180)

    base_url = f"http://127.0.0.1:{port}"

    print("Logging in as kiri...")
    login_payload = json.dumps({"username": "kiri", "password": "321password"})
    login_response = machine.succeed(
        f"curl -sf -X POST -H 'Content-Type: application/json' "
        f"-d '{login_payload}' {base_url}/auth/login"
    )
    token = json.loads(login_response)["token"]

    users_json = machine.succeed(
        f"curl -sf -H 'x-nd-authorization: Bearer {token}' "
        f"'{base_url}/api/user?_end=200&_order=ASC&_sort=userName&_start=0'"
    )

    users = json.loads(users_json)
    assert len(users) == 2, f"Expected 2 users, found {len(users)}"

    kiri_users = [u for u in users if u["userName"] == "kiri"]
    assert len(kiri_users) == 1, f"Expected 1 user named kiri, found {len(kiri_users)}"
    kiri = kiri_users[0]
    assert kiri["isAdmin"] == True, f"kiri should be admin, got {kiri['isAdmin']}"
    assert kiri["email"] == "kiri@example.com", f"kiri email mismatch, got {kiri['email']}"

    bob_users = [u for u in users if u["userName"] == "bob"]
    assert len(bob_users) == 1, f"Expected 1 user named bob, found {len(bob_users)}"
    bob = bob_users[0]
    assert bob["isAdmin"] == False, f"bob should not be admin, got {bob['isAdmin']}"
    assert bob["email"] == "bob@example.com", f"bob email mismatch, got {bob['email']}"

    print("All Navidrome user assertions passed!")

    machine.wait_for_unit("navidrome-libraries.service", timeout=180)

    print("Checking the Extra library was created...")
    libraries = json.loads(machine.succeed(
        f"curl -sf -H 'x-nd-authorization: Bearer {token}' "
        f"'{base_url}/api/library?_start=0&_end=100&_sort=id&_order=ASC'"
    ))
    extra = [lib for lib in libraries if lib["path"] == "/data/media/extra"]
    assert len(extra) == 1, f"Expected one /data/media/extra library, got {libraries}"
    assert extra[0]["name"] == "Extra", f"Expected library named Extra, got {extra[0]}"

    print("Checking non-admin bob was granted the Extra library...")
    bob_libraries = json.loads(machine.succeed(
        f"curl -sf -H 'x-nd-authorization: Bearer {token}' {base_url}/api/user/{bob['id']}/library"
    ))
    assert extra[0]["id"] in [lib["id"] for lib in bob_libraries], \
        f"Expected bob to have library {extra[0]['id']}, got {bob_libraries}"

    print("Checking a scan was started for the new library...")
    machine.succeed(
        "journalctl -u navidrome-libraries.service | grep -q 'Started a Navidrome scan for new libraries'"
    )

    print("Checking a rerun only deletes a library added in the app...")
    machine.succeed("mkdir -p /data/media/extra/by-hand")
    machine.succeed(
        f"curl -sf -X POST -H 'x-nd-authorization: Bearer {token}' -H 'Content-Type: application/json' "
        f"-d '{{\"name\": \"By hand\", \"path\": \"/data/media/extra/by-hand\"}}' {base_url}/api/library"
    )
    machine.succeed("systemctl restart navidrome-libraries.service")
    libraries_after = json.loads(machine.succeed(
        f"curl -sf -H 'x-nd-authorization: Bearer {token}' "
        f"'{base_url}/api/library?_start=0&_end=100&_sort=id&_order=ASC'"
    ))
    assert [lib["id"] for lib in libraries_after] == [lib["id"] for lib in libraries], \
        f"Expected only {libraries} after rerun, got {libraries_after}"

    print("All Navidrome library assertions passed!")

    print("Checking lyrics plugin was installed...")
    machine.succeed("ls /nix/store/*-navidrome-*/share/plugins/nd-lyrics.ndp")

    print("Checking LyricsPriority includes the plugin...")
    configfile = machine.succeed(
        "systemctl show navidrome.service -p ExecStart --value | grep -oP -- '--configfile \\S+' | awk '{print $2}'"
    ).strip()
    machine.succeed(f"grep -q nd-lyrics {configfile}")

    print("Checking MusicFolder is writable inside the sandbox...")
    music_folder = "${nodes.machine.nixflix.navidrome.settings.MusicFolder}"
    bind_rw = machine.succeed("systemctl show navidrome.service -p BindPaths --value")
    bind_ro = machine.succeed("systemctl show navidrome.service -p BindReadOnlyPaths --value")
    assert f"{music_folder}:{music_folder}:" in bind_rw, f"MusicFolder not in BindPaths: {bind_rw}"
    assert music_folder not in bind_ro, f"MusicFolder still in BindReadOnlyPaths: {bind_ro}"
    machine.succeed(
        f"nsenter -t $(systemctl show -p MainPID --value navidrome.service) -m "
        f"-r -S $(id -u navidrome) -G $(id -g navidrome) ${pkgs.coreutils}/bin/touch {music_folder}/.write-test"
    )

    print("All Navidrome lyrics plugin assertions passed!")

    machine.wait_for_unit("navidrome-plugins.service", timeout=180)

    print("Checking nd-lyrics plugin config round-trip...")
    lyrics_plugin_json = machine.succeed(
        f"curl -sf -H 'x-nd-authorization: Bearer {token}' {base_url}/api/plugin/nd-lyrics"
    )
    lyrics_plugin = json.loads(lyrics_plugin_json)
    assert lyrics_plugin["enabled"] == True, f"Expected nd-lyrics enabled, got {lyrics_plugin['enabled']}"

    print("Checking apple-music plugin config round-trip...")
    apple_music_json = machine.succeed(
        f"curl -sf -H 'x-nd-authorization: Bearer {token}' {base_url}/api/plugin/apple-music"
    )
    apple_music = json.loads(apple_music_json)
    assert apple_music["enabled"] == True, f"Expected apple-music enabled, got {apple_music['enabled']}"
    apple_music_config = json.loads(apple_music["config"])
    assert apple_music_config["cache_ttl_days"] == 14, \
        f"Expected cache_ttl_days=14, got {apple_music_config['cache_ttl_days']}"
    assert apple_music_config["countries"] == "us,ca", \
        f"Expected countries='us,ca', got {apple_music_config['countries']}"
    assert apple_music_config["enable_album_images"] == False, \
        f"Expected enable_album_images=False, got {apple_music_config['enable_album_images']}"

    print("All Navidrome plugin config assertions passed!")

    print("Checking the audiomuseai secret is not stored plaintext in the Nix store...")
    plain_config = machine.succeed(
        "cat /nix/store/*-navidrome-plugin-config-audiomuseai.json"
    )
    assert "apiToken" not in json.loads(plain_config), \
        f"Expected apiToken stripped out of the Nix store config, got {plain_config}"
    machine.fail(
        "grep -q test-audiomuseai-secret-token /nix/store/*-navidrome-plugin-config-audiomuseai.json"
    )

    print("Checking the audiomuseai secret is correctly resolved via the Navidrome API...")
    audiomuseai_json = machine.succeed(
        f"curl -sf -H 'x-nd-authorization: Bearer {token}' {base_url}/api/plugin/audiomuseai"
    )
    audiomuseai_plugin = json.loads(audiomuseai_json)
    assert audiomuseai_plugin["enabled"] == True, f"Expected audiomuseai enabled, got {audiomuseai_plugin['enabled']}"
    audiomuseai_config = json.loads(audiomuseai_plugin["config"])
    assert audiomuseai_config["apiToken"] == "test-audiomuseai-secret-token", \
        f"Expected apiToken resolved from the secret file, got {audiomuseai_config['apiToken']}"
    assert audiomuseai_config["apiUrl"] == "http://audiomuseai.example.com:8000", \
        f"Expected apiUrl='http://audiomuseai.example.com:8000', got {audiomuseai_config['apiUrl']}"

    print("All Navidrome plugin secret assertions passed!")
  '';
}
