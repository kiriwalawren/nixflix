{ serviceName }:
{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  ready = import ../../lib/readyTargets.nix { app = serviceName; };
  cfg = config.nixflix.${serviceName};
  secrets = import ../../lib/secrets { inherit lib; };
  inherit (import ../../lib/mkVirtualHosts.nix { inherit lib config; }) mkVirtualHost;
  network = import ../../lib/network.nix {
    inherit lib config;
    app = serviceName;
    name = capitalizedName;
  };
  inherit (config.nixflix) globals;
  inherit (import ./utils.nix { inherit lib pkgs serviceName; })
    usesMediaDirs
    capitalizedName
    capitalize
    serviceBase
    mkWaitForApiScript
    ;
  hostname = "${cfg.subdomain}.${config.nixflix.reverseProxy.domain}";
  apiKeyEnvVar = toUpper serviceBase + "__AUTH__APIKEY";
  apiKeyIsSecretRef = cfg.config.apiKey != null && secrets.isSecretRef cfg.config.apiKey;
  credentialPath = "/run/credentials/${serviceName}.service/apiKey";
  dbPasswordEnvVar = toUpper serviceBase + "__POSTGRES__PASSWORD";
  usesExternalDb = config.nixflix.postgres.enable && config.nixflix.postgres.host != null;
  dbPassword = if usesExternalDb then cfg.postgres.password else null;
  dbPasswordIsSecretRef = dbPassword != null && secrets.isSecretRef dbPassword;
  needsStartWrapper = apiKeyIsSecretRef || dbPasswordIsSecretRef;
  waitConfig =
    cfg.config
    // optionalAttrs apiKeyIsSecretRef {
      apiKey = {
        _secret = credentialPath;
      };
    };

  mkServarrSettingsEnvVars =
    name: settings:
    pipe settings [
      (mapAttrsRecursive (
        path: value:
        optionalAttrs (value != null) {
          name = toUpper "${name}__${concatStringsSep "__" path}";
          value = toString (if isBool value then boolToString value else value);
        }
      ))
      (collect (x: isString x.name or false && isString x.value or false))
      listToAttrs
    ];
in
{
  imports = [
    (import ./delayProfiles.nix { inherit serviceName; })
    (import ./hostConfig.nix { inherit serviceName; })
    (import ./importLists.nix { inherit serviceName; })
    (import ./mediaManagement.nix { inherit serviceName; })
    (import ./mediaDirs.nix { inherit serviceName; })
    (import ./metadata.nix { inherit serviceName; })
    (import ./postgres.nix { inherit serviceName; })
    (import ./releaseProfiles.nix { inherit serviceName; })
    (import ./rootFolders.nix { inherit serviceName; })
  ];

  options.nixflix.${serviceName} = {
    enable = mkEnableOption "${capitalizedName}";
    package = mkPackageOption pkgs serviceBase { };

    vpn = network.mkVpnOptions {
      note = ''
        Routing ${capitalizedName} through the VPN can lead to Cloudflare and image provider blocks.
        [TRaSH Guides](https://trash-guides.info/Prowlarr/prowlarr-setup-proxy/?h=vpn#setup-proxy-for-certain-indexers)
        recommend leaving this `false`.
      '';
    };

    connectionAddress = network.mkConnectionAddressOption cfg.config.hostConfig.bindAddress;

    user = mkOption {
      type = types.str;
      default = serviceName;
      description = "User under which the service runs";
    };

    group = mkOption {
      type = types.str;
      default = serviceName;
      description = "Group under which the service runs";
    };

    dataDir = mkOption {
      type = types.path;
      default = "${config.nixflix.stateDir}/${serviceName}";
      defaultText = literalExpression ''"''${config.nixflix.stateDir}/''${serviceName}"'';
      description = "Directory containing Seerr data and configuration";
    };

    openFirewall = mkOption {
      type = types.bool;
      default = false;
      description = "Open ports in the firewall for the ${capitalizedName} web interface. Also makes it listen on all interfaces unless `config.hostConfig.bindAddress` is set.";
    };

    subdomain = mkOption {
      type = types.str;
      default = serviceName;
      description = "Subdomain prefix for reverse proxy. Service accessible at `<subdomain>.<domain>`.";
    };

    reverseProxy = {
      expose = mkOption {
        type = types.bool;
        default = true;
        description = "Whether to expose this service via the reverse proxy.";
      };
    };

    settings = mkOption {
      type = types.submodule {
        freeformType = (pkgs.formats.ini { }).type;
        options = {
          app = {
            instanceName = mkOption {
              type = types.str;
              description = "Name of the instance";
              default = capitalizedName;
            };
          };
          update = {
            mechanism = mkOption {
              type =
                with types;
                nullOr (enum [
                  "external"
                  "builtIn"
                  "script"
                ]);
              description = "which update mechanism to use";
              default = "external";
            };
            automatically = mkOption {
              type = types.bool;
              description = "Automatically download and install updates.";
              default = false;
            };
          };
          server = {
            port = mkOption {
              type = types.port;
              description = "Port Number";
            };
          };
          log = {
            analyticsEnabled = mkOption {
              type = types.bool;
              description = "Send Anonymous Usage Data";
              default = false;
            };
          };
        };
      };
      defaultText = literalExpression ''
        {
          auth = {
            required = capitalize config.nixflix.${serviceName}.config.hostConfig.authenticationRequired;
            method = capitalize config.nixflix.${serviceName}.config.hostConfig.authenticationMethod;
          };
          server = {
            inherit (config.nixflix.${serviceName}.config.hostConfig) port urlBase;
          };
        } // optionalAttrs config.nixflix.postgres.enable {
          log.dbEnabled = true;
          postgres = {
            user = config.nixflix.${serviceName}.user;
            host = if config.nixflix.postgres.host == null then "/run/postgresql" else config.nixflix.postgres.host;
            port = if config.nixflix.postgres.host == null then config.services.postgresql.settings.port else config.nixflix.postgres.port;
            mainDb = config.nixflix.${serviceName}.user;
            logDb = "''${config.nixflix.${serviceName}.user}-logs";
          };
        }
      '';
      example = options.literalExpression ''
        {
          update.mechanism = "internal";
          server = {
            urlbase = "localhost";
            port = 8989;
            bindaddress = "*";
          };
        }
      '';
      default = { };
      description = ''
        Attribute set of arbitrary config options.
        Please consult the documentation at the [wiki](https://wiki.servarr.com/useful-tools#using-environment-variables-for-config).

        These values are translated into environment variables (e.g. `settings.auth.method`
        becomes `${toUpper serviceBase}__AUTH__METHOD`), which ${capitalizedName} reads on
        startup and are applied *in addition to and with higher precedence than* anything
        configured through `config.hostConfig` via the API. `auth.required`/`auth.method`
        and `server.port`/`server.urlBase` default to mirroring the corresponding
        `config.hostConfig` values, so setting those is normally enough; only set these
        directly to override that derived default.

        !!! warning

            This configuration is stored in the world-readable Nix store!
            Don't put secrets here!
      '';
    };

    config = {
      apiVersion = mkOption {
        type = types.str;
        default = "v3";
        description = "Current version of the API of the service";
      };

      apiKey = secrets.mkSecretOption {
        default = null;
        description = ''
          API key for ${capitalizedName}. Can be created by running:

          ```bash
          openssl rand -hex 16
          ```
        '';
      };
    };
  };

  config = mkIf (config.nixflix.enable && cfg.enable) (mkMerge [
    (mkVirtualHost {
      inherit hostname;
      inherit (cfg.reverseProxy) expose;
      inherit (cfg.config.hostConfig) port;
      upstreamHost = cfg.connectionAddress;
      themeParkService = serviceBase;
      websocketUpgrade = true;
      largeResponseHeaders = cfg.config.hostConfig.authenticationMethod == "oidc";
    })
    {

      nixflix.${serviceName} = {
        settings = {
          auth = {
            required = mkDefault (capitalize cfg.config.hostConfig.authenticationRequired);
            method = mkDefault (capitalize cfg.config.hostConfig.authenticationMethod);
          };
          server = {
            port = mkDefault cfg.config.hostConfig.port;
            urlBase = mkDefault cfg.config.hostConfig.urlBase;
          };
        };
      };

      users = {
        groups.${cfg.group} = optionalAttrs (globals.gids ? ${cfg.group}) {
          gid = globals.gids.${cfg.group};
        };
        users.${cfg.user} = {
          inherit (cfg) group;
          home = cfg.dataDir;
          isSystemUser = true;
        }
        // optionalAttrs (globals.uids ? ${cfg.user}) { uid = globals.uids.${cfg.user}; };
      };

      networking.firewall = mkIf cfg.openFirewall { allowedTCPPorts = [ cfg.config.hostConfig.port ]; };

      # 0700: config.xml holds the API key, and the service's UMask 0002
      # (for media hardlinks) makes it 0664, readable by any local user
      # through a 0755 directory. Only the service itself uses its dataDir.
      systemd.tmpfiles.settings."10-${serviceName}" = {
        "${cfg.dataDir}".d = {
          inherit (cfg) user group;
          mode = "0700";
        };
      };

      systemd.targets = ready.mkTargets capitalizedName;

      systemd.services.${serviceName} = {
        description = capitalizedName;
        environment =
          mkServarrSettingsEnvVars (toUpper serviceBase) cfg.settings
          // optionalAttrs (cfg.config.apiKey != null && !apiKeyIsSecretRef) {
            ${apiKeyEnvVar} = toString cfg.config.apiKey;
          }
          // optionalAttrs (dbPassword != null && !dbPasswordIsSecretRef) {
            ${dbPasswordEnvVar} = toString dbPassword;
          };

        after = [
          "network.target"
          "nixflix-setup-dirs.service"
        ]
        ++ config.nixflix.serviceDependencies;
        requires = [ "nixflix-setup-dirs.service" ] ++ config.nixflix.serviceDependencies;
        wantedBy = [ "multi-user.target" ];

        serviceConfig = {
          Type = "simple";
          User = cfg.user;
          Group = cfg.group;
          ExecStart =
            if needsStartWrapper then
              pkgs.writeShellScript "${serviceName}-start" ''
                ${optionalString apiKeyIsSecretRef ''export ${apiKeyEnvVar}="$(cat ${credentialPath})"''}
                ${optionalString dbPasswordIsSecretRef ''export ${dbPasswordEnvVar}="$(cat "$CREDENTIALS_DIRECTORY/dbPassword")"''}
                exec ${getExe cfg.package} -nobrowser -data='${cfg.dataDir}'
              ''
            else
              "${getExe cfg.package} -nobrowser -data='${cfg.dataDir}'";
          ExecStartPost = mkWaitForApiScript serviceName (
            cfg
            // {
              config = waitConfig;
              # Sonarr creates its first user once it is started, and a host config written before that adds a second one
              waitForInitialUser = serviceBase == "sonarr" && cfg.settings.auth.method == "Forms";
            }
          );
          Restart = "on-failure";
          UMask = "0002";

          # Keep custom library and download paths writable, including hardlinks.
          NoNewPrivileges = mkDefault true;
          CapabilityBoundingSet = mkDefault "";
          AmbientCapabilities = mkDefault "";
          PrivateDevices = mkDefault true;
          ProtectSystem = mkDefault "full";
          ProtectControlGroups = mkDefault true;
          ProtectKernelTunables = mkDefault true;
          ProtectKernelModules = mkDefault true;
          ProtectKernelLogs = mkDefault true;
        }
        // optionalAttrs needsStartWrapper {
          LoadCredential =
            optional apiKeyIsSecretRef "apiKey:${toString cfg.config.apiKey._secret}"
            ++ optional dbPasswordIsSecretRef "dbPassword:${toString dbPassword._secret}";
        };
      };
    }
    (network.mkVpnConfinement {
      unit = serviceName;
      ports = [ cfg.config.hostConfig.port ];
      reaches = [
        "torrentClients.qbittorrent"
        "usenetClients.sabnzbd"
      ]
      ++ optional usesMediaDirs "prowlarr";
    })
  ]);
}
