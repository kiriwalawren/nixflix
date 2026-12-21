# Rules from docs/adrs that every app must follow. Fix the app when one fails, and not the test.
{
  system,
  pkgs,
  lib,
  nixosModules,
  evalConfig,
  ...
}:
let
  everyApp = import ../lib/all-apps.nix { inherit lib; };

  inherit
    (evalConfig [
      everyApp
      {
        nixpkgs.config.allowUnfree = true;
        nixflix = {
          postgres.enable = true;
          aurral.oidc = {
            enable = true;
            clientId = "aurral";
            clientSecret._secret = "/run/secrets/aurral-oidc";
            issuerUrl = "https://auth.example.com";
          };
          jellyfin.liveTv.tuners.test.url = "http://tuner.example.com";
          maintainerr.overlays.templates = [
            {
              name = "test";
              mode = "poster";
              canvasWidth = 1000;
              canvasHeight = 1500;
            }
          ];
          navidrome.plugins.lyrics.enable = true;
          serviceDependencies = [ "test-dependency.service" ];
        };
      }
    ])
    config
    options
    ;
  inherit (config.systemd) services targets;

  # Options with an `enable` that are not apps with their own service
  notApps = [
    "caddy"
    "downloadarr"
    "nginx"
    "notif"
    "postgres"
    "reverseProxy"
    "theme"
    "vpn"
  ];
  appsIn = set: lib.filter (n: set.${n} ? enable) (lib.attrNames set);
  apps = lib.subtractLists notApps (
    appsIn options.nixflix
    ++ lib.attrNames config.nixflix.torrentClients
    ++ lib.attrNames config.nixflix.usenetClients
    ++ [
      "aurral"
      "navidrome"
      "pinchflat"
      "slskd"
    ]
  );

  removeUnitSuffix = unit: lib.removeSuffix ".service" (lib.removeSuffix ".target" unit);

  # The longest match wins, so radarr-anime-setup belongs to radarr-anime and not to radarr
  appOf =
    unit:
    let
      name = removeUnitSuffix unit;
      matches = lib.filter (app: name == app || lib.hasPrefix "${app}-" name) apps;
    in
    if matches == [ ] then
      null
    else
      lib.head (lib.sort (a: b: lib.stringLength a > lib.stringLength b) matches);

  appServices = lib.filterAttrs (name: _: appOf name != null) services;
  helpers = lib.filterAttrs (name: _: !lib.elem name apps) appServices;

  dependenciesOf = unit: lib.unique (unit.after ++ unit.requires ++ unit.wants ++ unit.bindsTo);

  # Runs before the app itself, or before its database is ready
  preparesApp =
    name: unit:
    let
      app = "${appOf name}.service";
      before = unit.before ++ unit.requiredBy ++ unit.wantedBy;
    in
    lib.elem app before
    || lib.elem "${name}.service" services.${appOf name}.after
    || lib.elem "postgresql-ready.target" before;

  # Started by a timer and not while setting up the app
  onTimer = name: config.systemd.timers ? ${name} && (services.${name}.wantedBy == [ ]);

  # Exception to ADR 0001: import lists must not add media before Recyclarr, which itself runs after <app>-ready
  runsAfterRecyclarr =
    name: unit:
    name == "${appOf name}-importlists"
    && lib.all (target: lib.elem target unit.after && lib.elem target unit.requires) [
      "${appOf name}-ready.target"
      "recyclarr-ready.target"
    ];

  scriptsOf =
    unit:
    [ unit.script ]
    ++ map (script: script.text or (toString script)) (
      lib.concatMap (key: lib.toList (unit.serviceConfig.${key} or [ ])) [
        "ExecStart"
        "ExecStartPre"
        "ExecStartPost"
      ]
    );

  # Reports every violation at once, with the ADR to read
  rule =
    name: adr: violations:
    pkgs.runCommand "unit-test-${name}" { } (
      if violations == [ ] then
        "echo 'PASS: ${name}' > $out"
      else
        ''
          echo ${lib.escapeShellArg "FAIL: ${name}. Read docs/adrs/${adr} and fix:"}
          printf '  - %s\n' ${lib.escapeShellArgs violations}
          exit 1
        ''
    );

  units = {
    service = services;
    target = targets;
  };

  after = lib.zipAttrsWith (_: lib.concatLists) (
    lib.concatLists (
      lib.mapAttrsToList (
        type: set:
        lib.concatLists (
          lib.mapAttrsToList (
            name: unit:
            [ { "${name}.${type}" = unit.after; } ]
            ++ map (other: { ${other} = [ "${name}.${type}" ]; }) unit.before
          ) set
        )
      ) units
    )
  );
  ordered = lib.toposort (a: b: lib.elem a (after.${b} or [ ])) (
    lib.filter (unit: appOf unit != null) (lib.attrNames after)
  );
in
{
  adr-every-app-is-tested =
    rule "adr-every-app-is-tested" "README.md (add the app to tests/lib/all-apps.nix)"
      (lib.filter (app: !services ? ${app}) apps);

  adr-0001-ready-target = rule "adr-0001-ready-target" "0001-two-ready-targets-per-app.md" (
    map (target: "${target}.target does not exist") (
      lib.filter (target: !targets ? ${target}) (
        map (app: "${app}-ready") apps ++ map (app: "${app}-api-ready") (lib.remove "recyclarr" apps)
      )
    )
  );

  adr-0001-depend-on-targets = rule "adr-0001-depend-on-targets" "0001-two-ready-targets-per-app.md" (
    lib.concatLists (
      lib.mapAttrsToList (
        name: unit:
        map (dep: "${name}.service depends on ${dep}, use ${appOf dep}-ready.target") (
          lib.filter (
            dep: appOf dep != null && appOf dep != appOf name && dep != "${appOf dep}-ready.target"
          ) (dependenciesOf unit)
        )
      ) appServices
    )
  );

  adr-0001-services-in-targets =
    rule "adr-0001-services-in-targets" "0001-two-ready-targets-per-app.md"
      (
        lib.mapAttrsToList (name: _: "${name}.service is not part of a target of ${appOf name}") (
          lib.filterAttrs (
            name: unit:
            !preparesApp name unit
            && !onTimer name
            && !runsAfterRecyclarr name unit
            && !lib.any
              (target: lib.elem target unit.before && lib.elem target (unit.requiredBy ++ unit.wantedBy))
              [
                "${appOf name}-api-ready.target"
                "${appOf name}-ready.target"
              ]
          ) helpers
        )
      );

  adr-0001-services-follow-app =
    let
      inTargets = lib.filterAttrs (
        name: unit:
        appOf name != "recyclarr"
        && !preparesApp name unit
        && lib.any (target: lib.elem target unit.before) [
          "${appOf name}-api-ready.target"
          "${appOf name}-ready.target"
        ]
      ) helpers;
      stops =
        name:
        lib.any (
          script:
          lib.any (verb: lib.hasInfix "systemctl ${verb} ${appOf name}" script) [
            "stop"
            "restart"
          ]
        ) (scriptsOf inTargets.${name});
      stoppedByRestart = lib.filter (
        name: stops name && inTargets.${name}.serviceConfig.SuccessExitStatus or "" != "SIGTERM"
      ) (lib.attrNames inTargets);
    in
    rule "adr-0001-services-follow-app" "0001-two-ready-targets-per-app.md" (
      map (
        name:
        "${name}.service restarts ${appOf name}, which also stops ${name}.service: set SuccessExitStatus = \"SIGTERM\""
      ) stoppedByRestart
      ++ lib.concatLists (
        lib.mapAttrsToList (
          name: unit:
          let
            app = "${appOf name}.service";
          in
          lib.optional (!lib.elem app unit.after) "${name}.service does not run after ${app}"
          ++ lib.optional (
            !lib.elem app (unit.requires ++ unit.wants)
          ) "${name}.service does not start ${app}"
          ++ lib.optional (lib.any (lib.hasInfix "--no-block") (scriptsOf unit)) "${name}.service uses --no-block, so it does not wait until ${app} is ready again"
        ) inTargets
      )
    );

  adr-0001-app-unit = rule "adr-0001-app-unit" "0001-two-ready-targets-per-app.md" (
    lib.concatMap (
      app:
      let
        unit = services.${app};
      in
      lib.optional (
        !lib.elem "multi-user.target" unit.wantedBy
      ) "${app}.service is not wanted by multi-user.target"
      ++ lib.optional (
        !lib.all (
          dep: lib.elem dep unit.after && lib.elem dep unit.requires
        ) config.nixflix.serviceDependencies
      ) "${app}.service does not require and run after nixflix.serviceDependencies"
      ++ map (target: "${target}.target is not wanted by multi-user.target") (
        lib.filter (target: targets ? ${target} && !lib.elem "multi-user.target" targets.${target}.wantedBy)
          [
            "${app}-api-ready"
            "${app}-ready"
          ]
      )
    ) (lib.filter (app: services ? ${app}) apps)
  );

  adr-0001-wait-for-api = rule "adr-0001-wait-for-api" "0001-two-ready-targets-per-app.md" (
    map (app: "${app}.service does not wait for its API in ExecStartPost") (
      lib.filter (
        app:
        services.${app}.serviceConfig.Type or "simple" != "oneshot"
        && !services.${app}.serviceConfig ? ExecStartPost
      ) apps
    )
    ++
      lib.mapAttrsToList (name: _: "${name}.service waits for the API, only ${appOf name}.service may")
        (
          lib.filterAttrs (
            name: unit:
            !preparesApp name unit
            && lib.any (
              script:
              lib.any (text: lib.hasInfix text (lib.toLower script)) [
                "--retry"
                "-wait-for-api"
                "waiting for ${lib.head (lib.splitString "-" (appOf name))}"
              ]
            ) (scriptsOf unit)
          ) helpers
        )
  );

  adr-0001-no-cycles = rule "adr-0001-no-cycles" "0001-two-ready-targets-per-app.md" (
    lib.optional (ordered ? cycle)
      "units wait for each other: ${lib.concatStringsSep " -> " (ordered.cycle ++ ordered.loops)}"
  );

  # `secretsFile` is a nixpkgs option that can hold any environment variable
  adr-0002-secret-options = rule "adr-0002-secret-options" "0002-secret-options.md" (
    map (option: "${option.name} cannot hold a secret, use mkSecretOption") (
      lib.filter (
        option:
        option.visible
        && !option.internal
        && option.name != "nixflix.pinchflat.secretsFile"
        &&
          builtins.match ".*\\.([a-z_]*[pP]assword|[a-zA-Z_]*[aA]pi_?[kK]ey|[a-zA-Z]*[sS]ecret|[a-zA-Z]*[tT]oken|[a-zA-Z]*([pP]assword|[kK]ey|[sS]ecret|[sS]ecrets|[tT]oken)File)" option.name
          != null
        && option.name != "nixflix.caddy.tls.keyFile"
        && option.type != "boolean"
        && !lib.hasInfix "submodule" option.type
      ) (lib.filter (o: lib.hasPrefix "nixflix." o.name) (lib.optionAttrSetToDocList options))
    )
  );

  adr-0003-leak-test =
    let
      inherit (import ../vm-tests/command-line-security.nix { inherit system pkgs nixosModules; }) nodes;
      tested = nodes.machine.systemd.services;
      usesSecrets =
        app:
        lib.any (script: lib.hasInfix "/run/secrets" script) (
          lib.concatMap scriptsOf (lib.attrValues (lib.filterAttrs (name: _: appOf name == app) services))
        );
      # These run the same code as Radarr and Sonarr
      sameCode = [
        "radarr-anime"
        "sonarr-anime"
      ];
    in
    rule "adr-0003-leak-test" "0003-command-line-security.md" (
      map (app: "${app} is missing from tests/vm-tests/command-line-security.nix") (
        lib.filter (app: usesSecrets app && !tested ? ${app}) (lib.subtractLists sameCode apps)
      )
    );

  adr-0004-no-wildcard-requests =
    let
      open =
        (evalConfig [
          everyApp
          {
            nixflix =
              lib.genAttrs
                [
                  "jellyfin"
                  "lidarr"
                  "maintainerr"
                  "navidrome"
                  "prowlarr"
                  "radarr"
                  "radarr-anime"
                  "seerr"
                  "sonarr"
                  "sonarr-anime"
                ]
                (_: {
                  openFirewall = true;
                })
              // {
                torrentClients.qbittorrent.openFirewall = true;
                usenetClients.sabnzbd.openFirewall = true;
              };
          }
        ]).config.systemd.services;
    in
    rule "adr-0004-no-wildcard-requests" "0004-app-networking.md" (
      map (name: "${name}.service connects to 0.0.0.0, use connectionAddress") (
        lib.attrNames (lib.filterAttrs (_: unit: lib.hasInfix "http://0.0.0.0" unit.script) open)
      )
    );

  adr-0006-no-state-files = rule "adr-0006-no-state-files" "0006-undeclared-items.md" (
    map (name: "${name}.service records what it created, delete every undeclared item instead") (
      lib.attrNames (
        lib.filterAttrs (
          name: unit:
          !(lib.elem name [
            "jellyfin"
            "jellyfin-plugins"
          ])
          && lib.any (lib.hasInfix "nixflix-managed") (scriptsOf unit)
        ) services
      )
    )
  );

  adr-0005-service-names = rule "adr-0005-service-names" "0005-app-structure.md" (
    map (name: "${name}.service ends in -config or -settings, name it after what it configures") (
      lib.filter (name: lib.hasSuffix "-config" name || lib.hasSuffix "-settings" name) (
        lib.attrNames appServices
      )
    )
  );

  adr-0007-bounded-retry =
    let
      seconds =
        value:
        let
          match = builtins.match "([0-9]+)s?" (toString value);
        in
        if value == null || match == null then null else lib.toInt (lib.head match);

      violations =
        name: unit:
        let
          timeout = seconds (unit.serviceConfig.TimeoutStartSec or null);
        in
        lib.optional (unit.serviceConfig.Restart or "no" != "no")
          "${name}.service retries with Restart, which every start of the unit counts against; use lib/mkRetry.nix"
        ++ lib.optionals (lib.hasInfix "_nixflix_retry" unit.script) (
          lib.optional (timeout == null) "${name}.service retries, set TimeoutStartSec in seconds"
          ++ lib.optional (
            timeout != null && timeout > 120
          ) "${name}.service can block its target for ${toString timeout}s, at most 120s is allowed"
        );
    in
    rule "adr-0007-bounded-retry" "0007-bounded-retries.md" (
      lib.concatLists (
        lib.mapAttrsToList violations (
          lib.filterAttrs (
            name: unit:
            lib.any (target: lib.elem target unit.requiredBy) [
              "${appOf name}-api-ready.target"
              "${appOf name}-ready.target"
            ]
          ) helpers
        )
      )
    );

  adr-0008-restart-not-stop = rule "adr-0008-restart-not-stop" "0008-restarts.md" (
    map
      (name: "${name}.service stops its app, restart it and move the work to an ExecStartPre of the app")
      (
        lib.attrNames (
          lib.filterAttrs (_: unit: lib.any (lib.hasInfix "systemctl stop") (scriptsOf unit)) helpers
        )
      )
  );
}
