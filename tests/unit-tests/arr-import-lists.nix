# Runs the generated import lists script against a fake Sonarr API, and checks the requests it sends
{
  pkgs,
  lib,
  evalConfig,
  check,
  ...
}:
let
  token = pkgs.writeText "plex-token" "secret-token\n";

  evalWith =
    importLists:
    (evalConfig [
      {
        nixflix = {
          enable = true;
          sonarr = {
            enable = true;
            mediaDirs = [ "/media/tv" ];
            config = {
              hostConfig.port = 8989;
              apiKey = "key";
              inherit importLists;
            };
          };
          lidarr = {
            enable = true;
            config = {
              hostConfig.port = 8686;
              apiKey = "key";
            };
          };
        };
      }
    ]).config;

  declared = evalWith [
    {
      name = "Watchlist";
      implementationName = "Plex Watchlist";
      accessToken._secret = token;
      qualityProfile = "HD-1080p";
      shouldMonitor = "all";
      tags = [
        "existing"
        "new"
      ];
    }
    {
      name = "Other Sonarr";
      enabled = false;
      implementationName = "Sonarr";
      baseUrl = "http://other:8989";
      qualityProfile = "HD-1080p";
      rootFolderPath = "/media/other";
    }
    {
      name = "Later";
      implementationName = "Sonarr";
      qualityProfile = "Made by Recyclarr";
    }
  ];
  inherit (declared.systemd) services timers;

  failing =
    importLists: map (a: a.message) (lib.filter (a: !a.assertion) (evalWith importLists).assertions);

  responses = {
    "/importlist/schema" = [
      {
        implementationName = "Plex Watchlist";
        implementation = "PlexImport";
        enableAutomaticAdd = false;
        qualityProfileId = 0;
        tags = [ ];
        fields = [
          {
            name = "accessToken";
            value = "";
          }
          {
            name = "signIn";
            value = "startOAuth";
          }
        ];
      }
      {
        implementationName = "Sonarr";
        implementation = "SonarrImport";
        enableAutomaticAdd = false;
        qualityProfileId = 0;
        tags = [ ];
        fields = [
          {
            name = "baseUrl";
            value = "";
          }
          {
            name = "apiKey";
            value = "";
          }
        ];
      }
    ];
    "/importlist" = [
      {
        id = 7;
        name = "By hand";
        fields = [ ];
      }
      {
        id = 8;
        name = "Watchlist";
        implementationName = "Plex Watchlist";
        enableAutomaticAdd = false;
        qualityProfileId = 1;
        tags = [ ];
        fields = [
          {
            name = "accessToken";
            value = "old";
          }
          {
            name = "signIn";
            value = "startOAuth";
          }
        ];
      }
    ];
    "/qualityprofile" = [
      {
        id = 4;
        name = "HD-1080p";
      }
    ];
    "/tag" = [
      {
        id = 2;
        label = "existing";
      }
    ];
  };

  # Answers GETs from `responses`, and writes every other request with its body to $REQUESTS
  fakeCurl = pkgs.writeShellScript "fake-curl" ''
    method=GET
    body=
    for arg in "$@"; do
      case "$previous" in
        -X) method=$arg ;;
        --data-binary) body=$(cat "''${arg#@}") ;;
      esac
      case "$arg" in http*) url=''${arg#http://*/api/v3} ;; esac
      previous=$arg
    done
    if [ "$method" != GET ]; then
      echo "$method $url $body" >> "$REQUESTS"
      [ "$url" = /tag ] && echo '{"id": 9, "label": "new"}'
      exit 0
    fi
    case "$url" in
      ${lib.concatMapStringsSep "\n" (
        url: "${url}) echo ${lib.escapeShellArg (builtins.toJSON responses.${url})} ;;"
      ) (lib.attrNames responses)}
      *) echo "unexpected GET $url" >&2; exit 22 ;;
    esac
  '';

in
{
  arr-import-lists =
    pkgs.runCommand "unit-test-arr-import-lists"
      {
        nativeBuildInputs = [ pkgs.jq ];
        script = pkgs.writeText "script" services.sonarr-importlists.script;
      }
      ''
        ${check "every Starr app with media gets an import lists service" (
          services ? sonarr-importlists && services ? lidarr-importlists
        )}
        ${check "the service runs every hour, so lists whose profile appears later are applied" (
          timers.sonarr-importlists.timerConfig.OnCalendar == "hourly"
          && !services.sonarr-importlists.serviceConfig.RemainAfterExit
        )}
        ${check "the service waits for root folders" (
          lib.elem "sonarr-rootfolders.service" services.sonarr-importlists.after
        )}
        ${check "two lists with the same name fail the build" (
          lib.any (lib.hasInfix "same name") (failing [
            {
              name = "Same";
              implementationName = "Sonarr";
              qualityProfile = "Any";
            }
            {
              name = "Same";
              implementationName = "Sonarr";
              qualityProfile = "Any";
            }
          ])
        )}
        export REQUESTS=$PWD/requests
        touch "$REQUESTS"
        sed "s|/nix/store/[^ \"']*/bin/curl|${fakeCurl}|g" "$script" > script.sh
        ${pkgs.bash}/bin/bash script.sh > log 2>&1 || { echo "FAIL: the script failed"; cat log; exit 1; }

        body() { sed -n "s|^$1 ||p" "$REQUESTS"; }
        expect() {
          if ! eval "$2" >/dev/null; then echo "FAIL: $1"; cat "$REQUESTS"; cat log; exit 1; fi
          echo "PASS: $1"
        }
        field() { jq -r --arg n "$1" '.fields[] | select(.name == $n) | .value'; }
        UPDATED=$(body "PUT /importlist/8?forceSave=true")
        CREATED=$(body "POST /importlist?forceSave=true")

        expect "the undeclared list is deleted, and nothing else" '[ "$(grep ^DELETE "$REQUESTS")" = "DELETE /importlist/7 " ]'
        expect "the existing list is updated in place" '[ -n "$UPDATED" ]'
        expect "the secret is read from its file, without its newline" '[ "$(echo "$UPDATED" | field accessToken)" = secret-token ]'
        expect "an attribute that is not a schema field sets the property" 'echo "$UPDATED" | jq -e ".shouldMonitor == \"all\""'
        expect "a list is enabled by default" 'echo "$UPDATED" | jq -e ".enableAutomaticAdd == true"'
        expect "a list can be disabled" 'echo "$CREATED" | jq -e ".enableAutomaticAdd == false"'
        expect "the quality profile is resolved by name" 'echo "$UPDATED" | jq -e ".qualityProfileId == 4"'
        expect "tags are resolved by label, and missing ones are created" 'echo "$UPDATED" | jq -e ".tags == [2, 9]" && grep -qx "POST /tag {\"label\":\"new\"}" "$REQUESTS"'
        expect "the root folder defaults to the first media dir" 'echo "$UPDATED" | jq -e ".rootFolderPath == \"/media/tv\""'
        expect "a new list starts from its schema" 'echo "$CREATED" | jq -e ".name == \"Other Sonarr\" and .implementation == \"SonarrImport\"" && [ "$(echo "$CREATED" | field baseUrl)" = http://other:8989 ]'
        expect "a list with an explicit root folder keeps it" 'echo "$CREATED" | jq -e ".rootFolderPath == \"/media/other\""'
        expect "a list whose profile does not exist yet is skipped, with a warning" '! grep -q Later "$REQUESTS" && grep -q "skipping import list Later" log'
        echo 'PASS: arr-import-lists' > $out
      '';
}
