{
  pkgs,
  lib,
  check,
  evalConfig,
  ...
}:
let
  base = {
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

    navidrome = {
      enable = true;
      users.admin = {
        userName = "admin";
        isAdmin = true;
        password._secret = "/run/secrets/navidrome-admin";
      };
    };
  };

  configWith = overrides: (evalConfig [ { nixflix = lib.recursiveUpdate base overrides; } ]).config;

  withLidarr = configWith { };
  withoutLidarr = configWith { lidarr.enable = false; };
  withExtra = configWith { navidrome.libraries.Extra.path = "/data/media/extra"; };

  multipleRoots = {
    lidarr.mediaDirs = [
      "/data/media/music"
      "/data/media/music-lossless"
    ];
  };
  withMultipleRoots = configWith multipleRoots;

  bindPaths = cfg: cfg.systemd.services.navidrome.serviceConfig.BindPaths;
in
{
  navidrome-libraries = pkgs.runCommand "unit-test-navidrome-libraries" { } ''
    ${check "the default aurral folder beside lidarr gets a library named after it" (
      withLidarr.nixflix.navidrome.settings.MusicFolder == "/data/media/music"
      &&
        lib.mapAttrs (_: l: l.path) withLidarr.nixflix.navidrome.libraries == {
          aurral = "/data/media/aurral";
        }
    )}

    ${check "every lidarr root folder and the aurral folder become libraries" (
      withMultipleRoots.nixflix.navidrome.settings.MusicFolder == "/data/media/music"
      &&
        lib.mapAttrs (_: l: l.path) withMultipleRoots.nixflix.navidrome.libraries == {
          aurral = "/data/media/aurral";
          music-lossless = "/data/media/music-lossless";
        }
    )}

    ${check "extra library paths are bind-mounted into the navidrome sandbox" (
      lib.elem "/data/media/aurral" (bindPaths withLidarr)
    )}

    ${check "aurral without lidarr becomes MusicFolder with no extra library" (
      withoutLidarr.nixflix.navidrome.settings.MusicFolder == "/data/media/music"
      && withoutLidarr.nixflix.navidrome.libraries == { }
    )}

    ${check "user-declared libraries merge with the aurral default" (
      lib.attrNames withExtra.nixflix.navidrome.libraries == [
        "Extra"
        "aurral"
      ]
    )}

    ${check "the libraries service writes each configured path" (
      lib.hasInfix "/data/media/extra" withExtra.systemd.services.navidrome-libraries.script
      && lib.hasInfix "/data/media/aurral" withExtra.systemd.services.navidrome-libraries.script
    )}

    echo 'PASS: navidrome-libraries' > $out
  '';

  navidrome-open-firewall-bind-address =
    let
      firewall = configWith { navidrome.openFirewall = true; };
      explicit = configWith {
        navidrome = {
          openFirewall = true;
          settings.Address = "192.168.1.10";
        };
      };
    in
    pkgs.runCommand "unit-test-navidrome-open-firewall-bind-address" { } ''
      ${check "default Address is 127.0.0.1" (
        withLidarr.services.navidrome.settings.Address == "127.0.0.1"
      )}
      ${check "openFirewall defaults Address to 0.0.0.0" (
        firewall.services.navidrome.settings.Address == "0.0.0.0"
      )}
      ${check "openFirewall opens the Navidrome port" (
        builtins.elem 4533 firewall.networking.firewall.allowedTCPPorts
      )}
      ${check "explicit Address overrides openFirewall" (
        explicit.services.navidrome.settings.Address == "192.168.1.10"
      )}
      echo 'PASS: navidrome-open-firewall-bind-address' > $out
    '';
}
