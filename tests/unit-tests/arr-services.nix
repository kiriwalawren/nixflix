{
  pkgs,
  lib,
  evalConfig,
  assertTest,
  check,
  ...
}:
{
  arr-service-hardening =
    let
      names = [
        "sonarr"
        "sonarr-anime"
        "radarr"
        "radarr-anime"
        "prowlarr"
        "lidarr"
      ];
      config = evalConfig [
        {
          nixflix = {
            enable = true;
          }
          // lib.genAttrs names (name: {
            enable = true;
            config.apiKey._secret = "/run/${name}-api";
          });
        }
      ];
      hardened =
        name:
        let
          cfg = config.config.systemd.services.${name}.serviceConfig;
        in
        cfg.NoNewPrivileges
        && cfg.CapabilityBoundingSet == ""
        && cfg.AmbientCapabilities == ""
        && cfg.PrivateDevices
        && cfg.ProtectSystem == "full"
        && cfg.ProtectControlGroups
        && cfg.ProtectKernelTunables
        && cfg.ProtectKernelModules
        && cfg.ProtectKernelLogs
        && cfg.UMask == "0002";
    in
    assertTest "arr-service-hardening" (lib.all hardened names);

  # Test that nixflix.sonarr options generate correct systemd units
  sonarr-service-generation =
    let
      config = evalConfig [
        {
          nixflix = {
            enable = true;
            sonarr = {
              enable = true;
              user = "testuser";
              config = {
                hostConfig = {
                  port = 8989;
                  username = "admin";
                  password._secret = "/run/secrets/sonarr-pass";
                };
                apiKey._secret = "/run/secrets/sonarr-api";
                rootFolders = [ { path = "/media/tv"; } ];
              };
            };
          };
        }
      ];
      systemdUnits = config.config.systemd.services;
      hasAllServices =
        systemdUnits ? sonarr && systemdUnits ? sonarr-setup && systemdUnits ? sonarr-rootfolders;
    in
    assertTest "sonarr-service-generation" hasAllServices;

  # Test that nixflix.sonarr-anime options generate correct systemd units
  sonarr-anime-service-generation =
    let
      config = evalConfig [
        {
          nixflix = {
            enable = true;
            sonarr-anime = {
              enable = true;
              user = "testuser";
              config = {
                hostConfig = {
                  port = 8990;
                  username = "admin";
                  password._secret = "/run/secrets/sonarr-pass";
                };
                apiKey._secret = "/run/secrets/sonarr-api";
                rootFolders = [ { path = "/media/anime"; } ];
              };
            };
          };
        }
      ];
      systemdUnits = config.config.systemd.services;
      hasAllServices =
        systemdUnits ? sonarr-anime
        && systemdUnits ? sonarr-anime-setup
        && systemdUnits ? sonarr-anime-rootfolders;
    in
    assertTest "sonarr-anime-service-generation" hasAllServices;

  # Test that radarr options generate correct systemd units
  radarr-service-generation =
    let
      config = evalConfig [
        {
          nixflix = {
            enable = true;
            radarr = {
              enable = true;
              user = "testuser";
              config = {
                hostConfig = {
                  port = 7878;
                  username = "admin";
                  password._secret = "/run/secrets/radarr-pass";
                };
                apiKey._secret = "/run/secrets/radarr-api";
                rootFolders = [ { path = "/media/movies"; } ];
              };
            };
          };
        }
      ];
      systemdUnits = config.config.systemd.services;
      hasAllServices =
        systemdUnits ? radarr && systemdUnits ? radarr-setup && systemdUnits ? radarr-rootfolders;
    in
    assertTest "radarr-service-generation" hasAllServices;

  # Test that nixflix.radarr-anime options generate correct systemd units
  radarr-anime-service-generation =
    let
      config = evalConfig [
        {
          nixflix = {
            enable = true;
            radarr-anime = {
              enable = true;
              user = "testuser";
              config = {
                hostConfig = {
                  port = 7879;
                  username = "admin";
                  password._secret = "/run/secrets/radarr-pass";
                };
                apiKey._secret = "/run/secrets/radarr-api";
                rootFolders = [ { path = "/media/movies-anime"; } ];
              };
            };
          };
        }
      ];
      systemdUnits = config.config.systemd.services;
      hasAllServices =
        systemdUnits ? radarr-anime
        && systemdUnits ? radarr-anime-setup
        && systemdUnits ? radarr-anime-rootfolders;
    in
    assertTest "radarr-anime-service-generation" hasAllServices;

  # Test that prowlarr with indexers generates correct systemd units
  prowlarr-service-generation =
    let
      config = evalConfig [
        {
          nixflix = {
            enable = true;
            prowlarr = {
              enable = true;
              config = {
                hostConfig = {
                  port = 9696;
                  username = "admin";
                  password._secret = "/run/secrets/prowlarr-pass";
                };
                apiKey._secret = "/run/secrets/prowlarr-api";
                indexers = [
                  {
                    name = "1337x";
                    apiKey._secret = "/run/secrets/1337x-api";
                  }
                  {
                    name = "My Tracker";
                    schemaName = "Generic Torznab";
                    trackerId._secret = "/run/secrets/tracker-id";
                  }
                  {
                    name = "Other Tracker";
                    schemaName = "Generic Torznab";
                    baseUrl = "http://127.0.0.1:9117/other";
                  }
                ];
              };
            };
          };
        }
      ];
      systemdUnits = config.config.systemd.services;
      indexersScript = systemdUnits.prowlarr-indexers.script;
    in
    pkgs.runCommand "unit-test-prowlarr-service-generation" { } ''
      ${check "prowlarr services are generated" (
        systemdUnits ? prowlarr && systemdUnits ? prowlarr-setup && systemdUnits ? prowlarr-indexers
      )}
      ${check "schemaName is used for schema lookup" (
        lib.hasInfix "--arg name 'Generic Torznab' '.[] | select(.name == $name)" indexersScript
      )}
      ${check "display names are applied to indexers from the same schema" (
        lib.hasInfix "--arg name 'My Tracker' '.name = $name" indexersScript
        && lib.hasInfix "--arg name 'Other Tracker' '.name = $name" indexersScript
      )}
      ${check "secrets are read at runtime" (
        lib.hasInfix "--rawfile nixflixSecret1Content /run/secrets/1337x-api" indexersScript
        && lib.hasInfix "--rawfile nixflixSecret0Content /run/secrets/tracker-id" indexersScript
      )}
      echo 'PASS: prowlarr-service-generation' > $out
    '';

  # Test that prowlarr with indexers generates correct systemd units
  sabnzbd-service-generation =
    let
      config = evalConfig [
        {
          nixflix = {
            enable = true;
            usenetClients.sabnzbd = {
              enable = true;
              downloadsDir = "/downloads/usenet";
              settings = {
                misc = {
                  api_key._secret = pkgs.writeText "sabnzbd-apikey" "testapikey123456789abcdef";
                  nzb_key._secret = pkgs.writeText "sabnzbd-nzbkey" "testnzbkey123456789abcdef";
                  port = 8080;
                  host = "127.0.0.1";
                  url_base = "/sabnzbd";
                  ignore_samples = true;
                  direct_unpack = false;
                  article_tries = 5;
                };
                servers = [
                  {
                    name = "TestServer";
                    host = "news.example.com";
                    port = 563;
                    username._secret = pkgs.writeText "eweka-username" "testuser";
                    password._secret = pkgs.writeText "eweka-password" "testpass123";
                    connections = 10;
                    ssl = true;
                    priority = 0;
                  }
                ];
                categories = [
                  {
                    name = "tv";
                    dir = "tv";
                    priority = 0;
                    pp = 3;
                    script = "None";
                  }
                  {
                    name = "movies";
                    dir = "movies";
                    priority = 1;
                    pp = 2;
                    script = "None";
                  }
                ];
              };
            };
          };
        }
      ];
      systemdUnits = config.config.systemd.services;
      hasAllServices = systemdUnits ? sabnzbd;
    in
    assertTest "sabnzbd-service-generation" hasAllServices;

  sabnzbd-category-dirs =
    let
      config = evalConfig [
        {
          nixflix = {
            enable = true;
            usenetClients.sabnzbd = {
              enable = true;
              downloadsDir = "/downloads/usenet";
              settings = {
                misc = {
                  api_key._secret = pkgs.writeText "sabnzbd-apikey" "testapikey123456789abcdef";
                  nzb_key._secret = pkgs.writeText "sabnzbd-nzbkey" "testnzbkey123456789abcdef";
                };
                categories = [
                  {
                    name = "tv";
                    dir = "tv";
                  }
                  {
                    name = "books";
                    dir = "/srv/books";
                  }
                  {
                    name = "movies";
                    dir = "movies*";
                  }
                  { name = "*"; }
                ];
              };
            };
          };
        }
      ];
      sabnzbd = config.config.nixflix.usenetClients.sabnzbd;
      tmpfiles = config.config.systemd.tmpfiles.settings."10-sabnzbd";
      relativeDir = tmpfiles."${sabnzbd.settings.misc.complete_dir}/tv".d or null;
    in
    pkgs.runCommand "unit-test-sabnzbd-category-dirs" { } ''
      ${check "relative category dir is created under complete_dir" (relativeDir != null)}
      ${check "category dir is owned by sabnzbd" (
        relativeDir.user == sabnzbd.user && relativeDir.group == sabnzbd.group
      )}
      ${check "absolute category dir is created as is" (tmpfiles ? "/srv/books")}
      ${check "trailing * is stripped like SABnzbd does" (
        tmpfiles ? "${sabnzbd.settings.misc.complete_dir}/movies"
        && !(tmpfiles ? "${sabnzbd.settings.misc.complete_dir}/movies*")
      )}
      ${check "category without dir adds no entry" (
        !(tmpfiles ? "${sabnzbd.settings.misc.complete_dir}/")
      )}

      echo 'PASS: sabnzbd-category-dirs' > $out
    '';

  download-clients-no-reverse-proxy =
    let
      config = evalConfig [
        {
          nixflix = {
            enable = true;
            nginx.enable = false;

            radarr = {
              enable = true;
              config = {
                hostConfig = {
                  port = 7878;
                  username = "admin";
                  password._secret = "/run/secrets/radarr-pass";
                };
                apiKey._secret = "/run/secrets/radarr-api";
                rootFolders = [ { path = "/media/movies"; } ];
              };
            };

            usenetClients.sabnzbd = {
              enable = true;
              settings.misc = {
                api_key._secret = pkgs.writeText "sabnzbd-apikey" "testapikey123456789abcdef";
                nzb_key._secret = pkgs.writeText "sabnzbd-nzbkey" "testnzbkey123456789abcdef";
                port = 8080;
                url_base = "/sabnzbd";
              };
            };

            downloadarr.sabnzbd = {
              removeCompletedDownloads = false;
              removeFailedDownloads = true;
              priority = 1;
            };
          };
        }
      ];
      radarrCfg = config.config.nixflix.radarr;
      sabnzbdCfg = config.config.nixflix.usenetClients.sabnzbd;
      downloadClientsService = config.config.systemd.services."radarr-downloadclients";
    in
    pkgs.runCommand "unit-test-download-clients-no-reverse-proxy" { } ''
      ${check "radarr bindAddress is 127.0.0.1 when nginx is disabled" (
        radarrCfg.config.hostConfig.bindAddress == "127.0.0.1"
      )}
      ${check "radarr connectionAddress is 127.0.0.1 (not 0.0.0.0)" (
        radarrCfg.connectionAddress == "127.0.0.1"
      )}
      ${check "sabnzbd connectionAddress is 127.0.0.1 (not 0.0.0.0)" (
        sabnzbdCfg.connectionAddress == "127.0.0.1"
      )}
      ${check "radarr-downloadclients script uses connectionAddress" (
        lib.hasInfix "127.0.0.1" downloadClientsService.script
      )}
      ${check "radarr-downloadclients script does not use 0.0.0.0" (
        !lib.hasInfix "0.0.0.0" downloadClientsService.script
      )}
      ${check "radarr-downloadclients script uses connectionAddress" (
        lib.hasInfix "127.0.0.1" downloadClientsService.script
      )}
      ${check "radarr-downloadclients script does not use 0.0.0.0" (
        !lib.hasInfix "0.0.0.0" downloadClientsService.script
      )}
      ${check "apply_field_overrides merges top-level overrides (enable, freeform properties)" (
        lib.hasInfix ". + \$overrides" downloadClientsService.script
      )}
      ${check "sabnzbd download client enable is passed through as a top-level override" (
        lib.hasInfix ''"enable":true'' downloadClientsService.script
      )}
      ${check
        "sabnzbd freeform properties (removeCompletedDownloads/removeFailedDownloads/priority) are passed through"
        (
          lib.hasInfix ''"removeCompletedDownloads":false'' downloadClientsService.script
          && lib.hasInfix ''"removeFailedDownloads":true'' downloadClientsService.script
          && lib.hasInfix ''"priority":1'' downloadClientsService.script
        )
      }
      echo 'PASS: download-clients-no-reverse-proxy' > $out
    '';

  downloadarr-qbittorrent-username =
    let
      mkConfig =
        serverConfig:
        evalConfig [
          {
            nixflix = {
              enable = true;
              torrentClients.qbittorrent = {
                enable = true;
                password = "test123";
                inherit serverConfig;
              };
            };
          }
        ];
      defaultConfig = (mkConfig { }).config;
      defaultUsername = defaultConfig.nixflix.downloadarr.qbittorrent.username;
      customUsername =
        (mkConfig { Preferences.WebUI.Username = "custom"; })
        .config.nixflix.downloadarr.qbittorrent.username;
    in
    pkgs.runCommand "unit-test-downloadarr-qbittorrent-username" { } ''
      ${check "qbittorrent username defaults to admin when WebUI.Username is unset" (
        defaultUsername == "admin"
      )}
      ${check "qbittorrent serverConfig WebUI.Username defaults to admin" (
        defaultConfig.services.qbittorrent.serverConfig.Preferences.WebUI.Username == "admin"
      )}
      ${check "qbittorrent username follows serverConfig WebUI.Username" (customUsername == "custom")}
      echo 'PASS: downloadarr-qbittorrent-username' > $out
    '';

  downloadarr-prowlarr-category-mappings =
    let
      mkArr = port: {
        enable = true;
        config = {
          hostConfig = {
            inherit port;
            username = "admin";
            password._secret = "/run/secrets/arr-pass";
          };
          apiKey._secret = "/run/secrets/arr-api";
        };
      };
      config = evalConfig [
        {
          nixflix = {
            enable = true;
            prowlarr = mkArr 9696;
            sonarr = mkArr 8989;
            sonarr-anime = mkArr 8990;
            radarr = mkArr 7878;
            radarr-anime = mkArr 7879;
            torrentClients.qbittorrent = {
              enable = true;
              password = "test123";
            };
            downloadarr.qbittorrent.categories.radarr = "movies";
          };
        }
      ];
      units = config.config.systemd.services;
      prowlarrScript = units.prowlarr-downloadclients.script;
      radarrScript = units.radarr-downloadclients.script;
      expected = builtins.toJSON [
        {
          clientCategory = "sonarr-anime";
          categories = [ 5070 ];
        }
        {
          clientCategory = "sonarr";
          categories = [ 5000 ];
        }
        {
          clientCategory = "radarr-anime";
          categories = [ 2070 ];
        }
        {
          clientCategory = "movies";
          categories = [ 2000 ];
        }
      ];
    in
    pkgs.runCommand "unit-test-downloadarr-prowlarr-category-mappings" { } ''
      ${check "prowlarr client gets mappings for enabled services, anime first, using client categories" (
        lib.hasInfix ''"categories":${expected}'' prowlarrScript
      )}
      ${check "prowlarr client keeps its own category" (
        lib.hasInfix ''"category":"prowlarr"'' prowlarrScript
      )}
      ${check "mapping options are not sent to any service" (
        !lib.hasInfix "prowlarrCategoryMappings" prowlarrScript
        && !lib.hasInfix "prowlarrCategoryMappings" radarrScript
      )}
      ${check "non-prowlarr services get no mapped categories" (
        !lib.hasInfix "clientCategory" radarrScript
      )}
      echo 'PASS: downloadarr-prowlarr-category-mappings' > $out
    '';

  # LoadCredential replaces the old -env root service; verify the generated unit
  arr-load-credential =
    let
      config = evalConfig [
        {
          nixflix = {
            enable = true;
            sonarr = {
              enable = true;
              config = {
                apiKey._secret = "/run/secrets/sonarr-api";
                hostConfig = {
                  port = 8989;
                  username = "admin";
                  password._secret = "/run/secrets/sonarr-pass";
                };
              };
            };
          };
        }
      ];
      services = config.config.systemd.services;
      svc = services.sonarr.serviceConfig;
    in
    pkgs.runCommand "unit-test-arr-load-credential" { } ''
      ${check "sonarr-env service no longer exists" (!services ? sonarr-env)}
      ${check "LoadCredential set for secret-ref apiKey" (
        builtins.elem "apiKey:/run/secrets/sonarr-api" svc.LoadCredential
      )}
      ${check "no EnvironmentFile" (!svc ? EnvironmentFile)}
      echo 'PASS: arr-load-credential' > $out
    '';

  # lidarr metadata/quality profile assertions: at least one profile must be present
  lidarr-qualityprofiles-empty-assertion =
    let
      result = builtins.tryEval (
        let
          config = evalConfig [
            {
              nixflix = {
                enable = true;
                lidarr = {
                  enable = true;
                  config.qualityProfiles = [ ];
                };
              };
            }
          ];
        in
        config.config.system.build.toplevel.drvPath
      );
    in
    assertTest "lidarr-qualityprofiles-empty-assertion" (!result.success);

  lidarr-metadataprofiles-empty-assertion =
    let
      result = builtins.tryEval (
        let
          config = evalConfig [
            {
              nixflix = {
                enable = true;
                lidarr = {
                  enable = true;
                  config.metadataProfiles = [ ];
                };
              };
            }
          ];
        in
        config.config.system.build.toplevel.drvPath
      );
    in
    assertTest "lidarr-metadataprofiles-empty-assertion" (!result.success);

  # Lidarr compares the name exactly, so only "None" is reserved
  lidarr-metadataprofiles-none-assertion =
    let
      failedWith =
        name:
        builtins.any (a: !a.assertion && lib.hasInfix "named \"None\"" a.message)
          (evalConfig [
            {
              nixflix = {
                enable = true;
                lidarr = {
                  enable = true;
                  config = {
                    apiKey = "key";
                    metadataProfiles = [ { inherit name; } ];
                  };
                };
              };
            }
          ]).config.assertions;
    in
    assertTest "lidarr-metadataprofiles-none-assertion" (
      failedWith "None" && !(failedWith "none") && !(failedWith "Standard")
    );

  app-user-uids =
    let
      inherit (evalConfig [ (import ../lib/all-apps.nix { inherit lib; }) ]) config;
      inherit (config.users) users;
    in
    assertTest "app-user-uids" (
      lib.all (name: users ? ${name} -> users.${name}.uid == config.nixflix.globals.uids.${name}) (
        lib.attrNames config.nixflix.globals.uids
      )
    );

  # Data dirs hold API keys (config.xml, settings.json, databases), so no
  # other local user may enter them.
  state-dirs-private =
    let
      config = evalConfig [
        {
          nixflix = {
            enable = true;
            radarr = {
              enable = true;
              config.apiKey._secret = "/run/secrets/radarr-api";
            };
            sonarr = {
              enable = true;
              config.apiKey._secret = "/run/secrets/sonarr-api";
            };
            prowlarr = {
              enable = true;
              config.apiKey._secret = "/run/secrets/prowlarr-api";
            };
            seerr = {
              enable = true;
              apiKey._secret = "/run/secrets/seerr-api";
              jellyfin = {
                adminUsername = "admin";
                adminPassword = "password";
              };
            };
            maintainerr.enable = true;
          };
        }
      ];
      cfg = config.config;
      inherit (cfg.systemd.tmpfiles) settings;
      mode = svc: dir: settings."10-${svc}".${dir}.d.mode;
    in
    pkgs.runCommand "unit-test-state-dirs-private" { } ''
      ${check "radarr dataDir 0700" (mode "radarr" cfg.nixflix.radarr.dataDir == "0700")}
      ${check "sonarr dataDir 0700" (mode "sonarr" cfg.nixflix.sonarr.dataDir == "0700")}
      ${check "prowlarr dataDir 0700" (mode "prowlarr" cfg.nixflix.prowlarr.dataDir == "0700")}
      ${check "seerr dataDir 0700" (mode "seerr" cfg.nixflix.seerr.dataDir == "0700")}
      ${check "maintainerr dataDir 0700" (mode "maintainerr" cfg.nixflix.maintainerr.dataDir == "0700")}
      echo 'PASS: state-dirs-private' > $out
    '';

  open-firewall-bind-address =
    let
      configWith =
        extra:
        (evalConfig [
          {
            nixflix = {
              enable = true;
              radarr = {
                enable = true;
                openFirewall = true;
                config.apiKey._secret = "/run/secrets/radarr-api";
              }
              // extra;
              usenetClients.sabnzbd = {
                enable = true;
                openFirewall = true;
                settings.misc = {
                  api_key._secret = pkgs.writeText "sabnzbd-apikey" "testapikey123456789abcdef";
                  nzb_key._secret = pkgs.writeText "sabnzbd-nzbkey" "testnzbkey123456789abcdef";
                };
              };
            };
          }
        ]).config;
      cfg = configWith { };
      explicit = configWith { config.hostConfig.bindAddress = "192.168.1.10"; };
    in
    pkgs.runCommand "unit-test-open-firewall-bind-address" { } ''
      ${check "radarr openFirewall defaults bindAddress to 0.0.0.0" (
        cfg.nixflix.radarr.config.hostConfig.bindAddress == "0.0.0.0"
      )}
      ${check "radarr openFirewall connects via 127.0.0.1" (
        cfg.nixflix.radarr.connectionAddress == "127.0.0.1"
      )}
      ${check "explicit radarr bindAddress overrides openFirewall" (
        explicit.nixflix.radarr.config.hostConfig.bindAddress == "192.168.1.10"
      )}
      ${check "sabnzbd openFirewall defaults host to 0.0.0.0" (
        cfg.nixflix.usenetClients.sabnzbd.settings.misc.host == "0.0.0.0"
      )}
      ${check "sabnzbd openFirewall connects via 127.0.0.1" (
        cfg.nixflix.usenetClients.sabnzbd.connectionAddress == "127.0.0.1"
      )}
      echo 'PASS: open-firewall-bind-address' > $out
    '';

  wildcard-bind-api-address =
    let
      cfg =
        (evalConfig [
          {
            nixflix = {
              enable = true;
              radarr = {
                enable = true;
                openFirewall = true;
                mediaDirs = [ "/media/movies" ];
                config.apiKey._secret = "/run/secrets/radarr-api";
              };
              lidarr = {
                enable = true;
                openFirewall = true;
                mediaDirs = [ "/media/music" ];
                config.apiKey._secret = "/run/secrets/lidarr-api";
              };
            };
          }
        ]).config;
      units = lib.filterAttrs (
        name: _: lib.hasPrefix "radarr" name || lib.hasPrefix "lidarr" name
      ) cfg.systemd.services;
      apiScripts = lib.filter (lib.hasInfix "BASE_URL") (
        lib.mapAttrsToList (_: unit: unit.script or "") units
      );
      waitScripts = lib.filter (lib.hasSuffix "-wait-for-api") (
        lib.unique (
          lib.concatMap (
            unit:
            map toString (
              lib.toList (unit.serviceConfig.ExecStartPre or [ ])
              ++ lib.toList (unit.serviceConfig.ExecStartPost or [ ])
            )
          ) (lib.attrValues units)
        )
      );
    in
    pkgs.runCommand "unit-test-wildcard-bind-api-address" { } ''
      ${check "radarr binds to 0.0.0.0" (cfg.nixflix.radarr.config.hostConfig.bindAddress == "0.0.0.0")}
      ${check "radarr-setup still writes the 0.0.0.0 bind address" (
        lib.hasInfix "0.0.0.0" units.radarr-setup.script
      )}
      ${check "API scripts are generated" (apiScripts != [ ])}
      ${check "wait-for-api scripts are generated" (waitScripts != [ ])}
      ${check "no API script calls the wildcard address" (
        lib.all (script: !lib.hasInfix "http://0.0.0.0" script) apiScripts
      )}
      ${check "radarr-setup calls 127.0.0.1" (
        lib.hasInfix "http://127.0.0.1:7878" units.radarr-setup.script
      )}
      ${check "lidarr-qualityprofiles calls 127.0.0.1" (
        lib.hasInfix "http://127.0.0.1:8686" units.lidarr-qualityprofiles.script
      )}
      for script in ${lib.escapeShellArgs waitScripts}; do
        if grep -q 'http://0\.0\.0\.0' "$script"; then
          echo "FAIL: $script calls the wildcard address" && exit 1
        fi
        if ! grep -q 'http://127\.0\.0\.1' "$script"; then
          echo "FAIL: $script does not call 127.0.0.1" && exit 1
        fi
      done
      echo 'PASS: wait-for-api scripts call 127.0.0.1'
      echo 'PASS: wildcard-bind-api-address' > $out
    '';
}
