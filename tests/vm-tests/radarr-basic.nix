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
  name = "radarr-basic-test";

  nodes.machine = { pkgs, ... }: {
    imports = [ nixosModules ];

    virtualisation.cores = 4;

    nixflix = {
      enable = true;

      radarr = {
        enable = true;
        user = "testuser";
        mediaDirs = [ "/media/movies" ];
        anime = {
          enable = true;
          mediaDirs = [ "/media/movies-anime" ];
        };
        config = {
          hostConfig = {
            instanceName = "Radarr's Apostrophe Test";
            port = 7878;
            username = "admin";
            password._secret = pkgs.writeText "radarr-password" "testpassword123";
          };
          apiKey._secret = pkgs.writeText "radarr-apikey" "abcd1234abcd1234abcd1234abcd1234";
          releaseProfiles = [
            {
              name = "No cam rips";
              ignored = [ "CAM" ];
              tags = [ "family" ];
            }
          ];
          importLists = [
            {
              name = "This Radarr";
              implementationName = "Radarr";
              baseUrl = "http://127.0.0.1:7878";
              apiKey._secret = pkgs.writeText "radarr-list-apikey" "abcd1234abcd1234abcd1234abcd1234";
              qualityProfile = "Any";
              enabled = true;
            }
          ];
          delayProfiles = [
            {
              enableUsenet = true;
              enableTorrent = true;
              preferredProtocol = "torrent";
              usenetDelay = 0;
              torrentDelay = 360;
              bypassIfHighestQuality = true;
              bypassIfAboveCustomFormatScore = false;
              minimumCustomFormatScore = 0;
              order = 2147483647;
              tags = [ ];
              id = 1;
            }
          ];
          mediaManagement = {
            autoUnmonitorPreviouslyDownloadedMovies = true;
            recycleBin = "/var/lib/recyclebin";
            recycleBinCleanupDays = 14;
            downloadPropersAndRepacks = "doNotPrefer";
            createEmptyMovieFolders = true;
            deleteEmptyFolders = false;
            fileDate = "cinemas";
            rescanAfterRefresh = "never";
            setPermissionsLinux = true;
            chmodFolder = "775";
            chownGroup = "media";
            skipFreeSpaceCheckWhenImporting = true;
            minimumFreeSpaceWhenImporting = 200;
            copyUsingHardlinks = false;
            importExtraFiles = true;
            extraFileExtensions = "srt,ass,ssa";
            enableMediaInfo = false;
          };
          metadata = {
            XbmcMetadata = {
              enable = true;
              fields = {
                movieMetadata = true;
                useMovieNfo = true;
                movieMetadataLanguage = 1;
                movieMetadataURL = true;
                addCollectionName = true;
                movieImages = true;
              };
            };
            MediaBrowserMetadata = {
              enable = true;
              fields = {
                movieMetadata = true;
              };
            };
            RoksboxMetadata = {
              enable = true;
              fields = {
                movieMetadata = true;
                movieImages = true;
              };
            };
            WdtvMetadata = {
              enable = false;
              fields = {
                movieMetadata = true;
                movieImages = true;
              };
            };
          };
        };
      };

      torrentClients.qbittorrent = {
        enable = true;
        webuiPort = 8282;
        password = "test123";
        serverConfig = {
          LegalNotice.Accepted = true;
          Preferences = {
            WebUI = {
              Username = "admin";
              Password_PBKDF2 = "@ByteArray(mLsFJ3Dsd3+uZt52Vu9FxA==:ON7uV17wWL0mlay5m5i7PYeBusWa7dgiH+eJG8wC/t+zihfqauUTS0q6DKTwsB5YtbOcmztixnuezjjApywXlw==)";
            };
            General.Locale = "en";
          };
        };
      };

      usenetClients.sabnzbd = {
        enable = true;
        settings = {
          misc = {
            api_key._secret = pkgs.writeText "sabnzbd-apikey" "sabnzbd555555555555555555555555555";
            nzb_key._secret = pkgs.writeText "sabnzbd-nzbkey" "sabnzbdnzb666666666666666666666";
            port = 8080;
            host = "127.0.0.1";
            url_base = "/sabnzbd";
          };
        };
      };
    };
  };

  testScript = ''
    start_all()

    # Wait for services to start (longer timeout for initial DB migrations)
    machine.wait_for_unit("radarr.service", timeout=180)
    machine.wait_for_unit("sabnzbd.service", timeout=60)
    machine.wait_for_open_port(7878, timeout=180)
    machine.wait_for_open_port(8080, timeout=60)

    # Wait for configuration services to complete
    machine.wait_for_unit("radarr-setup.service", timeout=180)

    # Wait for radarr to come back up after restart
    machine.wait_for_unit("radarr.service", timeout=60)
    machine.wait_for_open_port(7878, timeout=60)

    # The old name still works, and the setup can run again although it restarts Radarr
    machine.wait_for_unit("radarr-ready.target", timeout=180)
    machine.succeed("systemctl show radarr-config.service -p Id --value | grep -x radarr-setup.service")
    machine.succeed("systemctl restart radarr-config.service")
    machine.wait_for_unit("radarr-ready.target", timeout=180)
    machine.succeed("test -z \"$(systemctl --failed --no-legend)\"")

    # Test API connectivity
    machine.succeed(
        "curl -f -H 'X-Api-Key: abcd1234abcd1234abcd1234abcd1234' "
        "http://127.0.0.1:7878/api/v3/system/status"
    )

    # Wait for root folders, delay profiles, and download clients services
    machine.wait_for_unit("radarr-rootfolders.service", timeout=60)
    machine.wait_for_unit("radarr-delayprofiles.service", timeout=60)
    machine.wait_for_unit("radarr-downloadclients.service", timeout=60)

    # Check root folder
    folders = machine.succeed(
        "curl -s -H 'X-Api-Key: abcd1234abcd1234abcd1234abcd1234' "
        "http://127.0.0.1:7878/api/v3/rootfolder"
    )
    print(f"Root folders: {folders}")
    assert "/media/movies" in folders, "Root folder not created"
    assert "/media/movies-anime" in folders, "Anime root folder not created"

    import json
    import shlex

    api_key_header = "X-Api-Key: abcd1234abcd1234abcd1234abcd1234"
    host_config_url = "http://127.0.0.1:7878/api/v3/config/host"

    def radarr_pid():
        return machine.succeed("systemctl show -P MainPID radarr.service").strip()

    def host_config():
        return json.loads(machine.succeed(f"curl -sf -H '{api_key_header}' {host_config_url}"))

    machine.wait_for_unit("radarr-releaseprofiles.service", timeout=60)
    release_profiles = json.loads(machine.succeed(
        "curl -s -H 'X-Api-Key: abcd1234abcd1234abcd1234abcd1234' "
        "http://127.0.0.1:7878/api/v3/releaseprofile"
    ))
    tags = {t["label"]: t["id"] for t in json.loads(machine.succeed(
        "curl -s -H 'X-Api-Key: abcd1234abcd1234abcd1234abcd1234' "
        "http://127.0.0.1:7878/api/v3/tag"
    ))}
    print(f"Release profiles: {release_profiles}")
    assert [p["name"] for p in release_profiles] == ["No cam rips"], "Release profile not created"
    assert release_profiles[0]["ignored"] == ["CAM"], "ignored not set"
    assert release_profiles[0]["tags"] == [tags["family"]], "family tag not created and applied"

    machine.wait_for_unit("radarr-importlists.service", timeout=120)
    import_lists = json.loads(machine.succeed(
        "curl -s -H 'X-Api-Key: abcd1234abcd1234abcd1234abcd1234' "
        "http://127.0.0.1:7878/api/v3/importlist"
    ))
    print(f"Import lists: {import_lists}")
    assert [l["name"] for l in import_lists] == ["This Radarr"], "Import list not created"
    assert import_lists[0]["enabled"] == True, "enabled property not set"
    assert import_lists[0]["rootFolderPath"] == "/media/movies", "root folder not defaulted to the media dir"

    # Unchanged host settings do not restart Radarr
    pid = radarr_pid()
    machine.succeed("systemctl restart radarr-setup.service")
    assert radarr_pid() == pid, "Radarr restarted although its host settings were unchanged"

    # A setting that needs a restart, changed in the UI, is restored and restarts Radarr
    # (sslPort is set only through the API; instanceName, port and urlBase also come from environment variables)
    changed = host_config()
    changed["sslPort"] = 9899
    machine.succeed(
        f"curl -sf -X PUT -H '{api_key_header}' -H 'Content-Type: application/json' "
        f"-d {shlex.quote(json.dumps(changed))} {host_config_url}/1"
    )
    assert host_config()["sslPort"] == 9899, "The UI change was not saved"
    machine.succeed("systemctl restart radarr-setup.service")
    assert radarr_pid() != pid, "Expected Radarr to restart for its changed SSL port"
    assert host_config()["sslPort"] == 9898, f"SSL port not restored: {host_config()['sslPort']}"

    # Restarting radarr-setup also restarts the targets, which run the settings services again
    machine.wait_for_unit("radarr-ready.target", timeout=180)

    # Check that SABnzbd download client was configured
    clients = machine.succeed(
        "curl -s -H 'X-Api-Key: abcd1234abcd1234abcd1234abcd1234' "
        "http://127.0.0.1:7878/api/v3/downloadclient"
    )
    clients_list = json.loads(clients)

    print(f"Download clients: {clients}")
    assert len(clients_list) == 2, f"Expected 2 download client, found {len(clients_list)}"

    sabnzbd = next((c for c in clients_list if c["name"] == "SABnzbd"), None)
    assert sabnzbd is not None, \
        f"Expected SABnzbd download client, found {clients_list}"
    assert sabnzbd['implementationName'] == 'SABnzbd', \
        "Expected SABnzbd implementation"

    qbittorrent = next((c for c in clients_list if c["name"] == "qBittorrent"), None)
    assert qbittorrent is not None, \
        f"Expected qBittorrent download client, found {clients_list}"
    assert qbittorrent['implementationName'] == 'qBittorrent', \
        "Expected qBittorrent implementation"

    # Check that the movieCategory is set to 'radarr'
    category_field = next((field for field in clients_list[0]['fields'] if field['name'] == 'movieCategory'), None)
    assert category_field is not None, "Expected movieCategory field in SABnzbd download client"
    assert category_field['value'] == 'radarr', \
        f"Expected movieCategory 'radarr', found '{category_field['value']}'"
    print("SABnzbd download client configured successfully with radarr category!")

    # Check that default delay profile was created
    delay_profiles = machine.succeed(
        "curl -s -H 'X-Api-Key: abcd1234abcd1234abcd1234abcd1234' "
        "http://127.0.0.1:7878/api/v3/delayprofile"
    )
    profiles_list = json.loads(delay_profiles)
    print(f"Delay profiles: {delay_profiles}")
    assert len(profiles_list) == 1, f"Expected 1 delay profile, found {len(profiles_list)}"
    assert profiles_list[0]['id'] == 1, "Expected default delay profile with id=1"
    assert profiles_list[0]['enableUsenet'] == True, "Expected enableUsenet=true"
    assert profiles_list[0]['enableTorrent'] == True, "Expected enableTorrent=true"
    assert profiles_list[0]['preferredProtocol'] == 'torrent', "Expected preferredProtocol=torrent"
    assert profiles_list[0]['usenetDelay'] == 0, "Expected usenetDelay=0"
    assert profiles_list[0]['torrentDelay'] == 360, "Expected torrentDelay=360"
    assert profiles_list[0]['order'] == 2147483647, "Expected order=2147483647"
    print("Default delay profile configured successfully!")

    # Wait for media management service and verify settings
    machine.wait_for_unit("radarr-mediamanagement.service", timeout=60)

    media_mgmt = machine.succeed(
        "curl -s -H 'X-Api-Key: abcd1234abcd1234abcd1234abcd1234' "
        "http://127.0.0.1:7878/api/v3/config/mediamanagement"
    )
    mm = json.loads(media_mgmt)
    print(f"Media management: {media_mgmt}")
    assert mm['autoUnmonitorPreviouslyDownloadedMovies'] == True, "autoUnmonitorPreviouslyDownloadedMovies not set"
    assert mm['recycleBin'] == '/var/lib/recyclebin', "recycleBin not set"
    assert mm['recycleBinCleanupDays'] == 14, "recycleBinCleanupDays not set"
    assert mm['downloadPropersAndRepacks'] == 'doNotPrefer', "downloadPropersAndRepacks not set"
    assert mm['createEmptyMovieFolders'] == True, "createEmptyMovieFolders not set"
    assert mm['deleteEmptyFolders'] == False, "deleteEmptyFolders not set"
    assert mm['fileDate'] == 'cinemas', "fileDate not set"
    assert mm['rescanAfterRefresh'] == 'never', "rescanAfterRefresh not set"
    assert mm['setPermissionsLinux'] == True, "setPermissionsLinux not set"
    assert mm['chmodFolder'] == '775', "chmodFolder not set"
    assert mm['chownGroup'] == 'media', "chownGroup not set"
    assert mm['skipFreeSpaceCheckWhenImporting'] == True, "skipFreeSpaceCheckWhenImporting not set"
    assert mm['minimumFreeSpaceWhenImporting'] == 200, "minimumFreeSpaceWhenImporting not set"
    assert mm['copyUsingHardlinks'] == False, "copyUsingHardlinks not set"
    assert mm['importExtraFiles'] == True, "importExtraFiles not set"
    assert mm['extraFileExtensions'] == 'srt,ass,ssa', "extraFileExtensions not set"
    assert mm['enableMediaInfo'] == False, "enableMediaInfo not set"
    print("Media management configured successfully!")

    # Wait for metadata service and verify metadata consumers
    machine.wait_for_unit("radarr-metadata.service", timeout=60)

    metadata = machine.succeed(
        "curl -s -H 'X-Api-Key: abcd1234abcd1234abcd1234abcd1234' "
        "http://127.0.0.1:7878/api/v3/metadata"
    )
    print(f"Metadata: {metadata}")
    consumers = {m['implementation']: m for m in json.loads(metadata)}
    expected_metadata = {
        'XbmcMetadata': (True, {
            'movieMetadata': True,
            'useMovieNfo': True,
            'movieMetadataLanguage': 1,
            'movieMetadataURL': True,
            'addCollectionName': True,
            'movieImages': True,
        }),
        'MediaBrowserMetadata': (True, {
            'movieMetadata': True,
        }),
        'RoksboxMetadata': (True, {
            'movieMetadata': True,
            'movieImages': True,
        }),
        'WdtvMetadata': (False, {
            'movieMetadata': True,
            'movieImages': True,
        }),
    }
    for implementation, (enabled, fields) in expected_metadata.items():
        consumer = consumers[implementation]
        assert consumer['enable'] == enabled, f"{implementation} enable not set"
        actual_fields = {f['name']: f['value'] for f in consumer['fields']}
        for name, value in fields.items():
            assert actual_fields[name] == value, f"{implementation}.{name} not set"
    print("Metadata configured successfully!")

    machine.succeed("pgrep -u testuser Radarr")

    print("Checking a notification added in the app is deleted when none are declared...")
    notifications = "http://127.0.0.1:7878/api/v3/notification"
    key = "-H 'X-Api-Key: abcd1234abcd1234abcd1234abcd1234'"
    webhook = json.dumps({
        "name": "By hand",
        "implementation": "Webhook",
        "configContract": "WebhookSettings",
        "fields": [{"name": "url", "value": "http://127.0.0.1:9"}, {"name": "method", "value": 1}],
    })
    machine.succeed(f"curl -sf {key} -H 'Content-Type: application/json' -d '{webhook}' {notifications}")
    assert len(json.loads(machine.succeed(f"curl -sf {key} {notifications}"))) == 1
    machine.succeed("systemctl restart radarr-notifications.service")
    assert json.loads(machine.succeed(f"curl -sf {key} {notifications}")) == []

    # config.xml holds the API key. The service runs with UMask 0002 (for
    # media hardlinks), so the data dir itself must keep other users out.
    print(machine.succeed("stat -c '%a %U:%G %n' /var/lib/radarr /var/lib/radarr/config.xml"))
    machine.fail("runuser -u nobody -- cat /var/lib/radarr/config.xml")
    dir_mode = machine.succeed("stat -c %a /var/lib/radarr").strip()
    assert dir_mode == "700", f"Expected /var/lib/radarr mode 700, found {dir_mode}"

    # Radarr must be able to hardlink qBittorrent downloads into its media dir
    machine.succeed("systemctl show -p UMask --value qbittorrent | grep -qx 0002")
    machine.succeed("runuser -u qbittorrent -- sh -c 'umask 0002; touch /data/downloads/torrent/radarr/test.mkv'")
    machine.succeed(
        "nsenter -t $(systemctl show -p MainPID --value radarr) -m -- "
        "setpriv --reuid=testuser --regid=media --clear-groups "
        "ln /data/downloads/torrent/radarr/test.mkv /media/movies/test.mkv"
    )
    links = machine.succeed("stat -c %h /media/movies/test.mkv").strip()
    assert links == "2", f"Expected hardlink count 2, found {links}"
  '';
}
