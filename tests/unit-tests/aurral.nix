{
  pkgs,
  lib,
  check,
  evalConfig,
  evalConfigWith,
  nixpkgs-2026-09-03,
  ...
}:
let
  baseNixflix = {
    enable = true;

    lidarr = {
      enable = true;
      config = {
        hostConfig.password._secret = "/run/secrets/lidarr-pass";
        apiKey._secret = "/run/secrets/lidarr-api";
      };
    };

    aurral = {
      enable = true;
      apiKey._secret = "/run/secrets/aurral-api";
      settings.users.admin = {
        username = "admin";
        role = "admin";
        password._secret = "/run/secrets/aurral-admin";
      };
    };
  };

  # Filtered by message because the bare harness always trips the fileSystems and grub assertions
  failuresWith =
    eval: overrides:
    lib.filter (a: !a.assertion && lib.hasInfix "aurral" (lib.toLower a.message))
      (eval [ { nixflix = lib.recursiveUpdate baseNixflix overrides; } ]).config.assertions;

  aurralFailures = failuresWith evalConfig;

  failuresMatching =
    overrides: needle: lib.filter (a: lib.hasInfix needle a.message) (aurralFailures overrides);

  oidcFailures = aurralFailures { aurral.oidc.enable = true; };

  completeOidc = {
    enable = true;
    issuer = "https://auth.example.com";
    clientId._secret = "/run/secrets/oidc-id";
    clientSecret._secret = "/run/secrets/oidc-secret";
  };

  # This nixpkgs crashes rendering its fileSystems assertion message, so satisfy it instead
  oldFailures = failuresWith (
    modules:
    evalConfigWith nixpkgs-2026-09-03 (
      [
        {
          fileSystems."/" = {
            device = "/dev/null";
            fsType = "ext4";
          };
          boot.loader.grub.enable = false;
        }
      ]
      ++ modules
    )
  );

  aurralConfig =
    overrides: (evalConfig [ { nixflix = lib.recursiveUpdate baseNixflix overrides; } ]).config;

  apiKeyScript = overrides: (aurralConfig overrides).systemd.services.aurral-env.script;

  oidcScript = overrides: (aurralConfig overrides).systemd.services.aurral-oidc-env.script;

  usersService = overrides: (aurralConfig overrides).systemd.services.aurral-users;

  withDownloadClients = {
    prowlarr = {
      enable = true;
      config = {
        hostConfig.password._secret = "/run/secrets/prowlarr-pass";
        apiKey._secret = "/run/secrets/prowlarr-api";
      };
    };
    usenetClients.sabnzbd = {
      enable = true;
      settings.misc = {
        api_key._secret = "/run/secrets/sabnzbd-api";
        nzb_key._secret = "/run/secrets/sabnzbd-nzb";
      };
    };
    slskd = {
      enable = true;
      username._secret = "/run/secrets/slskd-user";
      password._secret = "/run/secrets/slskd-pass";
      apiKey._secret = "/run/secrets/slskd-api";
    };
  };

  withoutApiKey =
    (evalConfig [
      {
        nixflix = baseNixflix // {
          aurral = removeAttrs baseNixflix.aurral [ "apiKey" ];
        };
      }
    ]).config;

  countLines =
    needle: script: lib.length (lib.filter (lib.hasPrefix needle) (lib.splitString "\n" script));

  validApiKey = "0123456789abcdef0123456789abcdef";

  missingServiceAurral = lib.filter (a: lib.hasInfix "provides `services.aurral`" a.message);
in
{
  aurral-assertions = pkgs.runCommand "unit-test-aurral-assertions" { } ''
    ${check "a valid config trips no aurral assertions" (aurralFailures { } == [ ])}

    ${check "no admin user trips the admin assertion" (
      lib.length (
        failuresMatching { aurral.settings.users.admin.role = "user"; } "must have role = \"admin\""
      ) == 1
    )}

    ${check "disabled lidarr trips no aurral assertions" (
      aurralFailures { lidarr.enable = false; } == [ ]
    )}

    ${check "oidc without issuer, clientId and clientSecret trips each assertion" (
      lib.all (field: lib.any (a: lib.hasInfix "nixflix.aurral.oidc.${field}" a.message) oidcFailures) [
        "issuer"
        "clientId"
        "clientSecret"
      ]
    )}

    ${check "complete oidc settings trip no aurral assertions" (
      aurralFailures { aurral.oidc = completeOidc; } == [ ]
    )}

    ${check "an aurral package below 3.1.0 trips the version assertion" (
      lib.length (
        failuresMatching {
          aurral.package = pkgs.aurral.overrideAttrs (old: {
            inherit (old) src;
            version = "3.0.1";
          });
        } "requires Aurral 3.1.0 or newer"
      ) == 1
    )}

    ${check "a plain apiKey shorter than 32 characters trips the length assertion" (
      lib.length (failuresMatching { aurral.apiKey = "too-short"; } "must be at least 32 characters") == 1
    )}

    ${check "a 32 character plain apiKey trips no aurral assertions" (
      aurralFailures { aurral.apiKey = validApiKey; } == [ ]
    )}

    ${check "a secret apiKey trips no aurral assertions" (
      aurralFailures { aurral.apiKey._secret = "/run/secrets/aurral-api"; } == [ ]
    )}

    echo 'PASS: aurral-assertions' > $out
  '';

  aurral-env-file = pkgs.runCommand "unit-test-aurral-env-file" { } ''
    ${check "omitting apiKey fails evaluation" (
      !(builtins.tryEval withoutApiKey.systemd.services.aurral-env.script).success
    )}

    ${check "apiKey writes AURRAL_API_KEY to its env file" (
      lib.hasInfix "AURRAL_API_KEY=$(cat /run/secrets/aurral-api)" (apiKeyScript {
        aurral.apiKey._secret = "/run/secrets/aurral-api";
      })
    )}

    ${check "apiKey and oidc env files are both loaded by aurral" (
      let
        envFiles =
          (aurralConfig {
            aurral.apiKey = validApiKey;
            aurral.oidc = completeOidc;
          }).systemd.services.aurral.serviceConfig.EnvironmentFile;
      in
      lib.elem "/run/aurral/env" envFiles && lib.elem "/run/aurral/api-key.env" envFiles
    )}

    ${check "oidc writes each client variable exactly once and no AURRAL_API_KEY" (
      let
        script = oidcScript { aurral.oidc = completeOidc; };
      in
      countLines "OIDC_CLIENT_ID=" script == 1
      && countLines "OIDC_CLIENT_SECRET=" script == 1
      && countLines "AURRAL_API_KEY=" script == 0
    )}

    echo 'PASS: aurral-env-file' > $out
  '';

  aurral-library-dir = pkgs.runCommand "unit-test-aurral-library-dir" { } ''
    ${check "aurral library root defaults to mediaDir/aurral beside lidarr" (
      (aurralConfig { }).services.aurral.environment.LIBRARY_FOLDER == "/data/media/aurral"
    )}

    ${check "aurral library root defaults to mediaDir/music without lidarr" (
      (aurralConfig { lidarr.enable = false; }).services.aurral.environment.LIBRARY_FOLDER
      == "/data/media/music"
    )}

    ${check "aurral no longer sets the deprecated DOWNLOAD_FOLDER" (
      !((aurralConfig { }).services.aurral.environment ? DOWNLOAD_FOLDER)
    )}

    ${check "jellyfin Music covers the lidarr and aurral folders in one library" (
      let
        cfg = aurralConfig { jellyfin.enable = true; };
      in
      cfg.nixflix.jellyfin.libraries.Music.paths == [
        "/data/media/music"
        "/data/media/aurral"
      ]
      && lib.attrNames (lib.filterAttrs (_: v: v != null) cfg.nixflix.jellyfin.libraries) == [ "Music" ]
    )}

    ${check "jellyfin Music is just the aurral folder without lidarr" (
      (aurralConfig {
        jellyfin.enable = true;
        lidarr.enable = false;
      }).nixflix.jellyfin.libraries.Music.paths == [ "/data/media/music" ]
    )}

    ${check "aurral turns on jellyfin Music real-time monitoring despite lidarr notifications" (
      let
        cfg = aurralConfig { jellyfin.enable = true; };
      in
      cfg.nixflix.notif.jellyfin.lidarr.enable
      && cfg.nixflix.jellyfin.libraries.Music.enableRealtimeMonitor
    )}

    ${check "jellyfin Music real-time monitoring stays off with lidarr notifications and no aurral" (
      !(aurralConfig {
        jellyfin.enable = true;
        aurral.enable = false;
      }).nixflix.jellyfin.libraries.Music.enableRealtimeMonitor
    )}

    ${check "aurral without lidarr leaves the lidarr jellyfin notification off" (
      !(aurralConfig {
        jellyfin.enable = true;
        lidarr.enable = false;
      }).nixflix.notif.jellyfin.lidarr.enable
    )}

    echo 'PASS: aurral-library-dir' > $out
  '';

  aurral-download-clients = pkgs.runCommand "unit-test-aurral-download-clients" { } ''
    ${check "download clients are disabled when their services are off" (
      lib.all
        (
          name:
          let
            svc = (aurralConfig { }).systemd.services."aurral-${name}";
          in
          lib.hasInfix ''"${name}":{"enabled":false}'' svc.script
          &&
            svc.requires == [
              "aurral-api-ready.target"
              "aurral.service"
            ]
        )
        [
          "prowlarr"
          "sabnzbd"
          "slskd"
        ]
    )}

    ${check "enabled download clients are configured after their services" (
      let
        cfg = aurralConfig withDownloadClients;
        svc = name: cfg.systemd.services."aurral-${name}";
      in
      lib.elem "prowlarr-ready.target" (svc "prowlarr").requires
      && !(lib.hasInfix "categories" (svc "prowlarr").script)
      && lib.elem "sabnzbd-ready.target" (svc "sabnzbd").requires
      && lib.hasInfix "--arg category aurral" (svc "sabnzbd").script
      && lib.elem "slskd-ready.target" (svc "slskd").requires
      && lib.hasInfix "http://127.0.0.1:5030" (svc "slskd").script
    )}

    ${check "aurral can write the slskd and SABnzbd download folders" (
      let
        dirs = (aurralConfig withDownloadClients).nixflix.aurral.directories;
      in
      lib.elem "/data/downloads/slskd/complete" dirs && lib.elem "/data/downloads/usenet/complete" dirs
    )}

    ${check "slskd shares the Aurral library without lidarr" (
      (aurralConfig (withDownloadClients // { lidarr.enable = false; }))
      .nixflix.slskd.settings.shares.directories == [ "/data/media/music" ]
    )}

    ${check "slskd shares the Aurral library alongside the Lidarr media dirs" (
      (aurralConfig withDownloadClients).nixflix.slskd.settings.shares.directories == [
        "/data/media/music"
        "/data/media/aurral"
      ]
    )}

    ${check "slskd makes downloads group-writable so aurral can delete imported files" (
      (aurralConfig withDownloadClients)
      .services.slskd.settings.transfers.download.destination.permissions.mode == "664"
    )}

    ${check "SABnzbd gets an aurral category" (
      lib.any (c: c.name == "aurral")
        (aurralConfig withDownloadClients).nixflix.usenetClients.sabnzbd.settings.categories
    )}

    ${check "aurral and slskd default to different ports" (
      let
        cfg = (aurralConfig withDownloadClients).nixflix;
      in
      cfg.aurral.port != cfg.slskd.settings.web.port
    )}

    ${check "an enabled slskd integration without an apiKey trips its assertion" (
      lib.length (
        failuresMatching (lib.recursiveUpdate withDownloadClients {
          slskd.apiKey = null;
        }) "settings.slskd.apiKey"
      ) == 1
    )}

    ${check "configured download clients trip no aurral assertions" (
      aurralFailures withDownloadClients == [ ]
    )}

    echo 'PASS: aurral-download-clients' > $out
  '';

  aurral-users = pkgs.runCommand "unit-test-aurral-users" { } ''
    ${check "users service runs after aurral-api-ready.target and creates users" (
      let
        svc = usersService { };
      in
      lib.elem "aurral-api-ready.target" svc.after
      && lib.elem "aurral-api-ready.target" svc.requires
      && lib.hasInfix "/api/users" svc.script
      && lib.hasInfix "-X POST" svc.script
    )}

    ${check "mutable users are never patched" (!(lib.hasInfix "-X PATCH" (usersService { }).script))}

    ${check "immutable users are patched" (
      lib.hasInfix "-X PATCH" (usersService { aurral.settings.users.admin.mutable = false; }).script
    )}

    ${check "a user without a password trips the password assertion" (
      lib.length (
        failuresMatching {
          aurral.settings.users.listener.role = "user";
        } "Missing: listener"
      ) == 1
    )}

    ${check "mutable users without listenbrainz settings never sign in as themselves" (
      let
        inherit ((usersService { })) script;
      in
      !(lib.hasInfix "/me/listening-history" script)
      && !(lib.hasInfix "/scrobbling/listenbrainz/link" script)
    )}

    ${check "immutable users without listenbrainz settings have them removed" (
      let
        inherit ((usersService { aurral.settings.users.admin.mutable = false; })) script;
      in
      lib.hasInfix "DELETE /scrobbling/listenbrainz/link" script
      && lib.hasInfix "{ listenbrainz: null }" script
    )}

    ${check "a listenbrainz username is set through the listening history of the user" (
      let
        inherit ((usersService { aurral.settings.users.admin.listenbrainz.username = "lbuser"; })) script;
      in
      lib.hasInfix "PATCH /users/me/listening-history" script
      && !(lib.hasInfix "/scrobbling/listenbrainz/link" script)
    )}

    ${check "a secret listenbrainz username is read from its file" (
      let
        inherit
          (
            (usersService {
              aurral.settings.users.admin.listenbrainz.username._secret = "/run/secrets/lb-user";
            })
          )
          script
          ;
      in
      lib.hasInfix "--rawfile usernameContent /run/secrets/lb-user" script
    )}

    ${check "a listenbrainz token links scrobbling and waits for the network" (
      let
        svc = usersService {
          aurral.settings.users.admin.listenbrainz.token._secret = "/run/secrets/lb-token";
        };
      in
      lib.hasInfix "PUT /scrobbling/listenbrainz/link" svc.script
      && lib.hasInfix "--rawfile tokenContent /run/secrets/lb-token" svc.script
      && lib.elem "network-online.target" svc.after
      && lib.elem "network-online.target" svc.wants
    )}

    ${check "a listenbrainz token is retried within the bounded timeout" (
      let
        svc = usersService {
          aurral.settings.users.admin.listenbrainz.token._secret = "/run/secrets/lb-token";
        };
      in
      lib.hasInfix "_nixflix_retry" svc.script
      && lib.hasInfix "--max-time" svc.script
      && svc.serviceConfig.TimeoutStartSec == 120
    )}

    ${check "an immutable token without a username sets the username to the token account" (
      let
        inherit
          (
            (usersService {
              aurral.settings.users.admin = {
                mutable = false;
                listenbrainz.token._secret = "/run/secrets/lb-token";
              };
            })
          )
          script
          ;
      in
      lib.hasInfix "listenbrainz: (.displayName // null)" script
      && !(lib.hasInfix "{ listenbrainz: null }" script)
    )}

    ${check "mutable users only link listenbrainz when it is not connected" (
      let
        lb.listenbrainz.token._secret = "/run/secrets/lb-token";
        mutable = (usersService { aurral.settings.users.admin = lb; }).script;
        immutable =
          (usersService {
            aurral.settings.users.admin = lb // {
              mutable = false;
            };
          }).script;
      in
      lib.hasInfix ".connected" mutable && !(lib.hasInfix ".connected" immutable)
    )}

    ${check "a listenbrainz url without a token trips its assertion" (
      lib.length (
        failuresMatching {
          aurral.settings.users.admin.listenbrainz.url = "https://lb.example.com";
        } "Missing: admin"
      ) == 1
    )}

    ${check "aurral keeps the media group definition" (
      let
        cfg = aurralConfig { };
      in
      cfg.users.groups.media.gid == cfg.nixflix.globals.gids.media
    )}

    echo 'PASS: aurral-users' > $out
  '';

  # nixflix must keep evaluating on a nixpkgs that predates services.aurral
  aurral-nixpkgs-without-services-aurral =
    pkgs.runCommand "unit-test-aurral-nixpkgs-without-services-aurral" { }
      ''
        ${check "nixflix evaluates with aurral disabled" (oldFailures { aurral.enable = false; } == [ ])}

        ${check "enabling aurral trips the services.aurral assertion" (
          lib.length (missingServiceAurral (oldFailures { })) == 1
        )}

        ${check "enabling oidc does not define services.aurral either" (
          lib.length (
            missingServiceAurral (oldFailures {
              aurral.oidc = completeOidc;
            })
          ) == 1
        )}

        echo 'PASS: aurral-nixpkgs-without-services-aurral' > $out
      '';
}
