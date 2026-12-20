{
  pkgs,
  lib,
  evalConfig,
  assertTest,
  check,
  ...
}:
let
  # Seerr with a remote Jellyfin, plus whatever the test layers on top
  seerrWith =
    extra:
    evalConfig [
      {
        nixflix = {
          enable = true;
          seerr = {
            enable = true;
            apiKey._secret = "/run/secrets/seerr-api";
            jellyfin = {
              adminUsername = "remoteadmin";
              adminPassword = "remotepassword";
            };
          };
        };
      }
      extra
    ];

  pinchflatOn = {
    nixflix.pinchflat = {
      enable = true;
      selfhosted = true;
    };
  };

  # Shape of Seerr's POST /api/v1/settings/jellyfin/library/sync response
  libraryFixture = pkgs.writeText "seerr-libraries.json" (
    builtins.toJSON [
      {
        id = "1";
        name = "Shows";
        type = "show";
        enabled = false;
      }
      {
        id = "2";
        name = "Movies";
        type = "movie";
        enabled = false;
      }
      {
        id = "3";
        name = "YouTube";
        type = "show";
        enabled = false;
      }
    ]
  );

  # Checks the library selection, and that seerr-libraries really runs it
  librarySelectionTest =
    name: config: expected:
    let
      select = import ../../modules/seerr/librarySelect.nix {
        inherit lib pkgs;
        cfg = config.config.nixflix.seerr;
      };
      serviceScript = pkgs.writeText "seerr-libraries-script" config.config.systemd.services.seerr-libraries.script;
    in
    pkgs.runCommand "unit-test-${name}" { } ''
      # The exact jq selection seerr-library-sync runs, against the fixture
      got=$(${pkgs.jq}/bin/jq -r ${select.args} -f ${select.filter} ${libraryFixture})
      if [ "$got" != ${lib.escapeShellArg expected} ]; then
        echo "FAIL: ${name}: enabled ids are '$got', expected '${expected}'"
        exit 1
      fi
      echo "PASS: ${name}: enabled ids are $got"

      sync=$(grep -o '/nix/store/[^ "]*-seerr-library-sync' ${serviceScript} | head -n1)
      if [ -z "$sync" ] || ! grep -qF -- ${lib.escapeShellArg "-f ${select.filter}"} "$sync" \
        || ! grep -qF -- ${lib.escapeShellArg select.args} "$sync"; then
        echo "FAIL: ${name}: seerr-library-sync does not run the selection filter"
        exit 1
      fi
      echo "PASS: ${name}: seerr-library-sync runs the selection filter"
      echo 'PASS: ${name}' > $out
    '';
in
{
  # Test that seerr generates services with a remote Jellyfin (no local jellyfin)
  seerr-remote-jellyfin =
    let
      config = evalConfig [
        {
          nixflix = {
            enable = true;
            seerr = {
              enable = true;
              apiKey._secret = "/run/secrets/seerr-api";
              jellyfin = {
                adminUsername = "remoteadmin";
                adminPassword = "remotepassword";
              };
            };
          };
        }
      ];
      systemdUnits = config.config.systemd.services;
    in
    assertTest "seerr-remote-jellyfin" (
      systemdUnits ? seerr
      && systemdUnits ? seerr-setup
      && systemdUnits ? seerr-jellyfin
      && systemdUnits ? seerr-libraries
      && systemdUnits ? seerr-users
    );

  # nixflix.seerr drives the 3.5.0+ library endpoints, so a package below that
  # must be caught at eval time rather than as `status=22` from seerr-setup.
  seerr-package-below-minimum-assertion =
    let
      config = evalConfig [
        {
          nixflix = {
            enable = true;
            seerr = {
              enable = true;
              apiKey._secret = pkgs.writeText "seerr-apikey" "seerr-test-key";
              package = pkgs.seerr.overrideAttrs (old: {
                inherit (old) src;
                version = "3.4.1";
              });
            };
          };
        }
      ];
      failed = builtins.filter (a: !a.assertion) config.config.assertions;
    in
    assertTest "seerr-package-below-minimum-assertion" (
      builtins.any (a: lib.hasInfix "requires Seerr 3.5.0 or newer" a.message) failed
    );

  # The nixpkgs nixflix pins must itself satisfy nixflix's minimum.
  seerr-pinned-package-meets-minimum =
    let
      config = evalConfig [
        {
          nixflix = {
            enable = true;
            seerr = {
              enable = true;
              apiKey._secret = pkgs.writeText "seerr-apikey" "seerr-test-key";
            };
          };
        }
      ];
      failed = builtins.filter (a: !a.assertion) config.config.assertions;
    in
    assertTest "seerr-pinned-package-meets-minimum" (
      !(builtins.any (a: lib.hasInfix "requires Seerr 3.5.0 or newer" a.message) failed)
    );

  seerr-exclude-libraries-default-with-pinchflat =
    assertTest "seerr-exclude-libraries-default-with-pinchflat"
      ((seerrWith pinchflatOn).config.nixflix.seerr.jellyfin.excludeLibraries == [ "YouTube" ]);

  seerr-exclude-libraries-default-without-pinchflat =
    assertTest "seerr-exclude-libraries-default-without-pinchflat"
      ((seerrWith { }).config.nixflix.seerr.jellyfin.excludeLibraries == [ ]);

  # enableAllLibraries = true (the default): Shows and Movies stay, YouTube is left out
  seerr-library-sync-skips-youtube =
    librarySelectionTest "seerr-library-sync-skips-youtube" (seerrWith pinchflatOn)
      "1,2";

  seerr-library-sync-without-pinchflat-enables-all =
    librarySelectionTest "seerr-library-sync-without-pinchflat-enables-all" (seerrWith { })
      "1,2,3";

  # libraryFilter matches YouTube by type, the exclusion still wins
  seerr-library-sync-filter-skips-youtube =
    librarySelectionTest "seerr-library-sync-filter-skips-youtube"
      (seerrWith {
        imports = [ pinchflatOn ];
        nixflix.seerr.jellyfin = {
          enableAllLibraries = false;
          libraryFilter.types = [ "show" ];
        };
      })
      "1";

  # Setting the option replaces the default, so YouTube comes back
  seerr-exclude-libraries-override = librarySelectionTest "seerr-exclude-libraries-override" (
    seerrWith
      {
        imports = [ pinchflatOn ];
        nixflix.seerr.jellyfin.excludeLibraries = [ "Movies" ];
      }
  ) "1,3";

  seerr-bind-address =
    let
      bindsToWith =
        extra: bindAddress:
        let
          cfg =
            (seerrWith {
              nixflix.seerr = extra // lib.optionalAttrs (bindAddress != null) { inherit bindAddress; };
            }).config;
        in
        {
          host = cfg.systemd.services.seerr.environment.HOST;
          inherit (cfg.nixflix.seerr) connectionAddress;
        };
      bindsTo = bindsToWith { };
      default = bindsTo null;
      all = bindsTo "0.0.0.0";
      lan = bindsTo "192.168.1.10";
      firewall = bindsToWith { openFirewall = true; } null;
      firewallLan = bindsToWith { openFirewall = true; } "192.168.1.10";
    in
    pkgs.runCommand "unit-test-seerr-bind-address" { } ''
      ${check "default HOST is 127.0.0.1" (default.host == "127.0.0.1")}
      ${check "default connectionAddress is 127.0.0.1" (default.connectionAddress == "127.0.0.1")}
      ${check "0.0.0.0 sets HOST" (all.host == "0.0.0.0")}
      ${check "0.0.0.0 connects via 127.0.0.1" (all.connectionAddress == "127.0.0.1")}
      ${check "LAN IP sets HOST" (lan.host == "192.168.1.10")}
      ${check "LAN IP is the connectionAddress" (lan.connectionAddress == "192.168.1.10")}
      ${check "openFirewall defaults HOST to 0.0.0.0" (firewall.host == "0.0.0.0")}
      ${check "openFirewall connects via 127.0.0.1" (firewall.connectionAddress == "127.0.0.1")}
      ${check "explicit bindAddress overrides openFirewall" (firewallLan.host == "192.168.1.10")}
      echo 'PASS: seerr-bind-address' > $out
    '';

  seerr-ready-targets =
    let
      systemd =
        (seerrWith {
          nixflix = {
            jellyfin = {
              enable = true;
              apiKey = "jellyfin-api-key";
              users.admin = {
                password = "adminpassword";
                policy.isAdministrator = true;
              };
            };
            maintainerr.enable = true;
            radarr = {
              enable = true;
              config.apiKey = "radarr-api-key";
            };
            sonarr = {
              enable = true;
              config.apiKey = "sonarr-api-key";
            };
            notif.discord = {
              webHookUrl = "https://discord.example/api/webhooks/1/nixflix";
              seerr.enable = true;
            };
          };
        }).config.systemd;
      inherit (systemd) services targets;
      waitsFor =
        target: unit: lib.elem "${target}.target" unit.requires && lib.elem "${target}.target" unit.after;
      isPartOf =
        target: unit:
        lib.elem "${target}.target" unit.requiredBy && lib.elem "${target}.target" unit.before;

      # These run before Seerr starts
      prerequisites = [
        "seerr-env"
        "seerr-wait-for-db"
      ];
      setupServices = [
        "seerr-setup"
        "seerr-network"
      ];
      settingsServices = lib.subtractLists (prerequisites ++ setupServices) (
        lib.filter (lib.hasPrefix "seerr-") (lib.attrNames services)
      );
      withoutSeerr =
        (evalConfig [
          {
            nixflix = {
              enable = true;
              jellyfin = {
                enable = true;
                apiKey = "jellyfin-api-key";
                users.admin = {
                  password = "adminpassword";
                  policy.isAdministrator = true;
                };
              };
              maintainerr.enable = true;
            };
          }
        ]).config.systemd.services.maintainerr;
    in
    pkgs.runCommand "unit-test-seerr-ready-targets" { } ''
      ${lib.concatMapStringsSep "\n" (
        name: check "${name} is part of seerr-api-ready" (isPartOf "seerr-api-ready" services.${name})
      ) setupServices}
      ${lib.concatMapStringsSep "\n" (
        name: check "${name} is part of seerr-ready" (isPartOf "seerr-ready" services.${name})
      ) settingsServices}
      ${check "all settings services are covered" (lib.length settingsServices == 7)}
      ${check "seerr-ready follows seerr-api-ready" (waitsFor "seerr-api-ready" targets.seerr-ready)}
      ${lib.concatMapStringsSep "\n"
        (name: check "${name} waits for seerr-api-ready" (waitsFor "seerr-api-ready" services.${name}))
        [
          "seerr-users"
          "seerr-notifications"
        ]
      }
      ${check "no Seerr service waits for its own seerr-ready" (
        lib.all (name: !(lib.elem "seerr-ready.target" services.${name}.after)) (
          setupServices ++ settingsServices
        )
      )}
      ${check "seerr waits for its own API" (
        lib.hasInfix "seerr-wait-for-api" (toString services.seerr.serviceConfig.ExecStartPost)
      )}
      ${check "maintainerr waits for seerr-ready" (waitsFor "seerr-ready" services.maintainerr)}
      ${check "maintainerr ignores the target without Seerr" (
        !(lib.elem "seerr-ready.target" (withoutSeerr.requires ++ withoutSeerr.after))
      )}
      echo 'PASS: seerr-ready-targets' > $out
    '';

  seerr-network-proxy-hostname-assertion =
    let
      fails =
        hostname:
        lib.any (a: !a.assertion && lib.hasInfix "settings.network.proxy.hostname" a.message)
          (seerrWith {
            nixflix.seerr.settings.network.proxy = {
              enabled = true;
              inherit hostname;
            };
          }).config.assertions;
    in
    assertTest "seerr-network-proxy-hostname-assertion" (fails "" && !(fails "proxy.lan"));

  seerr-network-proxy-secret =
    let
      script =
        (seerrWith {
          nixflix.seerr.settings.network.proxy = {
            user._secret = "/run/secrets/seerr-proxy-user";
            password._secret = "/run/secrets/seerr-proxy-password";
          };
        }).config.systemd.services.seerr-network.script;
    in
    assertTest "seerr-network-proxy-secret" (
      lib.hasInfix "--rawfile nixflixSecret0Content /run/secrets/seerr-proxy-password" script
      && lib.hasInfix "--rawfile nixflixSecret1Content /run/secrets/seerr-proxy-user" script
      && lib.hasInfix ''.["proxy"]["password"] = ($nixflixSecret0Content'' script
      && lib.hasInfix ''.["proxy"]["user"] = ($nixflixSecret1Content'' script
    );

  seerr-metadata =
    let
      metadataOf = extra: (seerrWith extra).config.nixflix.seerr.settings.metadata;
      scriptFor =
        metadata:
        pkgs.writeText "seerr-metadata-script"
          (seerrWith { nixflix.seerr.settings = { inherit metadata; }; })
          .config.systemd.services.seerr-metadata.script;

      # Answers GET with $CURRENT and the nth PUT with the nth of $PUT_CODES (or the last), and writes each PUT body to $PUTS
      fakeCurl = pkgs.writeShellScript "fake-curl" ''
        method=GET
        for arg in "$@"; do
          [ "''${previous:-}" = -X ] && method=$arg
          previous=$arg
        done
        if [ "$method" = PUT ]; then
          cat >> "$PUTS"
          echo >> "$PUTS"
          [ -n "''${PUT_TIMES_OUT:-}" ] && exit 28
          n=$(wc -l < "$PUTS")
          echo '{"success": false, "tests": {"tvdb": "failed", "tmdb": "not tested"}}'
          echo "$PUT_CODES" | ${pkgs.gawk}/bin/awk -v n="$n" '{ print (n <= NF ? $n : $NF) }'
        else
          echo "$CURRENT"
        fi
      '';

      run =
        name:
        {
          metadata,
          current,
          putCodes ? [ 200 ],
          putTimesOut ? false,
          succeeds ? true,
          puts,
        }:
        ''
          export CURRENT=${lib.escapeShellArg (builtins.toJSON current)} PUT_CODES=${lib.escapeShellArg (toString putCodes)} PUT_TIMES_OUT=${lib.optionalString putTimesOut "1"}
          export PUTS=$PWD/${name}.puts
          touch "$PUTS"
          sed "s|/nix/store/[^ \"']*/bin/curl|${fakeCurl}|g" ${scriptFor metadata} > ${name}.sh
          if ${pkgs.bash}/bin/bash ${name}.sh > ${name}.log 2>&1; then status=0; else status=1; fi
          if [ "$status" != ${if succeeds then "0" else "1"} ]; then
            echo "FAIL: ${name}: expected the script to ${if succeeds then "succeed" else "fail"}"
            cat ${name}.log
            exit 1
          fi
          expected=${lib.escapeShellArg (builtins.toJSON puts)}
          actual=$(${pkgs.jq}/bin/jq -cs . "$PUTS")
          if [ "$actual" != "$expected" ]; then
            echo "FAIL: ${name}: expected the PUTs $expected, got $actual"
            cat ${name}.log
            exit 1
          fi
          echo "PASS: ${name}"
        '';

      tmdb = {
        tv = "tmdb";
        anime = "tmdb";
      };
      tvdb = {
        tv = "tvdb";
        anime = "tvdb";
      };
    in
    pkgs.runCommand "unit-test-seerr-metadata" { } ''
      ${check "both providers default to The Movie Database, as in Seerr" (metadataOf { } == tmdb)}
      ${check "seerr-metadata is a settings service" (
        lib.elem "seerr-ready.target" (seerrWith { }).config.systemd.services.seerr-metadata.requiredBy
      )}
      ${run "unchanged" {
        metadata = { };
        current = tmdb;
        puts = [ ];
      }}
      ${run "changed" {
        metadata = tvdb;
        current = tmdb;
        puts = [ tvdb ];
      }}
      ${run "only-anime" {
        metadata.anime = "tvdb";
        current = tmdb;
        puts = [
          {
            tv = "tmdb";
            anime = "tvdb";
          }
        ];
      }}
      ${run "provider-blip" {
        metadata = tvdb;
        current = tmdb;
        putCodes = [
          500
          200
        ];
        puts = [
          tvdb
          tvdb
        ];
      }}
      ${run "provider-unreachable" {
        metadata = tvdb;
        current = tmdb;
        putCodes = [ 500 ];
        succeeds = false;
        puts = [
          tvdb
          tvdb
        ];
      }}
      grep -q '"tvdb": "failed"' provider-unreachable.log || {
        echo "FAIL: provider-unreachable: Seerr's test results are not shown"
        cat provider-unreachable.log
        exit 1
      }
      grep -q 'after 2 attempts' provider-unreachable.log || {
        echo "FAIL: provider-unreachable: giving up is not shown"
        cat provider-unreachable.log
        exit 1
      }
      ${run "seerr-times-out" {
        metadata = tvdb;
        current = tmdb;
        putTimesOut = true;
        succeeds = false;
        puts = [
          tvdb
          tvdb
        ];
      }}
      grep -q 'Seerr did not answer' seerr-times-out.log || {
        echo "FAIL: seerr-times-out: the reason is not shown when curl fails"
        cat seerr-times-out.log
        exit 1
      }
      echo 'PASS: seerr-metadata' > $out
    '';

  seerr-admins =
    let
      syncOn = extra: {
        imports = [ extra ];
        nixflix.seerr = {
          jellyfin.apiKey._secret = "/run/secrets/jellyfin-api";
          settings.users.syncJellyfinAdmins = true;
        };
      };
      configWith = extra: (seerrWith extra).config;
      on = configWith (syncOn { });
      off = configWith { };
      service = on.systemd.services.seerr-admins;

      scriptFor =
        defaultPermissions:
        pkgs.writeText "seerr-admins-script"
          (configWith (syncOn {
            nixflix.seerr.settings.users = { inherit defaultPermissions; };
          })).systemd.services.seerr-admins.script;

      # Answers Jellyfin's /Users with $JELLYFIN and Seerr's users from $STATE, applies imports and permission
      # changes to $STATE, and writes every POST to $POSTS
      fakeCurl = pkgs.writeShellScript "fake-curl" ''
        set -euo pipefail
        jq=${pkgs.jq}/bin/jq
        method=GET
        for arg in "$@"; do
          [ "''${previous:-}" = -X ] && method=$arg
          previous=$arg
        done
        url=$previous
        case "$method $url" in
          "GET "*/Users)
            [[ "$*" == *'Authorization: MediaBrowser Token="{{apiKey:trim}}"'* ]] || {
              echo "Jellyfin was called without its API key" >&2
              exit 2
            }
            echo "$JELLYFIN"
            ;;
          "GET "*"/user?take="*)
            $jq '{ results: . }' "$STATE"
            ;;
          "POST "*/import-from-jellyfin)
            body=$(cat)
            echo "{\"import\": $body}" >> "$POSTS"
            $jq --argjson body "$body" --argjson default "$DEFAULT" \
              '. + [$body.jellyfinUserIds | to_entries[] | { id: (100 + .key), permissions: $default, jellyfinUserId: .value }]' \
              "$STATE" > "$STATE.new"
            mv "$STATE.new" "$STATE"
            echo '[]'
            ;;
          "POST "*/settings/permissions)
            id=''${url%/settings/permissions}
            id=''${id##*/}
            body=$(cat)
            echo "{\"user\": $id, \"body\": $body}" >> "$POSTS"
            $jq --argjson id "$id" --argjson body "$body" \
              'map(if .id == $id then .permissions = $body.permissions else . end)' "$STATE" > "$STATE.new"
            mv "$STATE.new" "$STATE"
            echo "$body"
            ;;
          *)
            echo "Unexpected request: $method $url" >&2
            exit 3
            ;;
        esac
      '';

      id = c: lib.concatStrings (lib.genList (_: c) 32);
      jellyfinUser = c: isAdministrator: {
        Id = id c;
        Name = "user-${c}";
        Policy.IsAdministrator = isAdministrator;
      };
      seerrUser = userId: c: permissions: {
        id = userId;
        inherit permissions;
        jellyfinUserId = if c == null then null else id c;
      };

      run =
        name:
        {
          jellyfin,
          seerr,
          defaultPermissions ? 32,
          posts,
        }:
        let
          file = lib.strings.sanitizeDerivationName name;
        in
        ''
          export JELLYFIN=${lib.escapeShellArg (builtins.toJSON jellyfin)} DEFAULT=${toString defaultPermissions}
          export STATE=$PWD/${file}.state POSTS=$PWD/${file}.posts
          echo ${lib.escapeShellArg (builtins.toJSON seerr)} > "$STATE"
          touch "$POSTS"
          sed "s|/nix/store/[^ \"']*/bin/curl|${fakeCurl}|g" ${scriptFor defaultPermissions} > ${file}.sh
          if ! ${pkgs.bash}/bin/bash ${file}.sh > ${file}.log 2>&1; then
            echo "FAIL: ${name}: the script failed"
            cat ${file}.log
            exit 1
          fi
          expected=${lib.escapeShellArg (builtins.toJSON posts)}
          actual=$(${pkgs.jq}/bin/jq -cSs . "$POSTS")
          if [ "$actual" != "$expected" ]; then
            echo "FAIL: ${name}: expected the POSTs $expected, got $actual"
            cat ${file}.log
            exit 1
          fi
          echo "PASS: ${name}"
        '';
    in
    pkgs.runCommand "unit-test-seerr-admins" { } ''
      ${check "seerr-admins is off by default" (!(off.systemd.services ? seerr-admins))}
      ${check "no timer without syncJellyfinAdmins" (!(off.systemd.timers ? seerr-admins))}
      ${check "seerr-admins is a settings service" (lib.elem "seerr-ready.target" service.requiredBy)}
      ${check "seerr-admins runs after the user and Jellyfin settings" (
        lib.all (unit: lib.elem unit service.after && lib.elem unit service.requires) [
          "seerr-users.service"
          "seerr-jellyfin.service"
        ]
      )}
      ${check "seerr-admins does not stay active, so its timer can start it again" (
        !service.serviceConfig.RemainAfterExit
      )}
      ${check "a timer starts seerr-admins" (
        on.systemd.timers.seerr-admins.timerConfig.OnCalendar == "hourly"
        && lib.elem "timers.target" on.systemd.timers.seerr-admins.wantedBy
      )}
      ${check "syncJellyfinAdmins is not sent to the main settings of Seerr" (
        !(lib.hasInfix "syncJellyfinAdmins" on.systemd.services.seerr-users.script)
      )}
      ${check "the Jellyfin API key defaults to the key of the local Jellyfin" (
        (configWith {
          nixflix.jellyfin = {
            enable = true;
            apiKey._secret = "/run/secrets/jellyfin-api";
          };
        }).nixflix.seerr.jellyfin.apiKey._secret == "/run/secrets/jellyfin-api"
      )}
      ${check "syncJellyfinAdmins needs a Jellyfin API key" (
        lib.any (a: !a.assertion && lib.hasInfix "nixflix.seerr.jellyfin.apiKey" a.message)
          (configWith { nixflix.seerr.settings.users.syncJellyfinAdmins = true; }).assertions
      )}
      ${run "Seerr admins that match the Jellyfin administrators are left alone" {
        jellyfin = [
          (jellyfinUser "a" true)
          (jellyfinUser "b" true)
          (jellyfinUser "c" false)
        ];
        seerr = [
          (seerrUser 1 "a" 2)
          (seerrUser 2 "b" 34)
          (seerrUser 3 "c" 32)
        ];
        posts = [ ];
      }}
      ${run "Jellyfin admins are imported and promoted, former ones demoted, the owner skipped" {
        jellyfin = [
          (jellyfinUser "a" false)
          (jellyfinUser "b" true)
          (jellyfinUser "c" false)
          (jellyfinUser "d" true)
          (jellyfinUser "e" false)
        ];
        seerr = [
          (seerrUser 1 "a" 2)
          (seerrUser 2 "b" 32)
          (seerrUser 3 "c" 34)
          (seerrUser 4 null 2)
        ];
        posts = [
          { import.jellyfinUserIds = [ (id "d") ]; }
          {
            user = 2;
            body.permissions = 34;
          }
          {
            user = 3;
            body.permissions = 32;
          }
          {
            user = 100;
            body.permissions = 34;
          }
        ];
      }}
      ${run "a Jellyfin ID that Seerr stores in uppercase with dashes still matches" {
        jellyfin = [ (jellyfinUser "b" true) ];
        seerr = [
          (seerrUser 1 "a" 2)
          {
            id = 2;
            permissions = 32;
            jellyfinUserId = "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB";
          }
        ];
        posts = [
          {
            user = 2;
            body.permissions = 34;
          }
        ];
      }}
      ${run "a demoted user loses the admin bit even when the default permissions include it" {
        defaultPermissions = 34;
        jellyfin = [ (jellyfinUser "c" false) ];
        seerr = [
          (seerrUser 1 "a" 2)
          (seerrUser 3 "c" 2)
        ];
        posts = [
          {
            user = 3;
            body.permissions = 32;
          }
        ];
      }}
      echo 'PASS: seerr-admins' > $out
    '';
}
