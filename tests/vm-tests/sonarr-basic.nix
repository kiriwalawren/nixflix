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
  name = "sonarr-basic-test";

  nodes.machine = { pkgs, ... }: {
    imports = [ nixosModules ];

    virtualisation.cores = 4;

    nixflix = {
      enable = true;

      sonarr = {
        enable = true;
        user = "testuser";
        mediaDirs = [ "/media/tv" ];
        anime = {
          enable = true;
          mediaDirs = [ "/media/anime" ];
        };
        config = {
          hostConfig = {
            port = 8989;
            username = "admin";
            password._secret = pkgs.writeText "sonarr-password" "testpassword123";
          };
          apiKey._secret = pkgs.writeText "sonarr-apikey" "0123456789abcdef0123456789abcdef";
          releaseProfiles = [
            {
              name = "No cam rips";
              ignored = [ "CAM" ];
            }
            {
              name = "Anime x265";
              required = [ "x265" ];
              tags = [ "anime" ];
            }
          ];
          importLists = [
            {
              name = "This Sonarr";
              implementationName = "Sonarr";
              baseUrl = "http://127.0.0.1:8989";
              apiKey._secret = pkgs.writeText "sonarr-list-apikey" "0123456789abcdef0123456789abcdef";
              qualityProfile = "Any";
              tags = [ "imported" ];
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
            autoUnmonitorPreviouslyDownloadedEpisodes = true;
            recycleBin = "/var/lib/recyclebin";
            recycleBinCleanupDays = 14;
            downloadPropersAndRepacks = "doNotPrefer";
            createEmptySeriesFolders = true;
            deleteEmptyFolders = false;
            fileDate = "localAirDate";
            rescanAfterRefresh = "never";
            setPermissionsLinux = true;
            chmodFolder = "775";
            chownGroup = "media";
            episodeTitleRequired = "never";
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
                seriesMetadata = true;
                seriesMetadataEpisodeGuide = true;
                seriesMetadataUrl = true;
                episodeMetadata = true;
                episodeImageThumb = true;
                seriesImages = true;
                seasonImages = true;
                episodeImages = true;
              };
            };
            RoksboxMetadata = {
              enable = false;
              fields = {
                episodeMetadata = true;
                seriesImages = true;
                seasonImages = true;
                episodeImages = true;
              };
            };
            WdtvMetadata = {
              enable = true;
              fields = {
                episodeMetadata = true;
                seriesImages = true;
                seasonImages = true;
                episodeImages = true;
              };
            };
            PlexMetadata = {
              enable = true;
              fields = {
                seriesPlexMatchFile = true;
                episodeMappings = true;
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
    machine.wait_for_unit("sonarr.service", timeout=180)
    machine.wait_for_unit("sabnzbd.service", timeout=60)
    machine.wait_for_open_port(8989, timeout=180)
    machine.wait_for_open_port(8080, timeout=60)

    # Wait for configuration services to complete
    machine.wait_for_unit("sonarr-setup.service", timeout=180)

    # Wait for sonarr to come back up after restart
    machine.wait_for_unit("sonarr.service", timeout=60)
    machine.wait_for_open_port(8989, timeout=60)

    # Test API connectivity with the configured API key
    machine.succeed(
        "curl -f -H 'X-Api-Key: 0123456789abcdef0123456789abcdef' "
        "http://127.0.0.1:8989/api/v3/system/status"
    )

    # Check that host configuration was applied
    result = machine.succeed(
        "curl -s -H 'X-Api-Key: 0123456789abcdef0123456789abcdef' "
        "http://127.0.0.1:8989/api/v3/config/host"
    )
    print(f"Host config: {result}")

    # Verify username is set correctly
    assert "admin" in result, "Username not configured correctly"

    # Wait for root folders, delay profiles, and download clients services
    machine.wait_for_unit("sonarr-rootfolders.service", timeout=60)
    machine.wait_for_unit("sonarr-delayprofiles.service", timeout=60)
    machine.wait_for_unit("sonarr-downloadclients.service", timeout=60)

    # Check that root folder was created
    folders = machine.succeed(
        "curl -s -H 'X-Api-Key: 0123456789abcdef0123456789abcdef' "
        "http://127.0.0.1:8989/api/v3/rootfolder"
    )
    print(f"Root folders: {folders}")
    assert "/media/tv" in folders, "Root folder not created"
    assert "/media/anime" in folders, "Anime root folder not created"

    # Check that SABnzbd download client was configured
    import json
    import shlex
    clients = machine.succeed(
        "curl -s -H 'X-Api-Key: 0123456789abcdef0123456789abcdef' "
        "http://127.0.0.1:8989/api/v3/downloadclient"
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

    # Check that the tvCategory is set to 'sonarr'
    category_field = next((field for field in clients_list[0]['fields'] if field['name'] == 'tvCategory'), None)
    assert category_field is not None, "Expected tvCategory field in SABnzbd download client"
    assert category_field['value'] == 'sonarr', \
        f"Expected tvCategory 'sonarr', found '{category_field['value']}'"
    print("SABnzbd download client configured successfully with sonarr category!")

    # Check that default delay profile was created
    delay_profiles = machine.succeed(
        "curl -s -H 'X-Api-Key: 0123456789abcdef0123456789abcdef' "
        "http://127.0.0.1:8989/api/v3/delayprofile"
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
    machine.wait_for_unit("sonarr-mediamanagement.service", timeout=60)

    media_mgmt = machine.succeed(
        "curl -s -H 'X-Api-Key: 0123456789abcdef0123456789abcdef' "
        "http://127.0.0.1:8989/api/v3/config/mediamanagement"
    )
    mm = json.loads(media_mgmt)
    print(f"Media management: {media_mgmt}")
    assert mm['autoUnmonitorPreviouslyDownloadedEpisodes'] == True, "autoUnmonitorPreviouslyDownloadedEpisodes not set"
    assert mm['recycleBin'] == '/var/lib/recyclebin', "recycleBin not set"
    assert mm['recycleBinCleanupDays'] == 14, "recycleBinCleanupDays not set"
    assert mm['downloadPropersAndRepacks'] == 'doNotPrefer', "downloadPropersAndRepacks not set"
    assert mm['createEmptySeriesFolders'] == True, "createEmptySeriesFolders not set"
    assert mm['deleteEmptyFolders'] == False, "deleteEmptyFolders not set"
    assert mm['fileDate'] == 'localAirDate', "fileDate not set"
    assert mm['rescanAfterRefresh'] == 'never', "rescanAfterRefresh not set"
    assert mm['setPermissionsLinux'] == True, "setPermissionsLinux not set"
    assert mm['chmodFolder'] == '775', "chmodFolder not set"
    assert mm['chownGroup'] == 'media', "chownGroup not set"
    assert mm['episodeTitleRequired'] == 'never', "episodeTitleRequired not set"
    assert mm['skipFreeSpaceCheckWhenImporting'] == True, "skipFreeSpaceCheckWhenImporting not set"
    assert mm['minimumFreeSpaceWhenImporting'] == 200, "minimumFreeSpaceWhenImporting not set"
    assert mm['copyUsingHardlinks'] == False, "copyUsingHardlinks not set"
    assert mm['importExtraFiles'] == True, "importExtraFiles not set"
    assert mm['extraFileExtensions'] == 'srt,ass,ssa', "extraFileExtensions not set"
    assert mm['enableMediaInfo'] == False, "enableMediaInfo not set"
    print("Media management configured successfully!")

    # Wait for metadata service and verify metadata consumers
    machine.wait_for_unit("sonarr-metadata.service", timeout=60)

    metadata = machine.succeed(
        "curl -s -H 'X-Api-Key: 0123456789abcdef0123456789abcdef' "
        "http://127.0.0.1:8989/api/v3/metadata"
    )
    print(f"Metadata: {metadata}")
    consumers = {m['implementation']: m for m in json.loads(metadata)}
    expected_metadata = {
        'XbmcMetadata': (True, {
            'seriesMetadata': True,
            'seriesMetadataEpisodeGuide': True,
            'seriesMetadataUrl': True,
            'episodeMetadata': True,
            'episodeImageThumb': True,
            'seriesImages': True,
            'seasonImages': True,
            'episodeImages': True,
        }),
        'RoksboxMetadata': (False, {
            'episodeMetadata': True,
            'seriesImages': True,
            'seasonImages': True,
            'episodeImages': True,
        }),
        'WdtvMetadata': (True, {
            'episodeMetadata': True,
            'seriesImages': True,
            'seasonImages': True,
            'episodeImages': True,
        }),
        'PlexMetadata': (True, {
            'seriesPlexMatchFile': True,
            'episodeMappings': True,
        }),
    }
    for implementation, (enabled, fields) in expected_metadata.items():
        consumer = consumers[implementation]
        assert consumer['enable'] == enabled, f"{implementation} enable not set"
        actual_fields = {f['name']: f['value'] for f in consumer['fields']}
        for name, value in fields.items():
            assert actual_fields[name] == value, f"{implementation}.{name} not set"
    print("Metadata configured successfully!")

    # Check that the release profiles were created, with their tag
    machine.wait_for_unit("sonarr-releaseprofiles.service", timeout=60)
    profiles = {p["name"]: p for p in json.loads(machine.succeed(
        "curl -s -H 'X-Api-Key: 0123456789abcdef0123456789abcdef' "
        "http://127.0.0.1:8989/api/v3/releaseprofile"
    ))}
    tags = {t["label"]: t["id"] for t in json.loads(machine.succeed(
        "curl -s -H 'X-Api-Key: 0123456789abcdef0123456789abcdef' "
        "http://127.0.0.1:8989/api/v3/tag"
    ))}
    print(f"Release profiles: {profiles}")
    assert sorted(profiles) == ["Anime x265", "No cam rips"], f"Unexpected release profiles: {sorted(profiles)}"
    assert profiles["No cam rips"]["ignored"] == ["CAM"], "ignored not set"
    assert profiles["No cam rips"]["tags"] == [], "No cam rips should apply to every series"
    assert profiles["Anime x265"]["required"] == ["x265"], "required not set"
    assert profiles["Anime x265"]["tags"] == [tags["anime"]], "anime tag not created and applied"

    # A profile added in Sonarr is deleted, and running again changes nothing else
    machine.succeed(
        "curl -sf -H 'X-Api-Key: 0123456789abcdef0123456789abcdef' -H 'Content-Type: application/json' "
        "-d '{\"name\": \"By hand\", \"enabled\": true, \"required\": [\"x\"], \"ignored\": [], \"tags\": []}' "
        "http://127.0.0.1:8989/api/v3/releaseprofile"
    )
    machine.succeed("systemctl restart sonarr-releaseprofiles.service")
    names = sorted(p["name"] for p in json.loads(machine.succeed(
        "curl -s -H 'X-Api-Key: 0123456789abcdef0123456789abcdef' "
        "http://127.0.0.1:8989/api/v3/releaseprofile"
    )))
    assert names == ["Anime x265", "No cam rips"], f"Undeclared release profile not deleted: {names}"
    print("Release profiles configured successfully!")

    # Check that the import list was created with its profile, root folder and tag
    machine.wait_for_unit("sonarr-importlists.service", timeout=120)
    def sonarr(path):
        return json.loads(machine.succeed(
            "curl -s -H 'X-Api-Key: 0123456789abcdef0123456789abcdef' "
            f"http://127.0.0.1:8989/api/v3/{path}"
        ))
    lists = {l["name"]: l for l in sonarr("importlist")}
    print(f"Import lists: {lists}")
    assert sorted(lists) == ["This Sonarr"], f"Unexpected import lists: {sorted(lists)}"
    imported = lists["This Sonarr"]
    any_profile = next(p["id"] for p in sonarr("qualityprofile") if p["name"] == "Any")
    tags = {t["label"]: t["id"] for t in sonarr("tag")}
    assert imported["qualityProfileId"] == any_profile, "quality profile not resolved by name"
    assert imported["enableAutomaticAdd"], "list not enabled"
    assert imported["rootFolderPath"] == "/media/tv", "root folder not defaulted to the media dir"
    assert imported["tags"] == [tags["imported"]], "imported tag not created and applied"
    fields = {f["name"]: f.get("value") for f in imported["fields"]}
    assert fields["baseUrl"] == "http://127.0.0.1:8989", "baseUrl field not set"

    # A list added in Sonarr is deleted the next time the service runs
    by_hand = json.loads(json.dumps(imported))
    by_hand["name"] = "By hand"
    by_hand.pop("id")
    for list_field in by_hand["fields"]:
        if list_field["name"] == "apiKey":
            list_field["value"] = "0123456789abcdef0123456789abcdef"
    machine.succeed(
        "curl -sf -H 'X-Api-Key: 0123456789abcdef0123456789abcdef' -H 'Content-Type: application/json' "
        f"-d {shlex.quote(json.dumps(by_hand))} http://127.0.0.1:8989/api/v3/importlist?forceSave=true"
    )
    machine.succeed("systemctl restart sonarr-importlists.service")
    names = sorted(l["name"] for l in sonarr("importlist"))
    assert names == ["This Sonarr"], f"Undeclared import list not deleted: {names}"
    print("Import lists configured successfully!")

    # Verify the service is running under the correct user
    machine.succeed("pgrep -u testuser Sonarr")
  '';
}
