{
  system ? builtins.currentSystem,
  pkgs ? import <nixpkgs> { inherit system; },
  nixosModules,
}:
let
  password = "cleanuparrPassword";
  apiKey = "c1ea" + pkgs.lib.fixedWidthString 60 "0" "1";

  arr = name: port: {
    enable = true;
    config = {
      apiKey._secret = pkgs.writeText "${name}-apikey" "${name}11111111111111111111111111";
      hostConfig = {
        inherit port;
        username = "admin";
        password._secret = pkgs.writeText "${name}-password" "${name}Password";
      };
    };
  };

  cleanuparr = {
    enable = true;
    password._secret = pkgs.writeText "cleanuparr-password" password;
    apiKey._secret = pkgs.writeText "cleanuparr-apikey" "${apiKey}\n";
  };

  vm = {
    cores = 4;
    memorySize = 4096;
    diskSize = 4 * 1024;
  };
in
pkgs.testers.runNixOSTest {
  name = "cleanuparr-basic-test";

  nodes = {
    machine = {
      imports = [ nixosModules ];
      virtualisation = vm;
      environment.systemPackages = [ pkgs.jq ];

      environment.etc."cleanuparr-test/login.json".text = builtins.toJSON {
        username = "admin";
        inherit password;
      };

      nixflix = {
        enable = true;

        cleanuparr = cleanuparr // {
          settings.general = {
            dryRun = true;
            log.level = "Debug";
          };
          arrs.sonarr = {
            failedImportMaxStrikes = 5;
            instances.Sonarr.seeker.minCycleTimeDays = 2;
          };

          settings = {
            queueCleaner = {
              enabled = true;
              failedImport = {
                maxStrikes = 4;
                patternMode = "Exclude";
              };
            };
            downloadCleaner.enabled = true;
            malwareBlocker.deleteIfAnyFileBlocked = true;
            blacklistSync.blacklistPath = "https://example.com/blacklist";
            seeker.searchInterval = 10;
          };

          queueRules.stall = {
            Early = {
              maxStrikes = 3;
              minCompletionPercentage = 0;
              maxCompletionPercentage = 50;
            };
            Late = {
              maxStrikes = 6;
              minCompletionPercentage = 51;
              maxCompletionPercentage = 100;
            };
          };

          downloadClients.qBittorrent = {
            deadTorrent = {
              enabled = true;
              maxStrikes = 5;
              categories = [
                "sonarr"
                "radarr"
              ];
            };
            seedingRules = [
              {
                name = "TV";
                categories = [ "sonarr" ];
                maxRatio = 1;
              }
              {
                name = "Movies";
                categories = [ "radarr" ];
                maxRatio = 2;
              }
            ];
          };
        };

        notif = {
          discord = {
            webHookUrl._secret = pkgs.writeText "discord-url" "https://discord.com/api/webhooks/1/token";
            cleanuparr = {
              enable = true;
              onStalledStrike = true;
            };
          };
          gotify = {
            server = "http://127.0.0.1:9";
            appToken = "gotifyToken";
            cleanuparr = {
              enable = true;
              name = "Gotify alerts";
              onDownloadCleaned = true;
            };
          };
        };

        sonarr = arr "sonarr" 8989;
        radarr = arr "radarr" 7878;

        usenetClients.sabnzbd = {
          enable = true;
          settings.misc = {
            api_key._secret = pkgs.writeText "sabnzbd-apikey" "sabnzbd555555555555555555555555555";
            nzb_key._secret = pkgs.writeText "sabnzbd-nzbkey" "sabnzbd666666666666666666666666666";
          };
        };

        torrentClients.qbittorrent = {
          enable = true;
          password._secret = pkgs.writeText "qbittorrent-password" "qbittorrentPassword";
          serverConfig = {
            LegalNotice.Accepted = true;
            Preferences.WebUI.LocalHostAuth = false;
          };
        };
      };
    };

    pg = {
      imports = [ nixosModules ];
      virtualisation = vm;
      environment.systemPackages = [ pkgs.jq ];
      environment.etc."cleanuparr-test/login.json".text = builtins.toJSON {
        username = "admin";
        inherit password;
      };

      nixflix = {
        enable = true;
        postgres.enable = true;
        inherit cleanuparr;
      };
    };
  };

  testScript = { nodes, ... }: ''
    import json

    BASE = "http://127.0.0.1:11011"

    def api(node, method, path, body=None):
        data = f"-H 'Content-Type: application/json' -d '{json.dumps(body)}'" if body is not None else ""
        return node.succeed(
            f"curl -sf -X {method} -H 'X-Api-Key: ${apiKey}' {data} {BASE}{path}"
        )

    def get(node, path):
        return json.loads(api(node, "GET", path))

    def names(items):
        return sorted(item["name"] for item in items)

    start_all()

    with subtest("Cleanuparr is configured"):
        machine.wait_for_unit("cleanuparr-ready.target", timeout=600)
        status = json.loads(machine.succeed(f"curl -sf {BASE}/api/auth/status"))
        assert status["setupCompleted"], status
        machine.succeed(
            f"curl -sf -X POST -H 'Content-Type: application/json' -d @/etc/cleanuparr-test/login.json {BASE}/api/auth/login"
        )

    with subtest("General settings are applied, and undeclared ones get Cleanuparr's default"):
        general = get(machine, "/api/configuration/general")
        assert general["dryRun"] is True, general
        assert general["log"]["level"] == "Debug", general
        assert general["httpTimeout"] == 100, general

    with subtest("Instances default to the Starr apps that Nixflix runs"):
        sonarr = get(machine, "/api/configuration/sonarr")
        assert names(sonarr["instances"]) == ["Sonarr"], sonarr
        assert sonarr["instances"][0]["url"].startswith("http://127.0.0.1:8989"), sonarr
        assert sonarr["failedImportMaxStrikes"] == 5, sonarr
        assert names(get(machine, "/api/configuration/radarr")["instances"]) == ["Radarr"]
        assert get(machine, "/api/configuration/lidarr")["instances"] == []

    with subtest("Download clients default to those in downloadarr"):
        clients = {c["name"]: c for c in get(machine, "/api/configuration/download_client")["clients"]}
        assert sorted(clients) == ["SABnzbd", "qBittorrent"], clients
        assert clients["SABnzbd"]["typeName"] == "Sabnzbd", clients
        assert clients["qBittorrent"]["username"] == "admin", clients

    with subtest("Instances and download clients that are not declared are deleted"):
        api(machine, "POST", "/api/configuration/lidarr/instances", {
            "name": "Manual Lidarr", "url": "http://127.0.0.1:8686", "apiKey": "manual", "version": 3,
        })
        api(machine, "POST", "/api/configuration/download_client", {
            "enabled": True, "name": "Manual Deluge", "typeName": "Deluge",
            "host": "http://127.0.0.1:8112", "password": "manual", "httpAuthType": "Basic",
        })
        machine.succeed("systemctl restart cleanuparr-arrs cleanuparr-download-clients")
        assert get(machine, "/api/configuration/lidarr")["instances"] == []
        assert names(get(machine, "/api/configuration/download_client")["clients"]) == ["SABnzbd", "qBittorrent"]

    with subtest("Job settings are applied"):
        queue = get(machine, "/api/configuration/queue_cleaner")
        assert queue["enabled"] is True and queue["failedImport"]["maxStrikes"] == 4, queue
        cleaner = get(machine, "/api/configuration/download_cleaner")
        assert cleaner["enabled"] is True, cleaner
        malware = get(machine, "/api/configuration/malware_blocker")
        assert malware["deleteIfAnyFileBlocked"] is True, malware
        blacklist = get(machine, "/api/configuration/blacklist_sync")
        assert blacklist["blacklistPath"] == "https://example.com/blacklist", blacklist
        seeker = get(machine, "/api/configuration/seeker")
        assert seeker["searchInterval"] == 10, seeker
        days = {i["instanceName"]: i["minCycleTimeDays"] for i in seeker["instances"]}
        assert days == {"Sonarr": 2, "Radarr": 7}, days

    with subtest("Queue rules are applied, also when their ranges swap"):
        rules = {r["name"]: r for r in get(machine, "/api/queue-rules/stall")}
        assert sorted(rules) == ["Early", "Late"] and all(r["enabled"] for r in rules.values()), rules
        swapped = [("Early", 51, 100), ("Late", 0, 50)]
        for enabled in [False, True]:
            for name, low, high in swapped:
                api(machine, "PUT", f"/api/queue-rules/stall/{rules[name]['id']}", dict(
                    rules[name], enabled=enabled, minCompletionPercentage=low, maxCompletionPercentage=high,
                ))
        api(machine, "POST", "/api/queue-rules/stall", {"name": "Manual", "enabled": False, "maxStrikes": 3, "maxCompletionPercentage": 100})
        machine.succeed("systemctl restart cleanuparr-queue-cleaner")
        rules = {r["name"]: r for r in get(machine, "/api/queue-rules/stall")}
        assert sorted(rules) == ["Early", "Late"], rules
        assert rules["Early"]["maxCompletionPercentage"] == 50 and rules["Late"]["minCompletionPercentage"] == 51, rules
        assert all(r["enabled"] for r in rules.values()), rules

    with subtest("Seeding rules are applied in order, and undeclared ones are deleted"):
        qbit = next(c["id"] for c in get(machine, "/api/configuration/download_client")["clients"] if c["name"] == "qBittorrent")
        assert get(machine, f"/api/dead-torrent-config/{qbit}")["maxStrikes"] == 5
        api(machine, "POST", f"/api/seeding-rules/{qbit}", {"name": "Manual", "categories": ["manual"], "maxRatio": 3})
        machine.succeed("mkdir -p /data/downloads/orphaned")
        api(machine, "PUT", f"/api/orphaned-files-config/{qbit}", {
            "enabled": True, "scanDirectories": ["/data/downloads"], "orphanedDirectory": "/data/downloads/orphaned",
        })
        machine.succeed("systemctl restart cleanuparr-download-cleaner")
        orphaned = next(
            c["orphanedFilesConfig"] for c in get(machine, "/api/configuration/download_cleaner")["clients"] if c["downloadClientId"] == qbit
        )
        assert orphaned["enabled"] is False and orphaned["orphanedDirectory"] == "/data/downloads/orphaned", orphaned
        seeding = sorted(get(machine, f"/api/seeding-rules/{qbit}"), key=lambda r: r["priority"])
        assert [r["name"] for r in seeding] == ["TV", "Movies"], seeding

    with subtest("Notification providers come from nixflix.notif, and undeclared ones are deleted"):
        providers = {p["name"]: p for p in get(machine, "/api/configuration/notification_providers")["providers"]}
        assert sorted(providers) == ["Discord", "Gotify alerts"], providers
        discord = providers["Discord"]
        assert discord["type"] == "Discord" and discord["configuration"]["username"] == "Cleanuparr", discord
        assert discord["events"]["onStalledStrike"] is True and discord["events"]["onSlowStrike"] is False, discord
        assert providers["Gotify alerts"]["events"]["onDownloadCleaned"] is True, providers
        api(machine, "POST", "/api/configuration/notification_providers/Gotify", {
            "name": "Manual", "serverUrl": "http://127.0.0.1:9", "applicationToken": "manual",
        })
        machine.succeed("systemctl restart cleanuparr-notifications")
        assert names(get(machine, "/api/configuration/notification_providers")["providers"]) == ["Discord", "Gotify alerts"]

    with subtest("Restarting Cleanuparr keeps its account and applies the settings again"):
        api(machine, "PUT", "/api/configuration/general", {"dryRun": False})
        machine.succeed("systemctl restart cleanuparr")
        machine.wait_for_unit("cleanuparr-ready.target", timeout=300)
        assert get(machine, "/api/configuration/general")["dryRun"] is True

    with subtest("Cleanuparr runs on Nixflix's PostgreSQL"):
        pg.wait_for_unit("cleanuparr-ready.target", timeout=600)
        pg.succeed("runuser -u postgres -- psql -d cleanuparr -tAc 'SELECT 1' | grep -qx 1")
        assert json.loads(pg.succeed(f"curl -sf {BASE}/api/auth/status"))["setupCompleted"]
        pg.fail("ls ${nodes.pg.nixflix.cleanuparr.dataDir}/*.db")
  '';
}
