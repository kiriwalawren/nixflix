{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  ready = import ../../lib/readyTargets.nix { app = "cleanuparr"; };
  secrets = import ../../lib/secrets { inherit lib; };
  notifLib = import ./lib.nix { inherit lib secrets; };
  inherit (config) nixflix;
  cfg = nixflix.notif;
  api = import ../cleanuparr/api.nix {
    inherit lib pkgs;
    cfg = nixflix.cleanuparr;
  };
  path = "/api/configuration/notification_providers";

  connectors = filterAttrs (_: n: (n._cleanuparr or null) != null) (
    removeAttrs cfg [
      "enable"
      "extraNotifications"
    ]
  );
  targets = filterAttrs (_: n: n.cleanuparr.enable) connectors;
  resolved = mapAttrs (_: notifLib.resolveFor "cleanuparr") targets;

  payload =
    name: n:
    let
      r = resolved.${name};
    in
    filterAttrs (_: v: v != null) (n._cleanuparr.toCleanuparr r)
    // genAttrs notifLib.cleanuparrEvents (e: r.${e})
    // {
      inherit (r) name;
      isEnabled = true;
    };

  requiredAssertions =
    name: n:
    map (field: {
      assertion = (resolved.${name}.${field} or null) != null;
      message =
        "`nixflix.notif.${name}` is enabled for Cleanuparr, but `${field}` is not set. Set "
        + (
          if n ? ${field} then
            "`nixflix.notif.${name}.${field}` or `nixflix.notif.${name}.cleanuparr.${field}`."
          else
            "`nixflix.notif.${name}.cleanuparr.${field}`."
        );
    }) (n._cleanuparr.required resolved.${name});

  providerNames = mapAttrsToList (name: _: resolved.${name}.name) targets;

  configureProvider =
    name: n:
    let
      inherit (n._cleanuparr) provider;
      providerName = resolved.${name}.name;
    in
    ''
      ID=$(echo "$CURRENT" | ${pkgs.jq}/bin/jq -r --arg name ${escapeShellArg providerName} --arg type ${provider} \
        'first(.providers[] | select(.name == $name and .type == $type) | .id) // empty')
      if [ -n "$ID" ]; then
        echo "Updating Cleanuparr's ${provider} notifications from nixflix.notif.${name}..."
        ${api.json "notification" (payload name n)} | cleanuparr_request PUT "${path}/${provider}/$ID"
      else
        echo "Adding Cleanuparr's ${provider} notifications from nixflix.notif.${name}..."
        ${api.json "notification" (payload name n)} | cleanuparr_request POST "${path}/${provider}"
      fi
    '';
in
{
  config = mkIf (nixflix.enable && cfg.enable && nixflix.cleanuparr.enable) {
    assertions = concatLists (mapAttrsToList requiredAssertions targets) ++ [
      {
        assertion = length (unique providerNames) == length providerNames;
        message = "Two connectors in `nixflix.notif` target Cleanuparr with the same `name`. Set `nixflix.notif.<connector>.cleanuparr.name` to tell them apart.";
      }
    ];

    systemd.services.cleanuparr-notifications = ready.mkSettingsService {
      description = "Configure Cleanuparr's notification providers";
      after = unique (concatMap (n: n.dependencies) (attrValues targets));
      requires = unique (concatMap (n: n.dependencies) (attrValues targets));

      script = api.script ''
        cleanuparr_request GET ${path}
        CURRENT="$BODY"

        # A provider whose name now belongs to another type is replaced
        for ID in $(echo "$CURRENT" | ${pkgs.jq}/bin/jq -r \
            --argjson declared ${
              escapeShellArg (
                builtins.toJSON (
                  mapAttrsToList (name: n: [
                    resolved.${name}.name
                    n._cleanuparr.provider
                  ]) targets
                )
              )
            } \
            '.providers[] | select([.name, .type] as $p | $declared | any(. == $p) | not) | .id'); do
          echo "Deleting undeclared Cleanuparr notification provider $ID..."
          cleanuparr_request DELETE "${path}/$ID"
        done

        ${concatStrings (mapAttrsToList configureProvider targets)}
      '';
    };
  };
}
