{
  lib,
  nixosModules,
  pkgs ? import <nixpkgs> { inherit system; },
  system ? builtins.currentSystem,
}:
let
  testFiles = builtins.filter (name: name != "default.nix" && pkgs.lib.hasSuffix ".nix" name) (
    builtins.attrNames (builtins.readDir ./.)
  );

  testNameFromFile = file: pkgs.lib.removeSuffix ".nix" file;

  vmStability =
    {
      config,
      lib,
      options,
      ...
    }:
    {
      config = {
        # Serial console stalls starve its pings, and QEMU then resets the VM (#469)
        boot.blacklistedKernelModules = [ "iTCO_wdt" ];
      }
      // lib.optionalAttrs (options ? nixflix) {
        # Migration logs on first start flood the serial console and cause those stalls
        systemd.services = lib.mkMerge (
          map
            (
              name:
              lib.mkIf config.nixflix.${name}.enable {
                ${name}.serviceConfig.LogFilterPatterns = "~^\\[(Trace|Debug|Info)\\]";
              }
            )
            [
              "lidarr"
              "prowlarr"
              "radarr"
              "radarr-anime"
              "sonarr"
              "sonarr-anime"
            ]
        );
      };
    };

  importTest =
    file:
    let
      test = (import (./. + "/${file}") { inherit system pkgs nixosModules; }).extendNixOS {
        module = vmStability;
      };
      fileContents = builtins.readFile (./. + "/${file}");
    in
    test
    // {
      passthru = (test.passthru or { }) // {
        meta = (test.passthru.meta or { }) // {
          requiresNetwork = lib.boolToString (
            builtins.match ".*networking\\.useDHCP[[:space:]]*=[[:space:]]*true.*" fileContents != null
          );
        };
      };
    };
in
builtins.listToAttrs (
  map (file: {
    name = testNameFromFile file;
    value = importTest file;
  }) testFiles
)
