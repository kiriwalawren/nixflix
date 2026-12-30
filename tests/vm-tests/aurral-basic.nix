{
  system ? builtins.currentSystem,
  pkgs ? import <nixpkgs> { inherit system; },
  nixosModules,
}:
let
  testUsername = "admin";
  testPassword = "TestPassword!@#$%^&*";
  testApiKey = "abcd1234abcd1234abcd1234abcd1234";
  jellyfinApiKey = "jellyfinApiKey1111111111111111111";
  navidromePassword = "navidromepassword";
  listenerPassword = "listenerpassword";
  prowlarrApiKey = "fedcba9876543210fedcba9876543210";
  sabnzbdApiKey = "testapikey123456789abcdef";
  slskdApiKey = "0123456789abcdef0123456789abcdef";
  mkTrack =
    title:
    pkgs.runCommand "aurral-test-track.flac" { nativeBuildInputs = [ pkgs.ffmpeg-headless ]; } ''
      ffmpeg -f lavfi -i "sine=frequency=440:duration=5" -metadata title="${title}" \
        -metadata artist="Nixflix Test Artist" -metadata album="Nixflix Test Album" $out
    '';
in
pkgs.testers.runNixOSTest {
  name = "aurral-basic-test";

  nodes.machine = {
    imports = [ nixosModules ];

    virtualisation = {
      cores = 4;
      memorySize = 4096;
      diskSize = 4 * 1024;
    };

    nixflix = {
      enable = true;

      jellyfin = {
        enable = true;
        apiKey._secret = pkgs.writeText "jellyfin-apikey" jellyfinApiKey;
        users.jfadmin = {
          password._secret = pkgs.writeText "jellyfin-admin-password" "jellyfinpassword";
          policy.isAdministrator = true;
        };
      };

      navidrome = {
        enable = true;
        users.ndadmin = {
          userName = "ndadmin";
          isAdmin = true;
          password._secret = pkgs.writeText "navidrome-admin-password" navidromePassword;
        };
      };

      prowlarr = {
        enable = true;
        config = {
          hostConfig = {
            username = "admin";
            password._secret = pkgs.writeText "prowlarr-password" "testpassword123";
          };
          apiKey._secret = pkgs.writeText "prowlarr-apikey" prowlarrApiKey;
        };
      };

      usenetClients.sabnzbd = {
        enable = true;
        settings.misc = {
          api_key._secret = pkgs.writeText "sabnzbd-apikey" sabnzbdApiKey;
          nzb_key._secret = pkgs.writeText "sabnzbd-nzbkey" "testnzbkey123456789abcdef";
        };
      };

      slskd = {
        enable = true;
        vpn.enable = false;
        username._secret = pkgs.writeText "slskd-username" "testuser";
        password._secret = pkgs.writeText "slskd-password" "testpassword123";
        apiKey._secret = pkgs.writeText "slskd-apikey" slskdApiKey;
        settings.soulseek = {
          username._secret = pkgs.writeText "soulseek-username" "soulseekuser";
          password._secret = pkgs.writeText "soulseek-password" "soulseekpassword";
        };
      };

      aurral = {
        enable = true;
        apiKey._secret = pkgs.writeText "aurral-apikey" testApiKey;

        settings.users = {
          admin = {
            username = testUsername;
            role = "admin";
            password._secret = pkgs.writeText "aurral-admin-password" testPassword;
          };

          listener = {
            mutable = false;
            password._secret = pkgs.writeText "aurral-listener-password" listenerPassword;
            permissions.accessFlow = true;
            listenbrainz.username = "nixflix-listener";
          };

          unlinked = {
            mutable = false;
            password._secret = pkgs.writeText "aurral-unlinked-password" listenerPassword;
          };
        };
      };
    };
  };

  testScript = ''
    import json

    start_all()

    port = 3001
    machine.wait_for_unit("aurral.service", timeout=180)
    machine.wait_for_open_port(port, timeout=180)
    machine.wait_for_unit("aurral-setup.service", timeout=180)
    machine.wait_for_unit("aurral-users.service", timeout=180)
    machine.wait_for_unit("aurral-prowlarr.service", timeout=180)
    machine.wait_for_unit("aurral-sabnzbd.service", timeout=180)
    machine.wait_for_unit("aurral-slskd.service", timeout=180)

    base_url = f"http://127.0.0.1:{port}"

    print("Checking onboarding is no longer required...")
    bootstrap_json = machine.succeed(f"curl -sf {base_url}/api/health/bootstrap")
    bootstrap = json.loads(bootstrap_json)
    assert bootstrap.get("onboardingRequired") == False, \
        f"Expected onboarding to be complete, got {bootstrap}"

    print("Logging in with the special-character admin password...")
    login_payload = json.dumps({"username": "${testUsername}", "password": "${testPassword}"})
    login_response = machine.succeed(
        f"curl -sf -X POST -H 'Content-Type: application/json' "
        f"-d '{login_payload}' {base_url}/api/auth/login"
    )
    print(f"Login response: {login_response}")

    print("Checking the declarative API key authenticates and is env-managed...")
    api_key_json = machine.succeed(
        f"curl -sf -H 'X-Api-Key: ${testApiKey}' {base_url}/api/auth/api-key"
    )
    api_key = json.loads(api_key_json)
    assert api_key == {"apiKey": "${testApiKey}", "managedByEnv": True}, \
        f"Expected AURRAL_API_KEY to be in use, got {api_key}"

    print("Checking the Prowlarr, SABnzbd and slskd integrations...")
    settings = json.loads(machine.succeed(
        f"curl -sf -H 'X-Api-Key: ${testApiKey}' {base_url}/api/settings"
    ))
    integrations = settings["integrations"]
    prowlarr = integrations["prowlarr"]
    assert prowlarr.get("enabled") is True, f"Unexpected Prowlarr integration: {prowlarr}"
    assert prowlarr.get("url") == "http://127.0.0.1:9696", f"Unexpected Prowlarr url: {prowlarr}"
    assert prowlarr.get("apiKey") == "${prowlarrApiKey}", "Prowlarr API key was not saved"

    sabnzbd = integrations["sabnzbd"]
    assert sabnzbd.get("enabled") is True, f"Unexpected SABnzbd integration: {sabnzbd}"
    assert sabnzbd.get("apiKey") == "${sabnzbdApiKey}", "SABnzbd API key was not saved"
    assert sabnzbd.get("category") == "aurral", f"Unexpected SABnzbd category: {sabnzbd}"

    slskd = integrations["slskd"]
    assert slskd.get("enabled") is True, f"Unexpected slskd integration: {slskd}"
    assert slskd.get("url") == "http://127.0.0.1:5030", f"Unexpected slskd url: {slskd}"
    assert slskd.get("apiKey") == "${slskdApiKey}", "slskd API key was not saved"

    print("Checking Aurral can write the slskd and SABnzbd download folders...")
    bind_paths = machine.succeed("systemctl show aurral.service -p BindPaths")
    for path in ("/data/downloads/slskd/complete", "/data/downloads/usenet/complete"):
        assert path in bind_paths, f"{path} missing from Aurral BindPaths: {bind_paths}"

    print("Checking aurral-users created the declared listener user...")
    def get_listener():
        users = json.loads(machine.succeed(
            f"curl -sf -H 'X-Api-Key: ${testApiKey}' {base_url}/api/users"
        ))
        return next(u for u in users if u["username"] == "listener")

    listener = get_listener()
    assert listener["role"] == "user", f"Unexpected listener role: {listener}"
    assert listener["permissions"]["accessFlow"] is True, f"Unexpected listener permissions: {listener}"
    assert listener["listenHistory"]["listenbrainz"] == "nixflix-listener", f"Unexpected listener ListenBrainz username: {listener}"

    listener_login = json.dumps({"username": "listener", "password": "${listenerPassword}"})
    machine.succeed(
        f"curl -sf -X POST -H 'Content-Type: application/json' "
        f"-d '{listener_login}' {base_url}/api/auth/login"
    )

    print("Checking mutable = false restores the listener's role, permissions and ListenBrainz username...")
    drift = json.dumps({"role": "admin", "permissions": {"accessFlow": False}})
    history_drift = json.dumps({"listenbrainz": "drifted"})
    for user in ("listener", "unlinked"):
        machine.succeed(
            f"curl -sf -X PATCH -u '{user}:${listenerPassword}' -H 'Content-Type: application/json' "
            f"-d '{history_drift}' {base_url}/api/users/me/listening-history"
        )
    machine.succeed(
        f"curl -sf -X PATCH -H 'X-Api-Key: ${testApiKey}' -H 'Content-Type: application/json' "
        f"-d '{drift}' {base_url}/api/users/{listener['id']}"
    )
    assert get_listener()["role"] == "admin", "PATCH did not change the listener"
    machine.succeed("systemctl restart aurral-users.service")
    listener = get_listener()
    assert listener["role"] == "user", f"Listener role was not restored: {listener}"
    assert listener["permissions"]["accessFlow"] is True, f"Listener permissions were not restored: {listener}"
    assert listener["listenHistory"]["listenbrainz"] == "nixflix-listener", f"Listener ListenBrainz username was not restored: {listener}"

    print("Checking mutable = false removes a ListenBrainz username that is not declared...")
    users = json.loads(machine.succeed(f"curl -sf -H 'X-Api-Key: ${testApiKey}' {base_url}/api/users"))
    unlinked = next(u for u in users if u["username"] == "unlinked")
    assert unlinked["listenHistory"]["listenbrainz"] is None, f"Undeclared ListenBrainz username was kept: {unlinked}"

    print("Checking Navidrome and Jellyfin pick up new files in the Aurral library...")
    machine.wait_for_unit("navidrome-libraries.service", timeout=180)
    machine.wait_for_unit("jellyfin-libraries.service", timeout=300)
    album_dir = "/data/media/music/Nixflix Test Artist/Nixflix Test Album"

    def add_track(track, title):
        machine.succeed(
            f"runuser -u aurral -- mkdir -p '{album_dir}' && "
            f"runuser -u aurral -- cp {track} '{album_dir}/{title}.flac'"
        )

    def wait_for_navidrome(query):
        machine.wait_until_succeeds(
            f"curl -sf 'http://127.0.0.1:4533/rest/search3?u=ndadmin&p=${navidromePassword}&v=1.16.1&c=nixflix&f=json&query={query}' "
            "| ${pkgs.jq}/bin/jq -e '.\"subsonic-response\".searchResult3.song | length > 0'",
            timeout=300,
        )

    def wait_for_jellyfin(query):
        machine.wait_until_succeeds(
            "curl -sf -H 'Authorization: MediaBrowser Token=\"${jellyfinApiKey}\"' "
            f"'http://127.0.0.1:8096/Items?searchTerm={query}&IncludeItemTypes=Audio&Recursive=true' "
            "| ${pkgs.jq}/bin/jq -e '.TotalRecordCount > 0'",
            timeout=300,
        )

    # Jellyfin only watches a library once a scan has found files in it, so the
    # first track stands in for that scheduled scan.
    add_track("${mkTrack "Nixflix Seed Track"}", "01 - Nixflix Seed Track")
    machine.succeed(
        "curl -sf -X POST -H 'Authorization: MediaBrowser Token=\"${jellyfinApiKey}\"' "
        "http://127.0.0.1:8096/Library/Refresh"
    )
    wait_for_jellyfin("Nixflix%20Seed%20Track")
    wait_for_navidrome("Nixflix%20Seed%20Track")
    # Jellyfin starts watching when the scan ends, which is after it lists the track
    machine.wait_until_succeeds("journalctl -u jellyfin | grep 'Watching directory /data/media/music'", timeout=300)

    add_track("${mkTrack "Nixflix Scan Probe"}", "02 - Nixflix Scan Probe")
    wait_for_navidrome("Nixflix%20Scan%20Probe")
    wait_for_jellyfin("Nixflix%20Scan%20Probe")

    print("Checking a stale downloadFolderPath outside the confined unit is replaced...")
    data_dir = machine.succeed("systemctl show aurral.service -p WorkingDirectory --value").strip()
    machine.succeed("systemctl stop aurral.service")
    machine.succeed(
        f"runuser -u aurral -- ${pkgs.sqlite}/bin/sqlite3 {data_dir}/aurral.db "
        "\"INSERT OR REPLACE INTO settings (key, value) VALUES ('downloadFolderPath', '/data/downloads/aurral')\""
    )
    machine.succeed("systemctl restart aurral-setup.service")
    settings = json.loads(machine.succeed(
        f"curl -sf -H 'X-Api-Key: ${testApiKey}' {base_url}/api/settings"
    ))
    assert settings["downloadFolderPath"] == "/data/media/music", \
        f"Unexpected download folder: {settings['downloadFolderPath']}"

    print("All Aurral assertions passed!")
  '';
}
