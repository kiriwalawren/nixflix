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
          arrs.sonarr.failedImportMaxStrikes = 5;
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
