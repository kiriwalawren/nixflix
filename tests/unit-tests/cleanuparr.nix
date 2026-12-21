{
  pkgs,
  lib,
  evalConfig,
  check,
  ...
}:
let
  eval =
    nixflix:
    (evalConfig [
      {
        nixflix = {
          enable = true;
          cleanuparr = {
            enable = true;
            password._secret = "/run/secrets/cleanuparr";
            apiKey._secret = "/run/secrets/cleanuparr-key";
          }
          // nixflix.cleanuparr or { };
        }
        // removeAttrs nixflix [ "cleanuparr" ];
      }
    ]).config;

  arr = port: {
    enable = true;
    config = {
      apiKey._secret = "/run/secrets/arr-${toString port}";
      hostConfig.port = port;
    };
  };
in
{
  cleanuparr-bind-address =
    let
      bindsTo =
        extra:
        let
          cfg = eval { cleanuparr = extra; };
        in
        {
          host = cfg.systemd.services.cleanuparr.environment.BIND_ADDRESS;
          inherit (cfg.nixflix.cleanuparr) connectionAddress;
        };
      default = bindsTo { };
      lan = bindsTo { bindAddress = "192.168.1.10"; };
      firewall = bindsTo { openFirewall = true; };
    in
    pkgs.runCommand "unit-test-cleanuparr-bind-address" { } ''
      ${check "default BIND_ADDRESS is 127.0.0.1" (default.host == "127.0.0.1")}
      ${check "LAN IP is the connectionAddress" (lan.connectionAddress == "192.168.1.10")}
      ${check "openFirewall listens on 0.0.0.0" (firewall.host == "0.0.0.0")}
      ${check "openFirewall connects via 127.0.0.1" (firewall.connectionAddress == "127.0.0.1")}
      echo 'PASS: cleanuparr-bind-address' > $out
    '';

  cleanuparr-api-key =
    let
      fromFile = (eval { }).systemd.services.cleanuparr;
      plain = (eval { cleanuparr.apiKey = lib.fixedWidthString 64 "0" "a"; }).systemd.services.cleanuparr;
      versionAssertions =
        version:
        lib.filter (a: !a.assertion && lib.hasInfix "needs Cleanuparr 2.11.4" a.message)
          (eval {
            cleanuparr.package = pkgs.hello // {
              inherit version;
            };
          }).assertions;
    in
    pkgs.runCommand "unit-test-cleanuparr-api-key" { } ''
      ${check "a key file is passed as a credential" (
        fromFile.serviceConfig.LoadCredential == "apiKey:/run/secrets/cleanuparr-key"
      )}
      ${check "Cleanuparr reads the key from the credential" (
        fromFile.environment.CLEANUPARR_API_KEY == "/run/credentials/cleanuparr.service/apiKey"
      )}
      ${check "a plain key is passed as it is" (
        plain.environment.CLEANUPARR_API_KEY == lib.fixedWidthString 64 "0" "a"
      )}
      ${check "2.11.3 is rejected, because it cannot set the key" (
        lib.length (versionAssertions "2.11.3") == 1
      )}
      ${check "2.11.4 is accepted" (versionAssertions "2.11.4" == [ ])}
      echo 'PASS: cleanuparr-api-key' > $out
    '';

  cleanuparr-default-arrs =
    let
      cfg = eval {
        sonarr = arr 8989;
        sonarr-anime = arr 8990;
        radarr = arr 7878;
      };
      inherit (cfg.nixflix.cleanuparr) arrs;
    in
    pkgs.runCommand "unit-test-cleanuparr-default-arrs" { } ''
      ${check "Sonarr and Sonarr Anime are Sonarr instances" (
        lib.attrNames arrs.sonarr.instances == [
          "Sonarr"
          "Sonarr Anime"
        ]
      )}
      ${check "Sonarr Anime connects to its own port" (
        arrs.sonarr.instances."Sonarr Anime".url == "http://127.0.0.1:8990"
      )}
      ${check "an instance uses the API key of its app" (
        arrs.radarr.instances.Radarr.apiKey._secret == "/run/secrets/arr-7878"
      )}
      ${check "an instance uses the version Cleanuparr offers" (
        arrs.sonarr.instances.Sonarr.version == 4
      )}
      ${check "Lidarr has no instance when it is off" (arrs.lidarr.instances == { })}
      echo 'PASS: cleanuparr-default-arrs' > $out
    '';

  cleanuparr-default-download-clients =
    let
      clients =
        (eval {
          usenetClients.sabnzbd = {
            enable = true;
            settings.misc.api_key._secret = "/run/secrets/sabnzbd";
          };
          torrentClients.qbittorrent = {
            enable = true;
            password._secret = "/run/secrets/qbittorrent";
          };
        }).nixflix.cleanuparr.downloadClients;
    in
    pkgs.runCommand "unit-test-cleanuparr-default-download-clients" { } ''
      ${check "SABnzbd and qBittorrent are named as in downloadarr" (
        lib.attrNames clients == [
          "SABnzbd"
          "qBittorrent"
        ]
      )}
      ${check "SABnzbd is a Sabnzbd client" (clients.SABnzbd.type == "Sabnzbd")}
      ${check "SABnzbd uses its API key" (clients.SABnzbd.apiKey._secret == "/run/secrets/sabnzbd")}
      ${check "qBittorrent uses its password" (
        clients.qBittorrent.password._secret == "/run/secrets/qbittorrent"
      )}
      ${check "an empty urlBase is not sent" (clients.SABnzbd.urlBase == null)}
      echo 'PASS: cleanuparr-default-download-clients' > $out
    '';

  cleanuparr-postgres =
    let
      local = (eval { postgres.enable = true; }).systemd.services.cleanuparr;
      external =
        (eval {
          postgres = {
            enable = true;
            host = "192.168.1.20";
          };
          cleanuparr.postgres.password._secret = "/run/secrets/db";
        }).systemd.services;
    in
    pkgs.runCommand "unit-test-cleanuparr-postgres" { } ''
      ${check "local database uses the socket" (local.environment.POSTGRES_HOST == "/run/postgresql")}
      ${check "local database waits for PostgreSQL" (lib.elem "postgresql-ready.target" local.requires)}
      ${check "external database uses its host" (
        external.cleanuparr.environment.POSTGRES_HOST == "192.168.1.20"
      )}
      ${check "external password is not in the environment" (
        !(external.cleanuparr.environment ? POSTGRES_PASS)
      )}
      ${check "external password comes from the env file" (
        external.cleanuparr.serviceConfig.EnvironmentFile == "/run/cleanuparr/env"
      )}
      echo 'PASS: cleanuparr-postgres' > $out
    '';

  cleanuparr-failed-import-strikes =
    let
      strikes =
        n:
        (builtins.tryEval
          (eval { cleanuparr.arrs.sonarr.failedImportMaxStrikes = n; })
          .nixflix.cleanuparr.arrs.sonarr.failedImportMaxStrikes
        ).success;
    in
    pkgs.runCommand "unit-test-cleanuparr-failed-import-strikes" { } ''
      ${check "-1 is allowed" (strikes (-1))}
      ${check "0 is allowed" (strikes 0)}
      ${check "3 is allowed" (strikes 3)}
      ${check "2 is rejected, as Cleanuparr does" (!strikes 2)}
      ${check "-2 is rejected" (!strikes (-2))}
      echo 'PASS: cleanuparr-failed-import-strikes' > $out
    '';

  cleanuparr-defaults-merge =
    let
      cleanuparr =
        (eval {
          sonarr = arr 8989;
          usenetClients.sabnzbd = {
            enable = true;
            settings.misc.api_key._secret = "/run/secrets/sabnzbd";
          };
          cleanuparr = {
            arrs.sonarr.instances.Sonarr.enable = false;
            downloadClients.SABnzbd.externalUrl = "https://sabnzbd.example.com";
          };
        }).nixflix.cleanuparr;
      forced =
        (eval {
          sonarr = arr 8989;
          cleanuparr.arrs.sonarr.instances = lib.mkForce { };
        }).nixflix.cleanuparr.arrs.sonarr.instances;
    in
    pkgs.runCommand "unit-test-cleanuparr-defaults-merge" { } ''
      ${check "a setting of a default instance keeps its URL" (
        cleanuparr.arrs.sonarr.instances.Sonarr.url == "http://127.0.0.1:8989"
      )}
      ${check "the setting is applied" (!cleanuparr.arrs.sonarr.instances.Sonarr.enable)}
      ${check "a setting of a default client keeps its API key" (
        cleanuparr.downloadClients.SABnzbd.apiKey._secret == "/run/secrets/sabnzbd"
      )}
      ${check "mkForce leaves the defaults out" (forced == { })}
      echo 'PASS: cleanuparr-defaults-merge' > $out
    '';

  cleanuparr-notif-required =
    let
      failed = map (a: a.message) (
        lib.filter (a: !a.assertion)
          (eval {
            notif.notifiarr = {
              apiKey = "key";
              cleanuparr.enable = true;
            };
          }).assertions
      );
    in
    pkgs.runCommand "unit-test-cleanuparr-notif-required" { } ''
      ${check "a missing Cleanuparr-only field fails the build" (
        lib.any (lib.hasInfix "nixflix.notif.notifiarr.cleanuparr.channelId") failed
      )}
      echo 'PASS: cleanuparr-notif-required' > $out
    '';

  cleanuparr-notif-payload =
    let
      script =
        (eval {
          notif.ntfy = {
            topics = [ "downloads" ];
            accessToken._secret = "/run/secrets/ntfy";
            cleanuparr = {
              enable = true;
              onStalledStrike = true;
            };
          };
        }).systemd.services.cleanuparr-notifications.script;
    in
    pkgs.runCommand "unit-test-cleanuparr-notif-payload" { nativeBuildInputs = [ pkgs.jq ]; } ''
      payload=$(grep -o "/nix/store/[a-z0-9]*-cleanuparr-notification.json" ${pkgs.writeText "script" script} | head -1)
      jq -e '.authenticationType == "AccessToken"' "$payload"
      jq -e '.onStalledStrike == true and .onSlowStrike == false' "$payload"
      jq -e '.topics == ["downloads"] and .name == "ntfy.sh" and .isEnabled' "$payload"
      jq -e 'has("accessToken") | not' "$payload"
      grep -q -- '--rawfile' ${pkgs.writeText "script" script}
      echo 'PASS: cleanuparr-notif-payload' > $out
    '';
}
