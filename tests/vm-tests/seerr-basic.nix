{
  system ? builtins.currentSystem,
  pkgs ? import <nixpkgs> { inherit system; },
  nixosModules,
}:
pkgs.testers.runNixOSTest {
  name = "jellyfin-users";

  nodes.machine = { lib, ... }: {
    imports = [ nixosModules ];

    # Seerr tests a metadata provider over the internet before it saves it
    networking.useDHCP = true;

    virtualisation = {
      cores = 4;
      memorySize = 4096;
      diskSize = 3 * 1024;
    };

    nixflix = {
      enable = true;

      recyclarr.enable = false;

      sonarr = {
        enable = true;
        mediaDirs = [ "/media/tv" ];
        config = {
          hostConfig = {
            username = "admin";
            password._secret = pkgs.writeText "sonarr-password" "testpass";
          };
          apiKey._secret = pkgs.writeText "sonarr-apikey" "sonarr222222222222222222222222222";
        };
      };

      sonarr-anime = {
        enable = true;
        user = "sonarr-anime";
        mediaDirs = [ "/media/anime" ];
        config = {
          hostConfig = {
            username = "admin";
            password._secret = pkgs.writeText "sonarr-anime-password" "testpass";
          };
          apiKey._secret = pkgs.writeText "sonarr-anime-apikey" "sonarr222222222222222222222222222";
        };
      };

      radarr = {
        enable = true;
        mediaDirs = [ "/media/movies" ];
        config = {
          hostConfig = {
            username = "admin";
            password._secret = pkgs.writeText "radarr-password" "testpass";
          };
          apiKey._secret = pkgs.writeText "radarr-apikey" "radarr333333333333333333333333333";
        };
      };

      jellyfin = {
        enable = true;

        apiKey._secret = pkgs.writeText "jellyfin-apikey" "jellyfinApiKey1111111111111111111";

        users = {
          admin = {
            password._secret = pkgs.writeText "kiri_password" "321password";
            policy.isAdministrator = true;
          };
          bob = {
            password._secret = pkgs.writeText "bob_password" "bobpassword";
            policy.isAdministrator = true;
          };
          carol = {
            password._secret = pkgs.writeText "carol_password" "carolpassword";
          };
        };

        # Disable AniDB to keep test pure
        plugins.AniDB.enable = false;
        libraries.Anime.typeOptions = lib.mkForce [ ];
      };

      seerr = {
        enable = true;
        apiKey._secret = pkgs.writeText "seerr-apikey" "seerr555555555555555555";
        settings.users.syncJellyfinAdmins = true;
        settings.metadata = {
          tv = "tvdb";
          anime = "tvdb";
        };
        settings.overrideRules = [
          {
            service = "Radarr";
            keywords = [ "anime" ];
            genres = [ "Animation" ];
            languages = [ "ja" ];
            qualityProfile = "[Anime] Remux-1080p";
            rootFolder = "/media/movies";
          }
          {
            service = "Sonarr";
            genres = [ "Animation" ];
            qualityProfile = "Missing";
          }
        ];
        settings.network = {
          trustProxy = true;
          apiRequestTimeout = 20000;
          proxy = {
            user._secret = pkgs.writeText "seerr-proxy-user" "proxyuser";
            password._secret = pkgs.writeText "seerr-proxy-password" "proxypass";
          };
        };
      };

      notif.discord = {
        webHookUrl = "https://discord.example/api/webhooks/1/nixflix";
        seerr = {
          enable = true;
          onIssueComment = false;
        };
      };
    };

    systemd.services.jellyfin.serviceConfig.TimeoutStartSec = lib.mkForce 300;

    # Started manually in testScript to reproduce https://github.com/kiriwalawren/nixflix/issues/265.
    systemd.services.seerr-setup.wantedBy = lib.mkForce [ ];
    systemd.targets.seerr-api-ready.wantedBy = lib.mkForce [ ];
    systemd.targets.seerr-ready.wantedBy = lib.mkForce [ ];
    systemd.services.seerr-users.wantedBy = lib.mkForce [ ];
    systemd.services.seerr-jellyfin.wantedBy = lib.mkForce [ ];
    systemd.services.seerr-libraries.wantedBy = lib.mkForce [ ];
    systemd.services.seerr-radarr.wantedBy = lib.mkForce [ ];
    systemd.services.seerr-sonarr.wantedBy = lib.mkForce [ ];
    systemd.services.seerr-notifications.wantedBy = lib.mkForce [ ];
    systemd.services.seerr-metadata.wantedBy = lib.mkForce [ ];
    systemd.services.seerr-overriderules.wantedBy = lib.mkForce [ ];
    systemd.services.seerr-admins.wantedBy = lib.mkForce [ ];
    systemd.timers.seerr-admins.wantedBy = lib.mkForce [ ];
  };

  testScript = ''
    start_all()

    port = 5055
    machine.wait_for_unit("jellyfin.service", timeout=300)
    machine.wait_for_unit("jellyfin-api-key.service", timeout=300)
    machine.wait_for_unit("jellyfin-setup-wizard.service", timeout=180)
    machine.wait_for_unit("jellyfin-system.service", timeout=180)
    machine.wait_for_unit("jellyfin-plugins.service", timeout=360)
    machine.wait_for_unit("jellyfin-libraries.service", timeout=300)
    machine.wait_for_unit("seerr.service", timeout=300)
    machine.wait_for_open_port(port, timeout=300)

    cookie_file = "/run/seerr/auth-cookie"
    base_url = f'http://127.0.0.1:{port}/api/v1'

    import json

    # Regression test for #265: simulate a previous run that persisted the
    # Jellyfin hostname in Seerr before failing on a later step.
    preseed_payload = json.dumps({
        "username": "admin",
        "password": "321password",
        "hostname": "127.0.0.1",
        "port": 8096,
        "useSsl": False,
        "urlBase": "",
        "email": "admin",
        "serverType": 2,
    })
    machine.succeed(
        f"curl -sf -X POST -H 'Content-Type: application/json' -d '{preseed_payload}' "
        f"{base_url}/auth/jellyfin"
    )

    # seerr-setup must recover from "Jellyfin hostname already configured"
    # instead of failing permanently, as it used to.
    machine.succeed("systemctl start seerr-setup.service")
    machine.wait_for_unit("seerr-setup.service", timeout=300)

    def seerr_pid():
        return machine.succeed("systemctl show -P MainPID seerr.service").strip()

    def started_at(unit):
        return int(machine.succeed(f"systemctl show -P ExecMainStartTimestampMonotonic {unit}"))

    def network_settings():
        return json.loads(machine.succeed(f"curl -sf -b {cookie_file} {base_url}/settings/network"))

    def assert_network_settings():
        network = network_settings()
        assert network["trustProxy"] == True, f"Expected trustProxy True, got {network}"
        assert network["apiRequestTimeout"] == 20000, f"Expected apiRequestTimeout 20000, got {network}"
        assert network["proxy"]["user"] == "proxyuser", f"Expected the proxy user from its file, got {network}"
        assert network["proxy"]["password"] == "proxypass", f"Expected the proxy password from its file, got {network}"
        assert network["proxy"]["enabled"] == False, f"Expected proxy disabled, got {network}"
        status = json.loads(machine.succeed(f"curl -sf {base_url}/status"))
        assert status["restartRequired"] == False, f"Expected network settings applied, got {status}"

    # Pulls in seerr-api-ready.target, so network settings are applied and Seerr restarted first
    initial_pid = seerr_pid()
    machine.succeed("systemctl start seerr-users.service")
    machine.wait_for_unit("seerr-users.service", timeout=300)
    machine.wait_for_unit("seerr-api-ready.target", timeout=60)
    assert seerr_pid() != initial_pid, "Expected Seerr to restart for its network settings"
    assert started_at("seerr-users.service") > started_at("seerr.service"), "User settings were written before Seerr restarted"
    assert_network_settings()

    # trustProxy: Seerr sees the client IP from the proxy, so fail2ban can act on it
    machine.succeed(
        "curl -s -X POST -H 'Content-Type: application/json' -H 'X-Forwarded-For: 203.0.113.7' "
        f"-d '{{\"email\": \"nobody@example.com\", \"password\": \"wrongpassword\"}}' {base_url}/auth/local"
    )
    machine.wait_until_succeeds("journalctl -u seerr.service | grep -F 203.0.113.7", timeout=30)

    # Being stopped by its own Seerr restart is not reported as a failure
    machine.fail("journalctl -u seerr-network.service | grep -F 'Failed with result'")

    # Unchanged settings do not restart Seerr
    configured_pid = seerr_pid()
    machine.succeed("systemctl restart seerr-network.service")
    assert seerr_pid() == configured_pid, "Seerr restarted although its network settings were unchanged"

    # Settings changed in the UI are restored, and clients only run after the restart
    machine.succeed(
        f"curl -sf -b {cookie_file} -X POST -H 'Content-Type: application/json' -d '{{\"trustProxy\": false}}' {base_url}/settings/network"
    )
    machine.succeed("systemctl restart seerr-network.service")
    machine.succeed("systemctl start seerr-users.service")
    assert seerr_pid() != configured_pid, "Expected Seerr to restart for its changed network settings"
    assert started_at("seerr-users.service") > started_at("seerr.service"), "User settings were written before Seerr restarted"
    assert_network_settings()

    machine.succeed("systemctl start seerr-jellyfin.service")
    machine.wait_for_unit("seerr-jellyfin.service", timeout=300)
    machine.succeed("systemctl start seerr-libraries.service")
    machine.wait_for_unit("seerr-libraries.service", timeout=300)
    radarr_api = "curl -sf -H 'X-Api-Key: radarr333333333333333333333333333' http://127.0.0.1:7878/api/v3/qualityprofile"
    machine.wait_for_unit("radarr-ready.target", timeout=300)
    first_profile = json.loads(machine.succeed(radarr_api))[0]
    first_profile["name"] = "[Anime] Remux-1080p"
    machine.succeed(f"{radarr_api}/{first_profile['id']} -X PUT -H 'Content-Type: application/json' -d '{json.dumps(first_profile)}'")

    machine.succeed("systemctl start seerr-radarr.service")
    machine.wait_for_unit("seerr-radarr.service", timeout=300)
    sonarr_api = "curl -sf -H 'X-Api-Key: sonarr222222222222222222222222222' http://127.0.0.1:8989/api/v3/qualityprofile"
    machine.wait_for_unit("sonarr-ready.target", timeout=300)
    anime_profile = json.loads(machine.succeed(f"{sonarr_api}/1"))
    del anime_profile["id"]
    anime_profile["name"] = "[Anime] Remux-1080p"
    machine.succeed(f"{sonarr_api} -X POST -H 'Content-Type: application/json' -d '{json.dumps(anime_profile)}'")
    sonarr_profiles = {p["name"]: p["id"] for p in json.loads(machine.succeed(sonarr_api))}

    machine.succeed("systemctl start seerr-sonarr.service")
    machine.wait_for_unit("seerr-sonarr.service", timeout=300)

    def override_rules():
        return json.loads(machine.succeed(f"curl -sf -b {cookie_file} {base_url}/overrideRule"))

    def override_rules_log(text):
        return int(machine.succeed(f"journalctl -u seerr-overriderules.service | grep -cF '{text}' || true"))

    seerr_radarr_id = json.loads(machine.succeed(f"curl -sf -b {cookie_file} {base_url}/settings/radarr"))[0]["id"]

    # A rule made in the UI is deleted, the declared Radarr rule is created, and the Sonarr rule with a
    # missing profile is skipped
    ui_rule = json.dumps({"radarrServiceId": seerr_radarr_id, "genre": "16", "profileId": first_profile["id"]})
    machine.succeed(f"curl -sf -b {cookie_file} -X POST -H 'Content-Type: application/json' -d '{ui_rule}' {base_url}/overrideRule")
    machine.succeed("systemctl start seerr-overriderules.service")
    rules = override_rules()
    assert len(rules) == 1, f"Expected only the declared rule, got {rules}"
    rule = rules[0]
    assert rule["radarrServiceId"] == seerr_radarr_id, f"Expected the rule on Radarr, got {rule}"
    assert rule["keywords"] == "210024", f"Expected the ID of the anime keyword, got {rule}"
    assert rule["genre"] == "16", f"Expected the ID of the Animation genre, got {rule}"
    assert rule["language"] == "ja", f"Expected the declared language, got {rule}"
    assert rule["profileId"] == first_profile["id"], f"Expected the anime profile, got {rule}"
    assert rule["rootFolder"] == "/media/movies", f"Expected the declared root folder, got {rule}"
    assert override_rules_log("skipping override rule 2 (for Sonarr), its quality profile Missing does not exist") == 1

    # Declared rules that Seerr already has are kept
    machine.succeed("systemctl restart seerr-overriderules.service")
    assert override_rules()[0]["id"] == rule["id"], "The unchanged rule was created again"
    assert override_rules_log("Override rules are already up to date") == 1

    def seerr_user(name):
        users = json.loads(machine.succeed(f"curl -sf -b {cookie_file} '{base_url}/user?take=100'"))["results"]
        return next((u for u in users if u.get("jellyfinUsername") == name), None)

    def admins_log(text):
        return int(machine.succeed(f"journalctl -u seerr-admins.service | grep -cF '{text}' || true"))

    seerr_admin = 2

    # Jellyfin administrators are imported and become Seerr admins, other Jellyfin users are not imported
    machine.succeed("systemctl start seerr-admins.service")
    bob = seerr_user("bob")
    assert bob is not None, "Expected the Jellyfin administrator bob to be imported"
    assert bob["permissions"] & seerr_admin, f"Expected bob to be a Seerr admin, got {bob}"
    assert seerr_user("carol") is None, "Expected carol, who is no Jellyfin administrator, not to be imported"
    assert seerr_user("admin")["id"] == 1, "Expected the owner to stay user 1"

    # Nothing changed, so nothing is written
    machine.succeed("systemctl start seerr-admins.service")
    assert admins_log("Seerr admins are already up to date") == 1

    # A Seerr admin who is no longer a Jellyfin administrator falls back to the default permissions
    jellyfin_users = json.loads(machine.succeed(f"curl -sf -b {cookie_file} {base_url}/settings/jellyfin/users"))
    carol_jellyfin_id = next(u["id"] for u in jellyfin_users if u["username"] == "carol")
    import_payload = json.dumps({"jellyfinUserIds": [carol_jellyfin_id]})
    machine.succeed(
        f"curl -sf -b {cookie_file} -X POST -H 'Content-Type: application/json' -d '{import_payload}' {base_url}/user/import-from-jellyfin"
    )
    carol = seerr_user("carol")
    machine.succeed(
        f"curl -sf -b {cookie_file} -X POST -H 'Content-Type: application/json' -d '{{\"permissions\": {seerr_admin}}}' {base_url}/user/{carol['id']}/settings/permissions"
    )
    machine.succeed("systemctl start seerr-admins.service")
    assert seerr_user("carol")["permissions"] == 32, f"Expected carol back on the default permissions, got {seerr_user('carol')}"
    assert seerr_user("bob")["permissions"] & seerr_admin, "Expected bob to stay a Seerr admin"

    def metadata():
        return json.loads(machine.succeed(f"curl -sf -b {cookie_file} {base_url}/settings/metadatas"))

    def metadata_log(text):
        return int(machine.succeed(f"journalctl -u seerr-metadata.service | grep -cF '{text}' || true"))

    machine.succeed("systemctl start seerr-metadata.service")
    machine.wait_for_unit("seerr-metadata.service", timeout=300)
    assert metadata() == {"tv": "tvdb", "anime": "tvdb"}, f"Expected the declared providers, got {metadata()}"
    assert metadata_log("Metadata providers configured") == 1

    # Declared providers that Seerr already has are not sent again
    machine.succeed("systemctl restart seerr-metadata.service")
    assert metadata_log("Metadata providers configured") == 1, "Unchanged providers were sent again"
    assert metadata_log("Metadata providers are already up to date") == 1

    # Providers changed in the UI are restored
    machine.succeed(
        f"curl -sf -b {cookie_file} -X PUT -H 'Content-Type: application/json' "
        f"-d '{{\"tv\": \"tmdb\", \"anime\": \"tmdb\"}}' {base_url}/settings/metadatas"
    )
    assert metadata() == {"tv": "tmdb", "anime": "tmdb"}
    machine.succeed("systemctl restart seerr-metadata.service")
    assert metadata() == {"tv": "tvdb", "anime": "tvdb"}, f"Expected the declared providers back, got {metadata()}"
    assert metadata_log("Metadata providers configured") == 2

    # Test API connectivity
    machine.succeed(f'curl -f -b {cookie_file} -H "Content-Type: application/json" {base_url}/settings/main')

    # Validate Radarr configuration
    radarr_json = machine.succeed(f'curl -f -b {cookie_file} -H "Content-Type: application/json" {base_url}/settings/radarr')
    radarr_instances = json.loads(radarr_json)

    assert len(radarr_instances) == 1, f"Expected 1 Radarr instance, found {len(radarr_instances)}"

    radarr = radarr_instances[0]
    assert radarr['name'] == 'Radarr', f"Expected name 'Radarr', got {radarr.get('name')}"
    assert radarr['hostname'] == '127.0.0.1', f"Expected hostname '127.0.0.1', got {radarr.get('hostname')}"
    assert radarr['port'] == 7878, f"Expected port 7878, got {radarr.get('port')}"
    assert radarr['useSsl'] == False, f"Expected useSsl False, got {radarr.get('useSsl')}"
    assert radarr['baseUrl'] == "", f"Expected baseUrl empty, got {radarr.get('baseUrl')}"
    assert radarr['is4k'] == False, f"Expected is4k False, got {radarr.get('is4k')}"
    assert radarr['isDefault'] == True, f"Expected isDefault True, got {radarr.get('isDefault')}"
    assert radarr['syncEnabled'] == False, f"Expected syncEnabled False, got {radarr.get('syncEnabled')}"
    assert radarr['preventSearch'] == False, f"Expected preventSearch False, got {radarr.get('preventSearch')}"
    assert radarr['activeDirectory'] == '/media/movies', f"Expected activeDirectory '/media/movies', got {radarr.get('activeDirectory')}"
    assert "anime" not in radarr['activeProfileName'].lower(), f"Expected a profile without anime in its name for movies, got {radarr.get('activeProfileName')}"
    assert radarr['minimumAvailability'] in ['announced', 'inCinemas', 'released'], f"Expected valid minimumAvailability, got {radarr.get('minimumAvailability')}"

    # Validate Sonarr configuration
    sonarr_json = machine.succeed(f'curl -f -b {cookie_file} -H "Content-Type: application/json" {base_url}/settings/sonarr')
    sonarr_instances = json.loads(sonarr_json)

    assert len(sonarr_instances) == 2, f"Expected 2 Sonarr instances, found {len(sonarr_instances)}"

    # Find Sonarr instance
    sonarr_main = [s for s in sonarr_instances if s['name'] == 'Sonarr']
    assert len(sonarr_main) == 1, f"Expected 1 'Sonarr' instance, found {len(sonarr_main)}"
    sonarr = sonarr_main[0]

    assert sonarr['hostname'] == '127.0.0.1', f"Expected hostname '127.0.0.1', got {sonarr.get('hostname')}"
    assert sonarr['port'] == 8989, f"Expected port 8989, got {sonarr.get('port')}"
    assert sonarr['useSsl'] == False, f"Expected useSsl False, got {sonarr.get('useSsl')}"
    assert sonarr['baseUrl'] == "", f"Expected baseUrl empty, got {sonarr.get('baseUrl')}"
    assert sonarr['is4k'] == False, f"Expected is4k False, got {sonarr.get('is4k')}"
    assert sonarr['isDefault'] == True, f"Expected isDefault True, got {sonarr.get('isDefault')}"
    assert sonarr['enableSeasonFolders'] == True, f"Expected enableSeasonFolders True, got {sonarr.get('enableSeasonFolders')}"
    assert sonarr['syncEnabled'] == False, f"Expected syncEnabled False, got {sonarr.get('syncEnabled')}"
    assert sonarr['preventSearch'] == False, f"Expected preventSearch False, got {sonarr.get('preventSearch')}"
    assert sonarr['activeDirectory'] == '/media/tv', f"Expected activeDirectory '/media/tv', got {sonarr.get('activeDirectory')}"
    assert sonarr['activeAnimeProfileId'] == sonarr_profiles["[Anime] Remux-1080p"], f"Expected the anime profile for anime, got {sonarr.get('activeAnimeProfileName')}"
    assert "anime" not in sonarr['activeProfileName'].lower(), f"Expected a profile without anime in its name for TV, got {sonarr.get('activeProfileName')}"

    # Find Sonarr Anime instance
    sonarr_anime = [s for s in sonarr_instances if s['name'] == 'Sonarr Anime']
    assert len(sonarr_anime) == 1, f"Expected 1 'Sonarr Anime' instance, found {len(sonarr_anime)}"
    anime = sonarr_anime[0]

    assert anime['hostname'] == '127.0.0.1', f"Expected hostname '127.0.0.1', got {anime.get('hostname')}"
    assert anime['port'] == 8990, f"Expected port 8990 for anime instance, got {anime.get('port')}"
    assert anime['useSsl'] == False, f"Expected useSsl False, got {anime.get('useSsl')}"
    assert anime['baseUrl'] == "", f"Expected baseUrl empty, got {anime.get('baseUrl')}"
    assert anime['is4k'] == False, f"Expected is4k False, got {anime.get('is4k')}"
    assert anime['isDefault'] == False, f"Expected isDefault False, got {anime.get('isDefault')}"
    assert anime['enableSeasonFolders'] == True, f"Expected enableSeasonFolders True, got {anime.get('enableSeasonFolders')}"
    assert anime['syncEnabled'] == False, f"Expected syncEnabled False, got {anime.get('syncEnabled')}"
    assert anime['preventSearch'] == False, f"Expected preventSearch False, got {anime.get('preventSearch')}"
    assert anime['activeDirectory'] == '/media/anime', f"Expected activeDirectory '/media/anime', got {anime.get('activeDirectory')}"

    # Notif: a UI-made Slack agent is disabled, and Discord is configured from nixflix.notif.discord
    slack_payload = json.dumps({"enabled": True, "embedPoster": True, "types": 2, "options": {"webhookUrl": "https://slack.example/ui", "locale": "en"}})
    machine.succeed(f"curl -sf -b {cookie_file} -X POST -H 'Content-Type: application/json' -d '{slack_payload}' {base_url}/settings/notifications/slack")

    machine.succeed("systemctl start seerr-notifications.service")

    discord = json.loads(machine.succeed(f"curl -sf -b {cookie_file} {base_url}/settings/notifications/discord"))
    assert discord["enabled"] == True, f"Expected discord enabled, got {discord}"
    assert discord["types"] == 7646, f"Expected discord types 7646, got {discord.get('types')}"
    assert discord["options"]["webhookUrl"] == "https://discord.example/api/webhooks/1/nixflix", f"Unexpected discord options {discord['options']}"
    assert discord["options"]["botUsername"] == "Seerr", f"Expected botUsername Seerr, got {discord['options']}"

    slack = json.loads(machine.succeed(f"curl -sf -b {cookie_file} {base_url}/settings/notifications/slack"))
    assert slack["enabled"] == False, f"Expected slack disabled, got {slack}"
    assert slack["options"]["webhookUrl"] == "https://slack.example/ui", f"Expected slack settings kept, got {slack}"

    # Everything nixflix configures in Seerr succeeded
    machine.succeed("systemctl start seerr-ready.target")
    machine.succeed("systemctl is-active seerr-ready.target")
  '';
}
