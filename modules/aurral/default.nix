{
  config,
  lib,
  options,
  ...
}:
with lib;
let
  inherit (import ../../lib/mkVirtualHosts.nix { inherit lib config; }) mkVirtualHost;
  secrets = import ../../lib/secrets { inherit lib; };
  inherit (config.nixflix) lidarr prowlarr slskd;
  sabnzbd = config.nixflix.usenetClients.sabnzbd;
  cfg = config.nixflix.aurral;

  hostname = "${cfg.subdomain}.${config.nixflix.reverseProxy.domain}";
in
{
  imports = [
    ./oidc.nix
    ./prowlarr.nix
    ./sabnzbd.nix
    ./setupService.nix
    ./slskd.nix
    ./users
  ];

  options.nixflix.aurral = mkOption {
    type = types.submodule {
      freeformType = types.attrsOf types.anything;
      options = {
        enable = lib.mkEnableOption "Aurral, a self-hosted music discovery, library management, and streaming service";

        user = mkOption {
          type = types.str;
          default = "aurral";
          description = "User under which Aurral runs.";
        };

        group = mkOption {
          type = types.str;
          default = config.nixflix.globals.libraryOwner.group;
          defaultText = literalExpression "config.nixflix.globals.libraryOwner.group";
          description = "Group under which Aurral runs.";
        };

        port = mkOption {
          type = types.port;
          default = 3001;
          description = "Port on which the Aurral web UI/API listens.";
        };

        directories = lib.mkOption {
          type = lib.types.listOf lib.types.externalPath;
          default =
            optional cfg.settings.slskd.enable slskd.settings.directories.downloads
            ++ optional cfg.settings.sabnzbd.enable sabnzbd.settings.misc.complete_dir;
          defaultText = literalExpression ''
            optional config.nixflix.aurral.settings.slskd.enable config.nixflix.slskd.settings.directories.downloads
            ++ optional config.nixflix.aurral.settings.sabnzbd.enable config.nixflix.usenetClients.sabnzbd.settings.misc.complete_dir
          '';
          description = ''
            Directories that Aurral needs access to. Other directories are read-only to the app.
            Environment variable `LIBRARY_FOLDER` is added automatically.
            Aurral removes completed slskd and SABnzbd downloads after importing them, so their
            download folders must be listed here.
            See BindPaths in {manpage}`systemd.exec(5)`.
          '';
        };

        dataDir = mkOption {
          type = types.path;
          default = "${config.nixflix.stateDir}/aurral";
          defaultText = literalExpression ''"''${nixflix.stateDir}/aurral"'';
          description = "Directory holding Aurral's data and configuration.";
        };

        libraryDir = mkOption {
          type = types.path;
          default = "${config.nixflix.mediaDir}/${if lidarr.enable then "aurral" else "music"}";
          defaultText = literalExpression ''"''${config.nixflix.mediaDir}/''${if config.nixflix.lidarr.enable then "aurral" else "music"}"'';
          description = ''
            Aurral's Library folder. Downloads and imports land here, and it is added to the
            Navidrome and Jellyfin music libraries. Aurral manages every file in it, renaming and
            deleting them, so it must not be a Lidarr root folder.
          '';
        };

        apiKey = secrets.mkSecretOption {
          description = ''
            API key for the Aurral API, passed to Aurral as `AURRAL_API_KEY`.
            Must be at least 32 characters.
          '';
        };

        subdomain = mkOption {
          type = types.str;
          default = "aurral";
          description = "Subdomain prefix for reverse proxy routing.";
        };

        vpn = {
          enable = mkOption {
            type = types.bool;
            default = false;
            description = ''
              Whether to route Aurral traffic through the VPN.

              When `true`, Aurral is confined to the WireGuard network namespace
              (requires `nixflix.vpn.enable = true`).
            '';
          };

          namespace = mkOption {
            type = types.str;
            default = config.nixflix.vpn.namespace;
            defaultText = literalExpression "config.nixflix.vpn.namespace";
            description = "Name of the VPN network namespace to confine Aurral to when `vpn.enable = true`.";
          };
        };

        reverseProxy = {
          expose = mkOption {
            type = types.bool;
            default = true;
            description = "Whether to expose the Aurral web UI via the reverse proxy.";
          };
        };

        settings = {
          prowlarr = {
            enable = mkOption {
              type = types.bool;
              default = prowlarr.enable;
              defaultText = literalExpression "config.nixflix.prowlarr.enable";
              description = "Whether to configure Aurral's Prowlarr integration, used to search Usenet indexers.";
            };

            url = mkOption {
              type = types.str;
              default = "http://${prowlarr.connectionAddress}:${toString prowlarr.config.hostConfig.port}${prowlarr.config.hostConfig.urlBase}";
              defaultText = literalExpression ''
                "http://''${config.nixflix.prowlarr.connectionAddress}:''${toString config.nixflix.prowlarr.config.hostConfig.port}''${config.nixflix.prowlarr.config.hostConfig.urlBase}"
              '';
              description = "URL Aurral uses to connect to Prowlarr. Only used when `enable = true`.";
            };

            apiKey = secrets.mkSecretOption {
              nullable = true;
              default = prowlarr.config.apiKey;
              defaultText = literalExpression "config.nixflix.prowlarr.config.apiKey";
              description = "Prowlarr API key used by Aurral. Only used when `enable = true`.";
            };

          };

          sabnzbd = {
            enable = mkOption {
              type = types.bool;
              default = sabnzbd.enable;
              defaultText = literalExpression "config.nixflix.usenetClients.sabnzbd.enable";
              description = "Whether to configure Aurral's SABnzbd integration, used to download from Usenet.";
            };

            url = mkOption {
              type = types.str;
              default = "http://${sabnzbd.connectionAddress}:${toString sabnzbd.settings.misc.port}${sabnzbd.settings.misc.url_base}";
              defaultText = literalExpression ''
                "http://''${config.nixflix.usenetClients.sabnzbd.connectionAddress}:''${toString config.nixflix.usenetClients.sabnzbd.settings.misc.port}''${config.nixflix.usenetClients.sabnzbd.settings.misc.url_base}"
              '';
              description = "URL Aurral uses to connect to SABnzbd. Only used when `enable = true`.";
            };

            apiKey = secrets.mkSecretOption {
              nullable = true;
              default = sabnzbd.settings.misc.api_key;
              defaultText = literalExpression "config.nixflix.usenetClients.sabnzbd.settings.misc.api_key";
              description = "SABnzbd API key used by Aurral. Only used when `enable = true`.";
            };

            category = mkOption {
              type = types.str;
              default = "aurral";
              description = ''
                SABnzbd category Aurral downloads into. Nixflix adds an `aurral` category to
                SABnzbd by default.
              '';
            };
          };

          slskd = {
            enable = mkOption {
              type = types.bool;
              default = slskd.enable;
              defaultText = literalExpression "config.nixflix.slskd.enable";
              description = "Whether to configure Aurral's slskd integration, used to download from Soulseek.";
            };

            url = mkOption {
              type = types.str;
              default = "http://${slskd.connectionAddress}:${toString slskd.settings.web.port}";
              defaultText = literalExpression ''"http://''${config.nixflix.slskd.connectionAddress}:''${toString config.nixflix.slskd.settings.web.port}"'';
              description = "URL Aurral uses to connect to slskd. Only used when `enable = true`.";
            };

            apiKey = secrets.mkSecretOption {
              nullable = true;
              default = slskd.apiKey;
              defaultText = literalExpression "config.nixflix.slskd.apiKey";
              description = "slskd API key used by Aurral. Only used when `enable = true`.";
            };
          };

          security.localNetworkBypass.enabled = mkOption {
            type = types.bool;
            default = false;
            description = "Whether to bypass authentication for requests from the local network.";
          };
        };

        connectionAddress = mkOption {
          type = types.str;
          readOnly = true;
          default =
            if config.nixflix.vpn.enable && cfg.vpn.enable then
              config.vpnNamespaces.${cfg.vpn.namespace}.namespaceAddress
            else
              "127.0.0.1";
          description = "Address at which this service is reachable (derived).";
        };

        publicUrl = mkOption {
          type = types.str;
          readOnly = true;
          default = "${config.nixflix.reverseProxy.httpScheme}://${hostname}";
          defaultText = literalExpression ''"''${config.nixflix.reverseProxy.httpScheme}://''${hostname}"'';
          description = "Public URL used by Aurral for OAuth callbacks (derived).";
        };
      };
    };
    default = { };
    description = ''
      Aurral self-hosted music discovery, library management, and streaming.

      Any option accepted by [`services.aurral`](https://search.nixos.org/options?channel=unstable&query=aurral&type=options)
      that isn't overridden above (e.g. `package`, `nginx`) can be set directly
      here too (e.g. `nixflix.aurral.package = ...;`) and is passed straight
      through.
    '';
  };

  config = lib.mkIf cfg.enable (mkMerge [
    (mkVirtualHost {
      inherit hostname;
      inherit (cfg.reverseProxy) expose;
      inherit (cfg) port;
      upstreamHost = cfg.connectionAddress;
      websocketUpgrade = true;
    })
    (optionalAttrs (options ? services.aurral) {
      services.aurral =
        (builtins.removeAttrs cfg [
          "apiKey"
          "connectionAddress"
          "libraryDir"
          "oidc"
          "publicUrl"
          "reverseProxy"
          "settings"
          "subdomain"
          "vpn"
        ])
        // {
          environment = {
            LIBRARY_FOLDER = cfg.libraryDir;
          }
          // optionalAttrs config.nixflix.reverseProxy.enable { AURRAL_PUBLIC_URL = cfg.publicUrl; };
        };
    })
    {
      assertions = [
        {
          assertion = lib.any (user: user.role == "admin") (lib.attrValues cfg.settings.users);
          message = "At least one Aurral user must have role = \"admin\".";
        }
        {
          assertion = secrets.isSecretRef cfg.apiKey || stringLength (trim cfg.apiKey) >= 32;
          message = "`nixflix.aurral.apiKey` must be at least 32 characters; Aurral refuses to start otherwise.";
        }
        {
          assertion = options ? services.aurral;
          message = "nixflix.aurral requires a nixpkgs that provides `services.aurral` (added to nixpkgs on 2026-09-09).";
        }
        {
          assertion =
            !(options ? services.aurral) || versionAtLeast config.services.aurral.package.version "3.1.0";
          message = "nixflix.aurral requires Aurral 3.1.0 or newer, but the Aurral package in use is ${config.services.aurral.package.version}. `nixflix.aurral.package` defaults to `pkgs.aurral` from your own nixpkgs rather than the nixpkgs Nixflix pins. Update your nixpkgs, or set `nixflix.aurral.package` to a 3.1.0+ build.";
        }
      ];

      users = {
        users.${cfg.user} =
          mkForce {
            inherit (cfg) group;
            isSystemUser = true;
          }
          // optionalAttrs (config.nixflix.globals.uids ? ${cfg.user}) {
            uid = mkForce config.nixflix.globals.uids.${cfg.user};
          };
      };

      systemd.tmpfiles.settings."10-aurral" = {
        ${cfg.dataDir}.d = {
          mode = "0750";
          inherit (cfg) user group;
        };
      };
    }
    {
      systemd.tmpfiles.settings."10-aurral"."/run/aurral".d = {
        mode = "0755";
        inherit (cfg) user group;
      };

      systemd.services.aurral-env = {
        description = "Create Aurral API key environment file";
        after = [ "nixflix-setup-dirs.service" ];
        requires = [ "nixflix-setup-dirs.service" ];

        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };

        script = ''
          set -euo pipefail
          rm -f /run/aurral/api-key.env
          umask 077
          cat > /run/aurral/api-key.env <<EOF
          AURRAL_API_KEY=${secrets.toShellValue cfg.apiKey}
          EOF
          chown ${cfg.user}:${cfg.group} /run/aurral/api-key.env
          chmod 0400 /run/aurral/api-key.env
        '';
      };

      systemd.services.aurral = {
        after = [ "aurral-env.service" ];
        requires = [ "aurral-env.service" ];
        serviceConfig.EnvironmentFile = [ "/run/aurral/api-key.env" ];
      };
    }
  ]);
}
