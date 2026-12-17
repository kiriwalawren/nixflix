{
  lib,
  evalConfig,
  assertTest,
  ...
}:
let
  everyApp = {
    imports = [ (import ../lib/all-apps.nix { inherit lib; }) ];
    nixflix.navidrome.plugins.lyrics.enable = true;
  };
  renameErrors =
    modules:
    lib.filter (
      assertion: !assertion.assertion && lib.hasPrefix "Nixflix renamed" assertion.message
    ) (evalConfig modules).config.assertions;

  inherit (evalConfig [ everyApp ]) config;
  oldNames = map (lib.removeSuffix ".service") (
    lib.concatMap (service: service.aliases) (
      lib.attrValues (
        lib.filterAttrs (
          name: _:
          lib.any (app: name == app || lib.hasPrefix "${app}-" name) [
            "aurral"
            "jellyfin"
            "lidarr"
            "maintainerr"
            "navidrome"
            "prowlarr"
            "radarr"
            "seerr"
            "sonarr"
          ]
        ) config.systemd.services
      )
    )
  );
in
{
  renamed-services-keep-aliases = assertTest "renamed-services-keep-aliases" (
    lib.length oldNames == 16 && renameErrors [ everyApp ] == [ ]
  );

  renamed-services-reject-old-names = assertTest "renamed-services-reject-old-names" (
    lib.length (renameErrors [
      everyApp
      {
        systemd.services = lib.genAttrs oldNames (_: {
          environment.TEST = "1";
        });
      }
    ]) == lib.length oldNames
  );
}
