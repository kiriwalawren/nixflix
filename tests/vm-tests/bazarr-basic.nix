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

    # modules/bazarr/languageDefs.nix copies Bazarr's language list, so a
    # Bazarr update that adds, removes or renames a language is caught here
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
  '';
}
