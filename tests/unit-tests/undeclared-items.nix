# Runs the generated scripts against a fake API, and checks what they delete
{
  pkgs,
  lib,
  evalConfig,
  assertTest,
  ...
}:
let
  everyApp = import ../lib/all-apps.nix { inherit lib; };

  servicesWith =
    nixflix:
    (evalConfig [
      everyApp
      { inherit nixflix; }
    ]).config.systemd.services;

  arrs = [
    "lidarr"
    "radarr"
    "radarr-anime"
    "sonarr"
    "sonarr-anime"
  ];

  nothing = servicesWith (
    lib.genAttrs arrs (_: {
      config.rootFolders = lib.mkForce [ ];
    })
    // {
      jellyfin.libraries = lib.mkForce { };
      seerr = {
        radarr = lib.mkForce { };
        sonarr = lib.mkForce { };
      };
      downloadarr = {
        sabnzbd.enable = lib.mkForce false;
        qbittorrent.enable = lib.mkForce false;
      };
      notif.jellyfin.radarr.enable = false;
      navidrome.libraries = lib.mkForce { };
      usenetClients.sabnzbd.settings.categories = lib.mkForce [ ];
      torrentClients.qbittorrent.categories = lib.mkForce { };
    }
  );

  some = servicesWith {
    radarr.config = {
      rootFolders = lib.mkForce [ { path = "/declared"; } ];
      releaseProfiles = [ { name = "Declared"; } ];
      importLists = [
        {
          name = "Declared";
          implementationName = "Radarr";
          qualityProfile = "Any";
        }
      ];
    };
    jellyfin = {
      libraries = lib.mkForce {
        Declared = {
          collectionType = "movies";
          paths = [ "declared" ];
        };
      };
      liveTv = {
        tuners.declared.url = "/declared";
        listingProviders.declared.path = "/declared";
      };
    };
    seerr.radarr = lib.mkForce {
      "Radarr Anime" = {
        hostname = "127.0.0.1";
        apiKey = "key";
        activeProfileName = "Any";
        activeDirectory = "/declared";
      };
    };
    seerr.settings.overrideRules = [
      {
        service = "Radarr Anime";
        keywords = [ 210024 ];
        qualityProfile = "Any";
      }
    ];
    navidrome.libraries = lib.mkForce { Declared.path = "/declared"; };
    usenetClients.sabnzbd.settings.categories = lib.mkForce [ { name = "declared"; } ];
  };

  # Answers each request from `responses`, and writes every delete to $DELETED
  fakeCurl =
    responses:
    pkgs.writeShellScript "fake-curl" ''
      method=GET
      for arg in "$@"; do
        case "$previous" in
          -X | --request) method=$arg ;;
          -K | --config) [ "$arg" = - ] && input=$(cat) ;;
          -d) [ "$arg" = @- ] && body=$(cat) ;;
        esac
        case "$arg" in http*) url=$arg ;; esac
        [[ "$arg" == *http_code* ]] && code=1
        previous=$arg
      done
      url=''${url:-$(sed -n 's/^ *url *= *//p' <<<"''${input:-}" | tr -d '"')}
      if [ "$method" = DELETE ] || [[ "$url" == *mode=del_config* ]]; then
        echo "$url" >> "$DELETED"
        body='{}'
      else
        case "$url" in
          ${lib.concatMapStringsSep "\n" (
            url: "*${lib.escapeShellArg url}*) body=${lib.escapeShellArg (builtins.toJSON responses.${url})} ;;"
          ) (lib.sort (a: b: lib.stringLength a > lib.stringLength b) (lib.attrNames responses))}
          *) body='{"id": 1, "Id": "1", "token": "t", "profiles": [{"id": 1, "name": "Any"}]}' ;;
        esac
      fi
      echo "$body"
      if [ -n "''${code:-}" ]; then echo 200; fi
    '';

  deletes =
    name:
    {
      from,
      unit,
      responses,
      expected,
    }:
    pkgs.runCommand "unit-test-${name}"
      {
        nativeBuildInputs = [
          pkgs.jq
          pkgs.gnugrep
        ];
        script = pkgs.writeText "script" (
          from.${unit}.script or "echo '${unit}.service does not exist'; exit 1"
        );
        expected = pkgs.writeText "expected" (lib.concatMapStrings (e: e + "\n") expected);
      }
      ''
        export DELETED=$PWD/deleted
        touch "$DELETED"
        mkdir -p bin secrets
        ln -s ${fakeCurl responses} bin/curl
        export PATH=$PWD/bin:$PATH
        for secret in $(grep -Eoh '/run/(secrets|credentials/[^/]*)/[A-Za-z_-]*' "$script" | sort -u); do
          echo -n secret > "secrets/''${secret##*/}"
        done
        sed -e "s|/nix/store/[^ \"']*/bin/curl|$PWD/bin/curl|g" \
          -e "s|/run/secrets|$PWD/secrets|g" \
          -e "s|/run/credentials/[^/]*|$PWD/secrets|g" \
          -e "s|/run/jellyfin/auth-token|$PWD/secrets/token|g" \
          -e "s|^source /nix/store/.*-jellyfin-auth\$|echo -n token > $PWD/secrets/token|" \
          "$script" > script.sh
        ${pkgs.bash}/bin/bash script.sh > log 2>&1 || {
          echo "FAIL: ${name}: the script failed"
          cat log
          exit 1
        }
        sed -E 's|^https?://[^/]*||; s|apikey=[^&]*&?||' "$DELETED" | sort > actual
        if ! diff <(sort "$expected") actual; then
          echo "FAIL: ${name}: expected the lines marked < to be deleted, and not those marked >. Read docs/adrs/0006-undeclared-items.md"
          cat log
          exit 1
        fi
        echo 'PASS: ${name}' > $out
      '';

  arrResponses = thing: {
    "/${thing}/schema" = [ ];
    "/${thing}" = [
      {
        id = 7;
        name = "By hand";
        path = "/by-hand";
      }
      {
        id = 8;
        name = "Declared";
        path = "/declared";
      }
    ];
  };

  jellyfinLibraries."/Library/VirtualFolders" = [
    {
      Name = "By hand";
      CollectionType = "movies";
      ItemId = "a";
      Locations = [ ];
      LibraryOptions = { };
    }
    {
      Name = "Declared";
      CollectionType = "movies";
      ItemId = "b";
      Locations = [ "declared" ];
      LibraryOptions = { };
    }
    {
      Name = "Collections";
      CollectionType = "boxsets";
      ItemId = "c";
      Locations = [ ];
      LibraryOptions = { };
    }
  ];

  liveTv = {
    "/System/Configuration/livetv" = {
      TunerHosts = [
        {
          Id = "hand";
          Type = "m3u";
          Url = "/by-hand";
        }
        {
          Id = "declared";
          Type = "m3u";
          Url = "/declared";
        }
        {
          Id = "hardware";
          Type = "hdhomerun";
          Url = "http://192.0.2.1";
        }
      ];
      ListingProviders = [
        {
          Id = "hand";
          Type = "xmltv";
          Path = "/by-hand";
        }
        {
          Id = "declared";
          Type = "xmltv";
          Path = "/declared";
        }
        {
          Id = "online";
          Type = "schedulesdirect";
        }
      ];
    };
    "/ScheduledTasks" = [
      {
        Key = "RefreshGuide";
        Id = "refresh";
      }
    ];
  };

  navidromeLibraries."/api/library" = [
    {
      id = 1;
      name = "Music Library";
      path = "/music";
    }
    {
      id = 2;
      name = "Declared";
      path = "/declared";
      defaultNewUsers = true;
    }
    {
      id = 3;
      name = "By hand";
      path = "/by-hand";
    }
  ];

  seerrRadarrs = {
    "/settings/radarr/test" = {
      profiles = [
        {
          id = 1;
          name = "Any";
        }
      ];
      rootFolders = [ ];
      tags = [ ];
    };
    "/settings/radarr" = [
      {
        id = 1;
        name = "Radarr";
      }
      {
        id = 2;
        name = "Radarr Anime";
      }
    ];
  };

  seerrOverrideRules = seerrRadarrs // {
    "/service/radarr/2" = {
      server.id = 2;
      profiles = [
        {
          id = 1;
          name = "Any";
        }
      ];
      rootFolders = [ ];
      tags = [ ];
    };
    "/overrideRule" = [
      {
        id = 7;
        radarrServiceId = 2;
        sonarrServiceId = null;
        users = null;
        genre = "16";
        language = null;
        keywords = null;
        profileId = 1;
        rootFolder = null;
        tags = null;
      }
      {
        id = 8;
        radarrServiceId = 2;
        sonarrServiceId = null;
        users = null;
        genre = "";
        language = "";
        keywords = "210024";
        profileId = 1;
        rootFolder = null;
        tags = null;
      }
    ];
  };

  sabnzbdCategories."mode=get_config".config.categories = [
    { name = "*"; }
    { name = "declared"; }
    { name = "by hand"; }
  ];
in
{
  empty-lists-still-run = assertTest "empty-lists-still-run" (
    lib.all (name: nothing ? ${name}) (
      lib.concatMap (arr: [
        "${arr}-rootfolders"
        "${arr}-downloadclients"
        "${arr}-notifications"
        "${arr}-importlists"
      ]) arrs
      ++ map (arr: "${arr}-releaseprofiles") (lib.remove "lidarr" arrs)
      ++ [
        "prowlarr-downloadclients"
        "prowlarr-notifications"
        "seerr-sonarr"
        "seerr-overriderules"
      ]
    )
    && lib.hasInfix "categories.json" nothing.qbittorrent.preStart
  );
}
// lib.mapAttrs deletes {
  undeclared-root-folders = {
    from = some;
    unit = "radarr-rootfolders";
    responses = arrResponses "rootfolder";
    expected = [ "/api/v3/rootfolder/7" ];
  };
  empty-root-folders = {
    from = nothing;
    unit = "radarr-rootfolders";
    responses = arrResponses "rootfolder";
    expected = [
      "/api/v3/rootfolder/7"
      "/api/v3/rootfolder/8"
    ];
  };
  empty-download-clients = {
    from = nothing;
    unit = "radarr-downloadclients";
    responses = arrResponses "downloadclient";
    expected = [
      "/api/v3/downloadclient/7"
      "/api/v3/downloadclient/8"
    ];
  };
  empty-notifications = {
    from = nothing;
    unit = "radarr-notifications";
    responses = arrResponses "notification";
    expected = [
      "/api/v3/notification/7"
      "/api/v3/notification/8"
    ];
  };
  undeclared-release-profiles = {
    from = some;
    unit = "radarr-releaseprofiles";
    responses = arrResponses "releaseprofile";
    expected = [ "/api/v3/releaseprofile/7" ];
  };
  empty-release-profiles = {
    from = nothing;
    unit = "sonarr-releaseprofiles";
    responses = arrResponses "releaseprofile";
    expected = [
      "/api/v3/releaseprofile/7"
      "/api/v3/releaseprofile/8"
    ];
  };
  undeclared-import-lists = {
    from = some;
    unit = "radarr-importlists";
    responses = arrResponses "importlist" // {
      "/qualityprofile" = [
        {
          id = 1;
          name = "Any";
        }
      ];
      "/tag" = [ ];
    };
    expected = [ "/api/v3/importlist/7" ];
  };
  empty-import-lists = {
    from = nothing;
    unit = "sonarr-importlists";
    responses = arrResponses "importlist";
    expected = [
      "/api/v3/importlist/7"
      "/api/v3/importlist/8"
    ];
  };
  # "None" is built into Lidarr, which refuses to delete it. Lidarr compares names exactly
  undeclared-lidarr-metadata-profiles = {
    from = some;
    unit = "lidarr-metadataprofiles";
    responses."/metadataprofile" = [
      {
        id = 1;
        name = "Standard";
      }
      {
        id = 2;
        name = "None";
      }
      {
        id = 3;
        name = "By hand";
      }
      {
        id = 4;
        name = "None\n";
      }
    ];
    expected = [
      "/api/v1/metadataprofile/3"
      "/api/v1/metadataprofile/4"
    ];
  };
  undeclared-jellyfin-libraries = {
    from = some;
    unit = "jellyfin-libraries";
    responses = jellyfinLibraries;
    expected = [ "/Library/VirtualFolders?name=By%20hand" ];
  };
  empty-jellyfin-libraries = {
    from = nothing;
    unit = "jellyfin-libraries";
    responses = jellyfinLibraries;
    expected = [
      "/Library/VirtualFolders?name=By%20hand"
      "/Library/VirtualFolders?name=Declared"
    ];
  };
  undeclared-live-tv = {
    from = some;
    unit = "jellyfin-livetv";
    responses = liveTv;
    expected = [
      "/LiveTv/ListingProviders?id=hand"
      "/LiveTv/TunerHosts?id=hand"
    ];
  };
  empty-live-tv = {
    from = nothing;
    unit = "jellyfin-livetv";
    responses = liveTv;
    expected = [
      "/LiveTv/ListingProviders?id=declared"
      "/LiveTv/ListingProviders?id=hand"
      "/LiveTv/TunerHosts?id=declared"
      "/LiveTv/TunerHosts?id=hand"
    ];
  };
  undeclared-navidrome-libraries = {
    from = some;
    unit = "navidrome-libraries";
    responses = navidromeLibraries;
    expected = [ "/api/library/3" ];
  };
  empty-navidrome-libraries = {
    from = nothing;
    unit = "navidrome-libraries";
    responses = navidromeLibraries;
    expected = [
      "/api/library/2"
      "/api/library/3"
    ];
  };
  # "Radarr" is part of the declared name "Radarr Anime"
  undeclared-seerr-servers = {
    from = some;
    unit = "seerr-radarr";
    responses = seerrRadarrs;
    expected = [ "/api/v1/settings/radarr/1" ];
  };
  empty-seerr-servers = {
    from = nothing;
    unit = "seerr-radarr";
    responses = seerrRadarrs;
    expected = [
      "/api/v1/settings/radarr/1"
      "/api/v1/settings/radarr/2"
    ];
  };
  # Rule 8 is the declared one, with empty strings where the declared rule has null
  undeclared-seerr-override-rules = {
    from = some;
    unit = "seerr-overriderules";
    responses = seerrOverrideRules;
    expected = [ "/api/v1/overrideRule/7" ];
  };
  empty-seerr-override-rules = {
    from = nothing;
    unit = "seerr-overriderules";
    responses = seerrOverrideRules;
    expected = [
      "/api/v1/overrideRule/7"
      "/api/v1/overrideRule/8"
    ];
  };
  undeclared-sabnzbd-categories = {
    from = some;
    unit = "sabnzbd-categories";
    responses = sabnzbdCategories;
    expected = [ "/api?mode=del_config&section=categories&keyword=by%20hand" ];
  };
  empty-sabnzbd-categories = {
    from = nothing;
    unit = "sabnzbd-categories";
    responses = sabnzbdCategories;
    expected = [
      "/api?mode=del_config&section=categories&keyword=by%20hand"
      "/api?mode=del_config&section=categories&keyword=declared"
    ];
  };
}
