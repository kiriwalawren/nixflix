{
  system ? builtins.currentSystem,
  pkgs ? import <nixpkgs> { inherit system; },
  nixosModules,
}:
let
  inherit (pkgs) lib;
  apiKey = "0123456789abcdef0123456789abcdef";
  # Loaded from a file, with the trailing newline editors add
  webhookUrl = "http://localhost:2875/triggers/bazarr";
  webhookUrlFile = pkgs.writeText "bazarr-webhook-url" "${webhookUrl}\n";

  curl = path: "curl -fsS -H 'X-API-KEY: ${apiKey}' http://127.0.0.1:6767/api/${path}";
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
        # Set directly, so the test also covers a value set in settings
        settings.auth.apikey = apiKey;
        application.general.webhooks.webhookUrl._secret = webhookUrlFile;
        languages = {
          selection.filter = [
            "en"
            "es"
          ];
          profiles = {
            profiles = {
              English.groups = [ { languages = [ { language = "en"; } ]; } ];
              Spanish.groups = [ { languages = [ { language = "es"; } ]; } ];
            };
            defaultProfiles.series = "English";
          };
        };
        notifications.providers.Discord.url = "discord://id/token";
      };
    };
  };

  testScript =
    { nodes, ... }:
    let
      # The settings nixflix passes to Bazarr, with the one secret filled in
      expected = lib.mapAttrsRecursiveCond (value: !(value ? _secret)) (
        _: value: if lib.isAttrs value then webhookUrl else value
      ) nodes.machine.nixflix.bazarr.settings;
    in
    ''
      import json

      start_all()
      machine.wait_for_unit("bazarr-ready.target", timeout=300)

      def get(path):
          return json.loads(machine.succeed(f"${curl ""}{path}"))

      # check that Bazarr got every setting nixflix passed
      settings = get("system/settings")
      expected = json.loads(${builtins.toJSON (builtins.toJSON expected)})
      # The API returns subzero_mods as a list (get_settings in bazarr/app/config.py)
      mods = expected["general"]["subzero_mods"]
      expected["general"]["subzero_mods"] = [mod for mod in mods.split(",") if mod]

      def matches(value, actual):
          if isinstance(value, dict):
              # nixflix may only set some keys of a nested setting
              return isinstance(actual, dict) and all(
                  key in actual and matches(item, actual[key]) for key, item in value.items()
              )
          # Bazarr replaces null with its default, an empty string, in settings
          # that only take strings. Both mean unset.
          return actual == value or (value is None and actual == "")

      wrong = sorted(
          f"{section}.{key}: expected {value!r}, got {actual!r}"
          for section, values in expected.items()
          for key, value in values.items()
          if not matches(value, actual := settings.get(section, {}).get(key, "(missing)"))
      )
      assert not wrong, "Bazarr has other settings than nixflix passed:\n" + "\n".join(wrong)

      # check the settings that setup services make through the API
      enabled = sorted(l["code2"] for l in get("system/languages") if l["enabled"])
      assert enabled == ["en", "es"], f"Languages Filter: expected ['en', 'es'], got {enabled}"

      profiles = {p["name"]: p["profileId"] for p in get("system/languages/profiles")}
      assert sorted(profiles) == ["English", "Spanish"], f"Profiles: got {sorted(profiles)}"
      assert str(settings["general"]["serie_default_profile"]) == str(profiles["English"]), (
          f"Default series profile: expected {profiles['English']}, got {settings['general']['serie_default_profile']!r}"
      )

      providers = {p["name"]: p for p in settings["notifications"]["providers"] if p["enabled"]}
      assert list(providers) == ["Discord"], f"Enabled notification providers: got {list(providers)}"
      assert providers["Discord"]["url"] == "discord://id/token", "Discord URL not set"

      # check that profiles keep their ids when the service runs again
      machine.succeed("systemctl restart bazarr-language-profiles.service")
      again = {p["name"]: p["profileId"] for p in get("system/languages/profiles")}
      assert again == profiles, f"Profile ids changed on a rerun: {profiles} -> {again}"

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
