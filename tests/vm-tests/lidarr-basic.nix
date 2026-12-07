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

  inherit (import ../../modules/lidarr/metadataAlbumTypes.nix)
    primaryAlbumTypeDefs
    secondaryAlbumTypeDefs
    releaseStatusDefs
    ;

  # Ascending-by-id `[ id name ]` pairs, matching how the schema endpoint orders responses
  # once sorted the same way on the Python side.
  idNamePairs =
    defs:
    map (d: [
      d.id
      d.name
    ]) (builtins.sort (a: b: a.id < b.id) defs);
in
pkgsUnfree.testers.runNixOSTest {
  name = "lidarr-basic-test";

  nodes.machine = { pkgs, ... }: {
    imports = [ nixosModules ];

    virtualisation.cores = 4;

    nixflix = {
      enable = true;

      lidarr = {
        enable = true;
        user = "testuser";
        mediaDirs = [ "/media/music" ];
        config = {
          hostConfig = {
            port = 8686;
            username = "admin";
            password._secret = pkgs.writeText "lidarr-password" "testpassword123";
          };
          apiKey._secret = pkgs.writeText "lidarr-apikey" "5678efgh5678efgh5678efgh5678efgh";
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
            autoUnmonitorPreviouslyDownloadedTracks = true;
            recycleBin = "/var/lib/recyclebin";
            recycleBinCleanupDays = 14;
            downloadPropersAndRepacks = "doNotPrefer";
            createEmptyArtistFolders = true;
            deleteEmptyFolders = false;
            fileDate = "albumReleaseDate";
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
                artistMetadata = true;
                albumMetadata = true;
                artistImages = true;
                albumImages = true;
              };
            };
            RoksboxMetadata = {
              enable = true;
              fields = {
                trackMetadata = true;
                artistImages = true;
                albumImages = true;
              };
            };
            WdtvMetadata = {
              enable = false;
              fields = {
                trackMetadata = true;
              };
            };
          };
          metadataProvider = {
            writeAudioTags = "newFiles";
            scrubAudioTags = false;
            embedCoverArt = false;
          };
          naming = {
            standardTrackFormat = "{Album Title}/{track:00} - {Track Title}";
            multiDiscTrackFormat = "{Album Title}/Disc {medium:00}/{track:00} - {Track Title}";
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
    import json

    start_all()

    # Wait for services to start (longer timeout for initial DB migrations)
    machine.wait_for_unit("lidarr.service", timeout=180)
    machine.wait_for_unit("sabnzbd.service", timeout=60)
    machine.wait_for_open_port(8686, timeout=180)
    machine.wait_for_open_port(8080, timeout=60)

    # Wait for configuration services to complete
    machine.wait_for_unit("lidarr-config.service", timeout=180)

    # Wait for lidarr to come back up after restart
    machine.wait_for_unit("lidarr.service", timeout=60)
    machine.wait_for_open_port(8686, timeout=60)

    # Test API connectivity
    machine.succeed(
        "curl -f -H 'X-Api-Key: 5678efgh5678efgh5678efgh5678efgh' "
        "http://127.0.0.1:8686/api/v1/system/status"
    )

    # Wait for root folders, delay profiles, quality profiles, metadata profiles, and download clients services
    machine.wait_for_unit("lidarr-qualityprofiles.service", timeout=60)
    machine.wait_for_unit("lidarr-metadataprofiles.service", timeout=60)
    machine.wait_for_unit("lidarr-rootfolders.service", timeout=60)
    machine.wait_for_unit("lidarr-delayprofiles.service", timeout=60)
    machine.wait_for_unit("lidarr-downloadclients.service", timeout=60)

    # Check root folder
    folders = machine.succeed(
        "curl -s -H 'X-Api-Key: 5678efgh5678efgh5678efgh5678efgh' "
        "http://127.0.0.1:8686/api/v1/rootfolder"
    )
    print(f"Root folders: {folders}")
    assert "/media/music" in folders, "Root folder not created"

    folders_list = json.loads(folders)
    assert folders_list[0]['defaultQualityProfileId'] == 1, \
        f"Expected root folder to use quality profile id=1 (Any), found {folders_list[0]['defaultQualityProfileId']}"
    assert folders_list[0]['defaultMetadataProfileId'] == 1, \
        f"Expected root folder to use metadata profile id=1 (Standard), found {folders_list[0]['defaultMetadataProfileId']}"

    # Check that only the default "Any" quality profile remains (Lossless/Standard removed)
    quality_profiles = machine.succeed(
        "curl -s -H 'X-Api-Key: 5678efgh5678efgh5678efgh5678efgh' "
        "http://127.0.0.1:8686/api/v1/qualityprofile"
    )
    profiles = json.loads(quality_profiles)
    print(f"Quality profiles: {quality_profiles}")
    assert len(profiles) == 1, f"Expected 1 quality profile, found {len(profiles)}"
    assert profiles[0]['name'] == 'Any', f"Expected quality profile named 'Any', found {profiles[0]['name']}"
    assert profiles[0]['upgradeAllowed'] == True, "Expected upgradeAllowed=true"
    assert profiles[0]['cutoff'] == 1005, "Expected cutoff=1005 (Lossless)"
    wav_item = next(i for i in profiles[0]['items'] if i.get('quality', {}).get('name') == 'WAV')
    assert wav_item['allowed'] == False, "Expected WAV to be disallowed"
    print("Default quality profile configured successfully!")

    # Check that the default "Standard" metadata profile is configured. Lidarr's
    # built-in "None" profile is also expected to remain: it can't be reconciled
    # away because Lidarr refuses to delete it.
    metadata_profiles = machine.succeed(
        "curl -s -H 'X-Api-Key: 5678efgh5678efgh5678efgh5678efgh' "
        "http://127.0.0.1:8686/api/v1/metadataprofile"
    )
    m_profiles = json.loads(metadata_profiles)
    print(f"Metadata profiles: {metadata_profiles}")
    standard_profile = next((p for p in m_profiles if p['name'] == 'Standard'), None)
    assert standard_profile is not None, \
        f"Expected a metadata profile named 'Standard', found {m_profiles}"
    album_item = next(
        a for a in standard_profile['primaryAlbumTypes'] if a['albumType']['name'] == 'Album'
    )
    assert album_item['allowed'] == True, "Expected primary album type 'Album' to be allowed"
    other_item = next(
        a for a in standard_profile['primaryAlbumTypes'] if a['albumType']['name'] == 'Other'
    )
    assert other_item['allowed'] == False, "Expected primary album type 'Other' to be disallowed"
    official_status = next(
        r for r in standard_profile['releaseStatuses'] if r['releaseStatus']['name'] == 'Official'
    )
    assert official_status['allowed'] == True, "Expected release status 'Official' to be allowed"
    print("Default metadata profile configured successfully!")

    # Verify Lidarr's live set of primary/secondary album types and release statuses
    # (from /api/v1/metadataprofile/schema) still matches what
    # modules/lidarr/metadataAlbumTypes.nix hard-codes, so a future Lidarr upgrade that
    # adds/removes/renames a type is caught here.
    metadata_schema = machine.succeed(
        "curl -s -H 'X-Api-Key: 5678efgh5678efgh5678efgh5678efgh' "
        "http://127.0.0.1:8686/api/v1/metadataprofile/schema"
    )
    schema = json.loads(metadata_schema)

    def sorted_pairs(items, key):
        return sorted((item[key]['id'], item[key]['name']) for item in items)

    expected_primary = [tuple(pair) for pair in ${builtins.toJSON (idNamePairs primaryAlbumTypeDefs)}]
    expected_secondary = [tuple(pair) for pair in ${builtins.toJSON (idNamePairs secondaryAlbumTypeDefs)}]
    expected_statuses = [tuple(pair) for pair in ${builtins.toJSON (idNamePairs releaseStatusDefs)}]

    actual_primary = sorted_pairs(schema['primaryAlbumTypes'], 'albumType')
    actual_secondary = sorted_pairs(schema['secondaryAlbumTypes'], 'albumType')
    actual_statuses = sorted_pairs(schema['releaseStatuses'], 'releaseStatus')

    assert actual_primary == expected_primary, \
        f"Lidarr's primary album types changed (expected {expected_primary}, found {actual_primary}) " \
        "- update primaryAlbumTypeDefs in modules/lidarr/metadataAlbumTypes.nix"
    assert actual_secondary == expected_secondary, \
        f"Lidarr's secondary album types changed (expected {expected_secondary}, found {actual_secondary}) " \
        "- update secondaryAlbumTypeDefs in modules/lidarr/metadataAlbumTypes.nix"
    assert actual_statuses == expected_statuses, \
        f"Lidarr's release statuses changed (expected {expected_statuses}, found {actual_statuses}) " \
        "- update releaseStatusDefs in modules/lidarr/metadataAlbumTypes.nix"
    print("Lidarr's live album type/release status schema matches metadataAlbumTypes.nix!")

    # Check that SABnzbd download client was configured
    clients = machine.succeed(
        "curl -s -H 'X-Api-Key: 5678efgh5678efgh5678efgh5678efgh' "
        "http://127.0.0.1:8686/api/v1/downloadclient"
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

    # Check that the musicCategory is set to 'lidarr'
    category_field = next((field for field in clients_list[0]['fields'] if field['name'] == 'musicCategory'), None)
    assert category_field is not None, "Expected musicCategory field in SABnzbd download client"
    assert category_field['value'] == 'lidarr', \
        f"Expected musicCategory 'lidarr', found '{category_field['value']}'"
    print("SABnzbd download client configured successfully with lidarr category!")

    # Check that default delay profile was created
    delay_profiles = machine.succeed(
        "curl -s -H 'X-Api-Key: 5678efgh5678efgh5678efgh5678efgh' "
        "http://127.0.0.1:8686/api/v1/delayprofile"
    )
    profiles_list = json.loads(delay_profiles)
    print(f"Delay profiles: {delay_profiles}")
    assert len(profiles_list) == 1, f"Expected 1 delay profile, found {len(profiles_list)}"
    assert profiles_list[0]['id'] == 1, "Expected default delay profile with id=1"
    items = profiles_list[0]['items']
    assert items[0]['protocol'] == 'TorrentDownloadProtocol', "Expected torrent to be the preferred (first) protocol"
    assert all(i['allowed'] for i in items), "Expected both protocols allowed"
    delays = {i['protocol']: i['delay'] for i in items}
    assert delays['UsenetDownloadProtocol'] == 0, "Expected usenet delay=0"
    assert delays['TorrentDownloadProtocol'] == 360, "Expected torrent delay=360"
    assert profiles_list[0]['order'] == 2147483647, "Expected order=2147483647"
    print("Default delay profile configured successfully!")

    # Wait for media management service and verify settings
    machine.wait_for_unit("lidarr-mediamanagement.service", timeout=60)

    media_mgmt = machine.succeed(
        "curl -s -H 'X-Api-Key: 5678efgh5678efgh5678efgh5678efgh' "
        "http://127.0.0.1:8686/api/v1/config/mediamanagement"
    )
    mm = json.loads(media_mgmt)
    print(f"Media management: {media_mgmt}")
    assert mm['autoUnmonitorPreviouslyDownloadedTracks'] == True, "autoUnmonitorPreviouslyDownloadedTracks not set"
    assert mm['recycleBin'] == '/var/lib/recyclebin', "recycleBin not set"
    assert mm['recycleBinCleanupDays'] == 14, "recycleBinCleanupDays not set"
    assert mm['downloadPropersAndRepacks'] == 'doNotPrefer', "downloadPropersAndRepacks not set"
    assert mm['createEmptyArtistFolders'] == True, "createEmptyArtistFolders not set"
    assert mm['deleteEmptyFolders'] == False, "deleteEmptyFolders not set"
    assert mm['fileDate'] == 'albumReleaseDate', "fileDate not set"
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
    machine.wait_for_unit("lidarr-metadata.service", timeout=60)

    metadata = machine.succeed(
        "curl -s -H 'X-Api-Key: 5678efgh5678efgh5678efgh5678efgh' "
        "http://127.0.0.1:8686/api/v1/metadata"
    )
    print(f"Metadata: {metadata}")
    consumers = {m['implementation']: m for m in json.loads(metadata)}
    expected_metadata = {
        'XbmcMetadata': (True, {
            'artistMetadata': True,
            'albumMetadata': True,
            'artistImages': True,
            'albumImages': True,
        }),
        'RoksboxMetadata': (True, {
            'trackMetadata': True,
            'artistImages': True,
            'albumImages': True,
        }),
        'WdtvMetadata': (False, {
            'trackMetadata': True,
        }),
    }
    for implementation, (enabled, fields) in expected_metadata.items():
        consumer = consumers[implementation]
        assert consumer['enable'] == enabled, f"{implementation} enable not set"
        actual_fields = {f['name']: f['value'] for f in consumer['fields']}
        for name, value in fields.items():
            assert actual_fields[name] == value, f"{implementation}.{name} not set"
    print("Metadata configured successfully!")

    machine.wait_for_unit("lidarr-metadataprovider.service", timeout=60)

    metadata_provider = machine.succeed(
        "curl -s -H 'X-Api-Key: 5678efgh5678efgh5678efgh5678efgh' "
        "http://127.0.0.1:8686/api/v1/config/metadataprovider"
    )
    mp = json.loads(metadata_provider)
    print(f"Metadata provider: {metadata_provider}")
    assert mp['metadataSource'] == "", "metadataSource not set"
    assert mp['writeAudioTags'] == 'newFiles', "writeAudioTags not set"
    assert mp['scrubAudioTags'] == False, "scrubAudioTags not set"
    assert mp['embedCoverArt'] == False, "embedCoverArt not set"
    print("Metadata provider configured successfully!")

    machine.wait_for_unit("lidarr-naming.service", timeout=60)

    naming_response = machine.succeed(
        "curl -s -H 'X-Api-Key: 5678efgh5678efgh5678efgh5678efgh' "
        "http://127.0.0.1:8686/api/v1/config/naming"
    )
    naming = json.loads(naming_response)
    print(f"Naming: {naming_response}")
    assert naming['renameTracks'] == True, "renameTracks should default to true"
    assert naming['standardTrackFormat'] == "{Album Title}/{track:00} - {Track Title}", "standardTrackFormat not set"
    assert naming['multiDiscTrackFormat'] == "{Album Title}/Disc {medium:00}/{track:00} - {Track Title}", "multiDiscTrackFormat not set"
    print("Naming configured successfully!")

    machine.succeed("pgrep -u testuser Lidarr")
  '';
}
