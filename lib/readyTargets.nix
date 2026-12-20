# The two ready targets of an app and the services in them. See docs/adrs/0001-two-ready-targets-per-app.md.
{
  app,
  # Only needed by mkPrefixService
  serviceDependencies ? throw "readyTargets.nix: pass serviceDependencies to use mkPrefixService",
}:
let
  appService = "${app}.service";
  apiReady = "${app}-api-ready.target";
  ready = "${app}-ready.target";

  followApp = {
    after = [ appService ];
    requires = [ appService ];
  };

  add =
    service: extra: service // builtins.mapAttrs (key: units: units ++ (service.${key} or [ ])) extra;

  # lib.mkDefault, without needing lib here
  mkDefault = content: {
    _type = "override";
    priority = 1000;
    inherit content;
  };

  # A service that a timer runs sets RemainAfterExit to false
  oneshot =
    service:
    service
    // {
      serviceConfig = {
        Type = mkDefault "oneshot";
        RemainAfterExit = mkDefault true;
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

  # Runs before the app, such as writing its environment file
  mkPrefixService =
    service:
    add (oneshot service) {
      after = serviceDependencies;
      requires = serviceDependencies;
      before = [ appService ];
      requiredBy = [ appService ];
    };

  mkSetupService =
    service:
    add (oneshot service) (
      followApp
      // {
        before = [ apiReady ];
        requiredBy = [ apiReady ];
      }
    );

  # Also follows the app: a target that is already active does not make it wait when both restart at once
  mkSettingsService =
    service:
    add (add (oneshot service) followApp) {
      after = [ apiReady ];
      requires = [ apiReady ];
      before = [ ready ];
      requiredBy = [ ready ];
    };
}
