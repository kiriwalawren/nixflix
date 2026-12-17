{
  pkgs,
  lib,
  check,
  evalConfig,
  ...
}:
let
  arr = extra: {
    enable = true;
    config = {
      apiKey._secret = "/run/secrets/arr-api";
      hostConfig.password._secret = "/run/secrets/arr-pass";
    }
    // extra;
  };

  base = {
    nixflix = {
      enable = true;
      prowlarr = arr { };
      radarr = arr { };
      radarr-anime = arr { };
      sonarr = arr { };
      sonarr-anime = arr { };
      lidarr = arr { };
      flaresolverr.enable = true;
      jellyfin = {
        enable = true;
        apiKey._secret = "/run/secrets/jellyfin-api";
        users.admin = {
          password._secret = "/run/secrets/jellyfin-admin";
          policy.isAdministrator = true;
        };
      };
      seerr = {
        enable = true;
        apiKey._secret = "/run/secrets/seerr-api";
      };
      maintainerr.enable = true;
      navidrome = {
        enable = true;
        users.admin = {
          userName = "admin";
          isAdmin = true;
          password._secret = "/run/secrets/navidrome-admin";
        };
      };
      aurral = {
        enable = true;
        apiKey._secret = "/run/secrets/aurral-api";
        settings.users.admin = {
          role = "admin";
          password._secret = "/run/secrets/aurral-admin";
        };
      };
      pinchflat = {
        enable = true;
        selfhosted = true;
      };
      slskd = {
        enable = true;
        vpn.enable = lib.mkDefault false;
        username._secret = "/run/secrets/slskd-user";
        password._secret = "/run/secrets/slskd-pass";
        apiKey._secret = "/run/secrets/slskd-api";
        settings.soulseek = {
          username._secret = "/run/secrets/soulseek-user";
          password._secret = "/run/secrets/soulseek-pass";
        };
      };
      torrentClients.qbittorrent = {
        enable = true;
        password._secret = "/run/secrets/qbittorrent-pass";
      };
      usenetClients.sabnzbd = {
        enable = true;
        settings.misc = {
          api_key._secret = "/run/secrets/sabnzbd-api";
          nzb_key._secret = "/run/secrets/sabnzbd-nzb";
        };
      };
    };
  };

  hostConfigBind = [
    "config"
    "hostConfig"
    "bindAddress"
  ];

  # bind: the option that sets the listen address, for apps that have one
  apps = {
    prowlarr.bind = hostConfigBind;
    radarr.bind = hostConfigBind;
    radarr-anime.bind = hostConfigBind;
    sonarr.bind = hostConfigBind;
    sonarr-anime.bind = hostConfigBind;
    lidarr.bind = hostConfigBind;
    jellyfin = {
      bind = [
        "network"
        "localNetworkAddresses"
      ];
      toValue = lib.singleton;
    };
    seerr.bind = [ "bindAddress" ];
    maintainerr.bind = [ "bindAddress" ];
    navidrome.bind = [
      "settings"
      "Address"
    ];
    slskd.bind = [
      "settings"
      "web"
      "ip_address"
    ];
    qbittorrent = {
      path = [
        "torrentClients"
        "qbittorrent"
      ];
      bind = [
        "serverConfig"
        "Preferences"
        "WebUI"
        "Address"
      ];
    };
    sabnzbd = {
      path = [
        "usenetClients"
        "sabnzbd"
      ];
      bind = [
        "settings"
        "misc"
        "host"
      ];
    };
    aurral = { };
    pinchflat = { };
    flaresolverr.hasWebUi = false;
  };

  pathOf = name: apps.${name}.path or [ name ];
  forApps = f: lib.foldl' lib.recursiveUpdate { } (lib.mapAttrsToList f apps);
  evalApps = extra: (evalConfig ([ base ] ++ extra)).config;
  appOf = cfg: name: lib.getAttrFromPath (pathOf name) cfg.nixflix;

  bindAll = address: {
    nixflix = forApps (
      name: app:
      lib.optionalAttrs (app ? bind) (
        lib.setAttrByPath (pathOf name ++ app.bind) ((app.toValue or lib.id) address)
      )
    );
  };

  vpn.nixflix.vpn = {
    enable = true;
    wgConfFile = "/etc/wireguard/test.conf";
  };
  confineAll.nixflix = forApps (name: _: lib.setAttrByPath (pathOf name) { vpn.enable = true; });

  nginx.nixflix.nginx.enable = true;
  caddy.nixflix.caddy.enable = true;

  hostnameOf = cfg: name: "${(appOf cfg name).subdomain}.nixflix";
  nginxUpstream =
    cfg: name: cfg.services.nginx.virtualHosts.${hostnameOf cfg name}.locations."/".proxyPass;
  caddyConfig =
    cfg: name: cfg.services.caddy.virtualHosts."http://${hostnameOf cfg name}".extraConfig;

  eachApp = test: lib.concatStringsSep "\n" (lib.mapAttrsToList test apps);

  addressTest =
    {
      name,
      modules,
      expected,
    }:
    let
      withNginx = evalApps (modules ++ [ nginx ]);
      withCaddy = evalApps (modules ++ [ caddy ]);
    in
    pkgs.runCommand "unit-test-${name}" { } ''
      ${eachApp (
        app: def:
        check "${app} connectionAddress" ((appOf withNginx app).connectionAddress == expected app def)
        + lib.optionalString (def.hasWebUi or true) (
          check "${app} nginx upstream" (
            lib.hasPrefix "http://${expected app def}:" (nginxUpstream withNginx app)
          )
          + check "${app} Caddy upstream" (
            lib.hasInfix "reverse_proxy http://${expected app def}:" (caddyConfig withCaddy app)
          )
        )
      )}
      echo 'PASS: ${name}' > $out
    '';

  # Apps that Nixflix can confine, found from the options instead of the list above
  confinable =
    let
      inherit ((evalApps [ ])) nixflix;
      has = set: lib.filter (n: n != "vpn" && set.${n} ? vpn.enable) (lib.attrNames set);
      top = removeAttrs nixflix [
        "torrentClients"
        "usenetClients"
      ];
    in
    lib.sort lib.lessThan (has top ++ has nixflix.torrentClients ++ has nixflix.usenetClients);

  failing =
    needle: extra:
    lib.any (a: !a.assertion && lib.hasInfix needle a.message) (evalApps extra).assertions;
  confine = name: { nixflix = lib.setAttrByPath (pathOf name) { vpn.enable = true; }; };
  unconfine = name: {
    nixflix = lib.setAttrByPath (pathOf name) { vpn.enable = lib.mkForce false; };
  };
in
{
  network-default-address = addressTest {
    name = "network-default-address";
    modules = [ ];
    expected = _: _: "127.0.0.1";
  };

  network-lan-address = addressTest {
    name = "network-lan-address";
    modules = [ (bindAll "192.168.1.10") ];
    expected = _: def: if def ? bind then "192.168.1.10" else "127.0.0.1";
  };

  network-vpn-address = addressTest {
    name = "network-vpn-address";
    modules = [
      vpn
      confineAll
    ];
    expected = _: _: "192.168.15.1";
  };

  network-wildcard-addresses = pkgs.runCommand "unit-test-network-wildcard-addresses" { } ''
    ${lib.concatMapStrings
      (
        address:
        let
          cfg = evalApps [ (bindAll address) ];
        in
        eachApp (
          app: _:
          check "${app} bound to ${address} is reached on 127.0.0.1" (
            (appOf cfg app).connectionAddress == "127.0.0.1"
          )
        )
      )
      [
        "0.0.0.0"
        "::"
        "*"
      ]
    }
    echo 'PASS: network-wildcard-addresses' > $out
  '';

  network-vpn-confinement =
    let
      cfg = evalApps [
        vpn
        confineAll
      ];
      mapped = map (m: m.from) cfg.vpnNamespaces.wg.portMappings;
    in
    pkgs.runCommand "unit-test-network-vpn-confinement" { } ''
      ${check "every app with a vpn option is tested here" (confinable == lib.attrNames apps)}
      ${eachApp (app: _: check "${app} is confined" cfg.systemd.services.${app}.vpnConfinement.enable)}
      ${check "aurral port is mapped" (lib.elem cfg.nixflix.aurral.port mapped)}
      ${check "flaresolverr port is not mapped" (!lib.elem cfg.nixflix.flaresolverr.port mapped)}
      echo 'PASS: network-vpn-confinement' > $out
    '';

  network-vpn-assertions = pkgs.runCommand "unit-test-network-vpn-assertions" { } ''
    ${eachApp (
      app: _:
      check "${app} needs nixflix.vpn.enable" (
        failing "${lib.concatStringsSep "." ([ "nixflix" ] ++ pathOf app)}.vpn.enable = true" [
          (confine app)
        ]
      )
    )}
    ${lib.concatMapStrings
      (
        other:
        check "confined aurral needs ${other} confined" (
          failing "Aurral is VPN-confined but" [
            vpn
            confineAll
            (unconfine other)
          ]
        )
      )
      [
        "prowlarr"
        "sabnzbd"
        "slskd"
      ]
    }
    ${lib.concatMapStrings
      (
        other:
        check "confined maintainerr needs ${other} confined" (
          failing "Maintainerr is VPN-confined but" [
            vpn
            confineAll
            (unconfine other)
          ]
        )
      )
      [
        "jellyfin"
        "seerr"
        "radarr"
        "radarr-anime"
        "sonarr"
        "sonarr-anime"
      ]
    }
    ${check "confined prowlarr needs flaresolverr confined" (
      failing "FlareSolverr" [
        vpn
        confineAll
        (unconfine "flaresolverr")
      ]
    )}
    ${check "confined flaresolverr needs prowlarr confined" (
      failing "FlareSolverr" [
        vpn
        confineAll
        (unconfine "prowlarr")
      ]
    )}
    ${check "nothing fails when everything is confined" (
      !failing "VPN" [
        vpn
        confineAll
      ]
    )}
    echo 'PASS: network-vpn-assertions' > $out
  '';

  network-flaresolverr =
    let
      prowlarrConfined = evalApps [
        vpn
        (confine "prowlarr")
      ];
      hosts = cfg: map (p: p.host) cfg.nixflix.prowlarr.config.indexerProxies;
    in
    pkgs.runCommand "unit-test-network-flaresolverr" { } ''
      ${check "follows prowlarr into the VPN" prowlarrConfined.nixflix.flaresolverr.vpn.enable}
      ${check "listens on the namespace address" (
        prowlarrConfined.systemd.services.flaresolverr.environment.HOST == "192.168.15.1"
      )}
      ${check "prowlarr connects to the namespace address" (
        hosts prowlarrConfined == [ "http://192.168.15.1:8191" ]
      )}
      ${check "stays on 127.0.0.1 otherwise" (hosts (evalApps [ ]) == [ "http://127.0.0.1:8191" ])}
      echo 'PASS: network-flaresolverr' > $out
    '';

  network-jellyfin-known-proxies =
    let
      proxies = extra: (evalApps extra).nixflix.jellyfin.network.knownProxies;
    in
    pkgs.runCommand "unit-test-network-jellyfin-known-proxies" { } ''
      ${check "none without a reverse proxy" (proxies [ ] == [ ])}
      ${check "loopback with a reverse proxy" (proxies [ nginx ] == [ "127.0.0.1" ])}
      ${check "the bridge when confined" (
        proxies [
          nginx
          vpn
          confineAll
        ] == [ "192.168.15.5" ]
      )}
      echo 'PASS: network-jellyfin-known-proxies' > $out
    '';

  network-qbittorrent-open-firewall =
    let
      cfg = evalApps [ { nixflix.torrentClients.qbittorrent.openFirewall = true; } ];
      inherit (cfg.nixflix.torrentClients) qbittorrent;
    in
    pkgs.runCommand "unit-test-network-qbittorrent-open-firewall" { } ''
      ${check "listens on 0.0.0.0" (qbittorrent.serverConfig.Preferences.WebUI.Address == "0.0.0.0")}
      ${check "is reached on 127.0.0.1" (qbittorrent.connectionAddress == "127.0.0.1")}
      echo 'PASS: network-qbittorrent-open-firewall' > $out
    '';
}
