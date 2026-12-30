{
  system ? builtins.currentSystem,
  pkgs ? import <nixpkgs> { inherit system; },
  nixosModules,
}:
let
  apiKey = "0123456789abcdef0123456789abcdef";
in
pkgs.testers.runNixOSTest {
  name = "bazarr-basic-test";

  nodes.machine = {
    imports = [ nixosModules ];

    virtualisation = {
      diskSize = 4 * 1024;
      memorySize = 2048;
      cores = 2;
    };

    nixflix = {
      enable = true;
      bazarr = {
        enable = true;
        settings.auth.apikey = apiKey;
      };
    };
  };

  testScript = ''
    import json

    start_all()
    machine.wait_for_unit("bazarr.service", timeout=300)

    # check that modules/bazarr/languageDefs.nix is up to date
    languages = json.loads(machine.succeed(
        "curl -fsS -H 'X-API-KEY: ${apiKey}' http://127.0.0.1:6767/api/system/languages"
    ))
    actual = {l["name"]: {"code2": l["code2"], "code3": l["code3"]} for l in languages}
    expected = json.loads(${builtins.toJSON (builtins.toJSON (import ../../modules/bazarr/languageDefs.nix))})

    missing = sorted(set(expected) - set(actual))
    added = sorted(set(actual) - set(expected))
    changed = sorted(
        f"{name}: {expected[name]} -> {actual[name]}"
        for name in set(expected) & set(actual)
        if expected[name] != actual[name]
    )
    assert not (missing or added or changed), (
        "Bazarr's languages changed; regenerate modules/bazarr/languageDefs.nix "
        "with the command at its top.\n"
        f"Not in Bazarr any more: {missing}\n"
        f"New in Bazarr: {added}\n"
        f"Codes changed: {changed}"
    )

    # check that modules/bazarr/notificationProviderNames.nix is up to date
    settings = json.loads(machine.succeed(
        "curl -fsS -H 'X-API-KEY: ${apiKey}' http://127.0.0.1:6767/api/system/settings"
    ))
    actual = {p["name"] for p in settings["notifications"]["providers"]}
    expected = set(json.loads(${builtins.toJSON (builtins.toJSON (import ../../modules/bazarr/notificationProviderNames.nix))}))
    missing = sorted(expected - actual)
    added = sorted(actual - expected)
    assert not (missing or added), (
        "Bazarr's notification providers changed; regenerate "
        "modules/bazarr/notificationProviderNames.nix with the command at its top.\n"
        f"Not in Bazarr any more: {missing}\n"
        f"New in Bazarr: {added}"
    )
  '';
}
