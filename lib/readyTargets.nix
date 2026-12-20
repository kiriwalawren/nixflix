# The two ready targets of an app and the services in them. See docs/adrs/0001-two-ready-targets-per-app.md.
{ app }:
let
  apiReady = "${app}-api-ready.target";
  ready = "${app}-ready.target";

  followApp = {
    after = [ "${app}.service" ];
    requires = [ "${app}.service" ];
  };

  add =
    service: extra: service // builtins.mapAttrs (key: units: units ++ (service.${key} or [ ])) extra;

  # lib.mkDefault true, without needing lib here. A service that a timer runs sets it to false
  remainAfterExit =
    service:
    service
    // {
      serviceConfig = {
        RemainAfterExit = {
          _type = "override";
          priority = 1000;
          content = true;
        };
      }
      // (service.serviceConfig or { });
    };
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
    add (remainAfterExit service) (
      followApp
      // {
        before = [ apiReady ];
        requiredBy = [ apiReady ];
      }
    );

  # Also follows the app: a target that is already active does not make it wait when both restart at once
  mkSettingsService =
    service:
    add (add (remainAfterExit service) followApp) {
      after = [ apiReady ];
      requires = [ apiReady ];
      before = [ ready ];
      requiredBy = [ ready ];
    };
}
