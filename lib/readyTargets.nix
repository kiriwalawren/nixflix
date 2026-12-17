# The two ready targets of an app and the services in them. See docs/adrs/0001-two-ready-targets-per-app.md.
{
  app,
  # true when a setup service stops or restarts the app, which would also stop every unit that requires the app
  setupRestartsApp ? false,
}:
let
  apiReady = "${app}-api-ready.target";
  ready = "${app}-ready.target";

  followApp = {
    after = [ "${app}.service" ];
    ${if setupRestartsApp then "wants" else "requires"} = [ "${app}.service" ];
  };

  add =
    service: extra: service // builtins.mapAttrs (key: units: units ++ (service.${key} or [ ])) extra;
in
{
  mkTargets = name: {
    "${app}-api-ready" = followApp // {
      description = "${name}'s API is ready and Nixflix is done restarting ${name}";
      wantedBy = [ "multi-user.target" ];
    };

    "${app}-ready" = {
      description = "${name} is fully configured by Nixflix";
      after = [ apiReady ];
      requires = [ apiReady ];
      wantedBy = [ "multi-user.target" ];
    };
  };

  mkSetupService =
    service:
    add service (
      followApp
      // {
        before = [ apiReady ];
        requiredBy = [ apiReady ];
      }
    );

  # Also follows the app: a target that is already active does not make it wait when both restart at once
  mkSettingsService =
    service:
    add (add service followApp) {
      after = [ apiReady ];
      requires = [ apiReady ];
      before = [ ready ];
      requiredBy = [ ready ];
    };
}
