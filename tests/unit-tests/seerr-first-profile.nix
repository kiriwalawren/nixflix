{ pkgs, lib, ... }:
let
  firstProfile =
    recyclarr:
    import ../../modules/seerr/firstProfile.nix {
      inherit lib;
      nixflix.recyclarr = {
        enable = true;
        cleanupUnmanagedProfiles.managedProfiles = recyclarr;
      };
    };
  pick =
    recyclarr: anime: profiles:
    "echo '${
      builtins.toJSON { inherit profiles; }
    }' | ${pkgs.jq}/bin/jq ${firstProfile recyclarr anime} | ${pkgs.jq}/bin/jq -r .name";
  expect = name: command: ''
    got=$(${command})
    if [ "$got" != ${lib.escapeShellArg name} ]; then
      echo "FAIL: expected ${name}, got $got"
      exit 1
    fi
  '';
  builtIn = [
    {
      id = 1;
      name = "Any";
    }
    {
      id = 2;
      name = "[Anime] Remux-1080p";
    }
    {
      id = 3;
      name = "HD Bluray + WEB";
    }
  ];
  animeFirst = [
    {
      id = 1;
      name = "[Anime] Remux-1080p";
    }
    {
      id = 2;
      name = "HD-1080p";
    }
  ];
  recyclarr = [
    "HD Bluray + WEB"
    "[Anime] Remux-1080p"
  ];
in
{
  seerr-first-profile = pkgs.runCommand "unit-test-seerr-first-profile" { } ''
    ${expect "HD-1080p" (pick [ ] false animeFirst)}
    ${expect "[Anime] Remux-1080p" (pick [ ] true animeFirst)}
    ${expect "HD Bluray + WEB" (pick recyclarr false builtIn)}
    ${expect "[Anime] Remux-1080p" (pick recyclarr true builtIn)}
    ${expect "Any" (
      pick [ ] true [
        {
          id = 1;
          name = "Any";
        }
      ]
    )}
    ${expect "[Anime] Remux-1080p" (
      pick [ ] false [
        {
          id = 1;
          name = "[Anime] Remux-1080p";
        }
      ]
    )}
    echo 'PASS: seerr-first-profile' > $out
  '';
}
