{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  ready = import ../../lib/readyTargets.nix { app = "cleanuparr"; };
  cfg = config.nixflix.cleanuparr;
  api = import ./api.nix { inherit lib pkgs cfg; };
  jsonFormat = pkgs.formats.json { };

  instanceSeekerOption = mkOption {
    inherit (jsonFormat) type;
    default = { };
    example = {
      minCycleTimeDays = 1;
      activeDownloadLimit = 3;
    };
    description = ''
      Seeker's settings for this instance, as Cleanuparr's API names them in the `instances` of
      `/api/configuration/seeker`. Settings that are not declared get Cleanuparr's default.
    '';
  };

  mkTypeScript =
    type:
    let
      inherit (cfg.arrs.${type}) instances;
    in
    optionalString (instances != { }) ''
      cleanuparr_request GET /api/configuration/${type}
      CURRENT="$BODY"
      ${concatStrings (
        mapAttrsToList (name: instance: ''
          ID=$(echo "$CURRENT" | ${pkgs.jq}/bin/jq -r --arg name ${escapeShellArg name} \
            'first(.instances[] | select(.name == $name) | .id)')
          INSTANCES=$(${api.json "seeker-instance" instance.seeker} \
            | ${pkgs.jq}/bin/jq -c --argjson all "$INSTANCES" --arg id "$ID" '$all + [. + {arrInstanceId: $id}]')
        '') instances
      )}
    '';
in
{
  options.nixflix.cleanuparr = {
    settings.seeker =
      api.settingsOption {
        what = "Seeker";
        service = "cleanuparr-seeker";
        endpoint = "/api/configuration/seeker";
        example = {
          proactiveSearchEnabled = true;
          searchInterval = 5;
        };
      }
      // {
        description = ''
          Seeker's settings, as Cleanuparr's API names them, except for `instances`, which come from
          `nixflix.cleanuparr.arrs.<type>.instances.<name>.seeker`. Run
          `curl -H "X-Api-Key: <key>" http://127.0.0.1:11011/api/configuration/seeker` to see them, with
          `nixflix.cleanuparr.apiKey`. A value can be `{ _secret = /path/to/file; }`.

          Settings that are not declared get Cleanuparr's default, so a change made in its UI is undone the
          next time `cleanuparr-seeker` runs.
        '';
      };

    arrs = mapAttrs (
      _: _:
      mkOption {
        type = types.submodule {
          options.instances = mkOption {
            type = types.attrsOf (types.submodule { options.seeker = instanceSeekerOption; });
          };
        };
      }
    ) api.arrVersions;
  };

  config = mkIf (config.nixflix.enable && cfg.enable) {
    assertions = [
      {
        assertion = !(cfg.settings.seeker ? instances);
        message = "Set Seeker's instance settings in `nixflix.cleanuparr.arrs.<type>.instances.<name>.seeker`, not in `nixflix.cleanuparr.settings.seeker.instances`.";
      }
    ];

    systemd.services.cleanuparr-seeker = ready.mkSettingsService {
      description = "Configure Cleanuparr's Seeker";
      after = [ "cleanuparr-arrs.service" ];
      requires = [ "cleanuparr-arrs.service" ];
      script = api.script ''
        INSTANCES='[]'
        ${concatMapStrings mkTypeScript (attrNames cfg.arrs)}

        echo "Applying Seeker settings..."
        ${api.json "seeker" cfg.settings.seeker} \
          | ${pkgs.jq}/bin/jq -c --argjson instances "$INSTANCES" '.instances = $instances' \
          | cleanuparr_request PUT /api/configuration/seeker
      '';
    };
  };
}
