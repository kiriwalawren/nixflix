{
  pkgs,
  lib,
  evalConfig,
  check,
  ...
}:
let
  arr = port: {
    enable = true;
    config = {
      hostConfig.port = port;
      apiKey._secret = "/run/secrets/api-key";
    };
  };

  evalWith =
    releaseProfiles:
    (evalConfig [
      {
        nixflix = {
          enable = true;
          sonarr = arr 8989 // {
            config = (arr 8989).config // {
              inherit releaseProfiles;
            };
          };
          sonarr-anime = arr 8990;
          radarr = arr 7878;
          lidarr = arr 8686;
        };
      }
    ]).config;

  declared = evalWith [
    {
      name = "No cam rips";
      ignored = [ "CAM" ];
    }
    {
      name = "Anime x265";
      required = [ "x265" ];
      tags = [ "anime" ];
      airDateRestriction = true;
    }
  ];
  inherit (declared.systemd) services;
  script = services.sonarr-releaseprofiles.script;

  duplicates =
    lib.filter (a: !a.assertion && lib.hasInfix "releaseProfiles" a.message)
      (evalWith [
        { name = "Same"; }
        { name = "Same"; }
      ]).assertions;
in
{
  arr-release-profiles = pkgs.runCommand "unit-test-arr-release-profiles" { } ''
    ${check "Sonarr, Sonarr Anime and Radarr get a release profiles service" (
      lib.all (name: services ? ${name}) [
        "sonarr-releaseprofiles"
        "sonarr-anime-releaseprofiles"
        "radarr-releaseprofiles"
      ]
    )}
    ${check "Lidarr has no release profiles service, its profiles have no name" (
      !services ? lidarr-releaseprofiles && !declared.nixflix.lidarr.config ? releaseProfiles
    )}
    ${check "the service is part of sonarr-ready.target" (
      lib.elem "sonarr-ready.target" services.sonarr-releaseprofiles.requiredBy
    )}
    ${check "declared profiles are sent by name" (
      lib.hasInfix "No cam rips" script && lib.hasInfix "Anime x265" script
    )}
    ${check "tags are resolved from their labels" (
      lib.hasInfix "resolve_tag_id" script && lib.hasInfix "anime" script
    )}
    ${check "the tags option is not sent as labels" (!lib.hasInfix ''"tags":["anime"]'' script)}
    ${check "other attributes are sent as they are" (lib.hasInfix ''"airDateRestriction":true'' script)}
    ${check "undeclared profiles are deleted" (lib.hasInfix "DELETE" script)}
    ${check "two profiles with the same name fail the build" (lib.length duplicates == 1)}
    echo 'PASS: arr-release-profiles' > $out
  '';
}
