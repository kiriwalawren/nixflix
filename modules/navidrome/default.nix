{
  config,
  lib,
  pkgs,
  ...
}:
let
  ready = import ../../lib/readyTargets.nix { app = "navidrome"; };
  inherit (import ../../lib/mkVirtualHosts.nix { inherit lib config; }) mkVirtualHost;
  network = import ../../lib/network.nix {
    inherit lib config;
    app = "navidrome";
    name = "Navidrome";
  };
  cfg = config.nixflix.navidrome;

  secrets = import ../../lib/secrets { inherit lib; };

  hostname = "${cfg.subdomain}.${config.nixflix.reverseProxy.domain}";

  inherit (config.nixflix) lidarr aurral;

  defaultLibraryPaths = lib.unique (
    lib.optionals lidarr.enable (map (folder: folder.path) lidarr.config.rootFolders)
    ++ lib.optional aurral.enable aurral.libraryDir
  );

in
{
  imports = [
    ./librariesService.nix
    ./setupService.nix
    ./usersService.nix
    ./plugins
  ];

  options.nixflix.navidrome = lib.mkOption {
    type = lib.types.submodule (navidrome: {
      freeformType = lib.types.attrsOf lib.types.anything;

      config.libraries = lib.listToAttrs (
        map (path: lib.nameValuePair (baseNameOf path) { path = lib.mkDefault path; }) (
          lib.filter (path: path != navidrome.config.settings.MusicFolder) defaultLibraryPaths
        )
      );

      options = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = ''
            Whether to enable the Navidrome music server.

            Uses all of the same options as [nixpkgs navidrome](https://search.nixos.org/options?channel=unstable&query=navidrome).
          '';
        };

        user = lib.mkOption {
          type = lib.types.str;
          default = "navidrome";
          description = "User account under which navidrome runs.";
        };

        group = lib.mkOption {
          type = lib.types.str;
          default = config.nixflix.globals.libraryOwner.group;
          description = "Group under which navidrome runs.";
        };

        users = lib.mkOption {
          type = lib.types.attrsOf (
            lib.types.submodule {
              options = {
                userName = lib.mkOption {
                  type = lib.types.str;
                  example = "username";
                  default = null;
                  description = "Username for the user (used to login).";
                };

                email = lib.mkOption {
                  type = lib.types.nullOr lib.types.str;
                  example = "test@example.com";
                  default = null;
                  description = "The user's email.";
                };

                mutable = lib.mkOption {
                  type = lib.types.bool;
                  example = false;
                  description = ''
                    Functions like mutableUsers in NixOS users.users."user"
                    If true, the first time the user is created, all configured options
                    are overwritten. Any modifications from the GUI will take priority,
                    and no nix configuration changes will have any effect.
                    If false however, all options are overwritten as specified in the nix configuration,
                    which means any change through the Navidrome GUI will have no effect after a rebuild.

                    Note: Passwords are only set during user creation and are never updated
                    declaratively, regardless of the mutable setting. To change a user's password,
                    use the Navidrome web interface.
                  '';
                  default = true;
                };

                isAdmin = lib.mkOption {
                  type = lib.types.bool;
                  example = true;
                  description = "Whether or not this user is an admin";
                  default = false;
                };

                password = secrets.mkSecretOption {
                  default = null;
                  description = "User's password.";
                };
              };
            }
          );
        };

        libraries = lib.mkOption {
          type = lib.types.attrsOf (
            lib.types.submodule {
              options = {
                path = lib.mkOption {
                  type = lib.types.str;
                  example = "/data/media/aurral";
                  description = "Absolute path of the library's music folder.";
                };

                defaultNewUsers = lib.mkOption {
                  type = lib.types.bool;
                  default = true;
                  description = "Whether newly created users get access to this library.";
                };
              };
            }
          );
          default = { };
          example = lib.literalExpression ''
            {
              Extra.path = "/data/media/extra";
            }
          '';
          description = ''
            Navidrome libraries in addition to `settings.MusicFolder`, which is always library 1.
            Keyed by library name. When a library is first created, every existing non-admin
            user is given access to it; admins always have access to every library.
            Libraries that are not declared here are deleted from Navidrome, also when this is
            empty. Library 1 and the music files are kept.

            By default, every Lidarr root folder and `nixflix.aurral.libraryDir` that isn't
            `settings.MusicFolder` becomes a library, each path once, named after its last path
            component.
          '';
        };

        settings = lib.mkOption {
          type = lib.types.submodule {
            freeformType = (pkgs.formats.json { }).type;

            options = {
              Port = lib.mkOption {
                type = lib.types.port;
                default = 4533;
                description = "Port number to listen to.";
              };

              Address = network.mkBindAddressOption "Bind address for the WebUI";

              MusicFolder = lib.mkOption {
                type = lib.types.str;
                default =
                  if defaultLibraryPaths != [ ] then
                    builtins.head defaultLibraryPaths
                  else
                    builtins.head lidarr.mediaDirs;
                defaultText = lib.literalExpression ''
                  the first of the Lidarr root folder paths (when Lidarr is enabled) followed by
                  config.nixflix.aurral.libraryDir (when Aurral is enabled), or
                  builtins.head config.nixflix.lidarr.mediaDirs when neither is enabled
                '';
                example = "/data/media/music";
                description = ''
                  Folder where your music library is stored. Can be read-only.
                  This becomes the default library when using multi-library setup.
                '';
              };

              DataFolder = lib.mkOption {
                type = lib.types.path;
                default = "${config.nixflix.stateDir}/navidrome";
                defaultText = lib.literalExpression ''"''${nixflix.stateDir}/navidrome"'';
                description = "Directory containing Navidrome data and configuration.";
              };

              CacheFolder = lib.mkOption {
                type = lib.types.path;
                default = "${config.nixflix.navidrome.settings.DataFolder}/cache";
                defaultText = lib.literalExpression ''"''${config.nixflix.navidrome.settings.DataFolder}/cache"'';
                description = "Directory containing Navidrome cache.";
              };

              BaseUrl = lib.mkOption {
                type = lib.types.str;
                default =
                  if config.nixflix.reverseProxy.enable then
                    "${config.nixflix.reverseProxy.httpScheme}://${hostname}"
                  else
                    "";
                example = "http://${hostname}:${toString cfg.settings.Port}";
                defaultText = lib.literalExpression ''
                  if cfg.reverseProxy.enable then
                    "''${config.nixflix.reverseProxy.httpScheme}://''${hostname}:''${cfg.settings.Port}"
                  else
                    "";
                '';
              };

              EnforceNonRootUser = lib.mkOption {
                type = lib.types.bool;
                default = true;
                example = false;
                description = ''
                  When enabled, Navidrome will exit with an error if it detects it’s running as root (UID 0).
                  This validation happens early, before any filesystem operations.
                '';
              };
            };
          };

          description = "Configuration for Navidrome, see [Navidrome configuration](https://www.navidrome.org/docs/usage/configuration-options/) for supported values.";
        };

        connectionAddress = network.mkConnectionAddressOption cfg.settings.Address;

        vpn = network.mkVpnOptions { };

        subdomain = lib.mkOption {
          type = lib.types.str;
          default = "navidrome";
          description = "Subdomain prefix for reverse proxy.";
        };

        reverseProxy = {
          expose = lib.mkOption {
            type = lib.types.bool;
            default = true;
            description = "Whether to expose Navidrome via the reverse proxy.";
          };
        };
      };
    });
  };

  config = lib.mkIf (config.nixflix.enable && cfg != null && cfg.enable) (
    lib.mkMerge [
      (mkVirtualHost {
        inherit hostname;
        inherit (cfg.reverseProxy) expose;
        port = cfg.settings.Port;
        upstreamHost = cfg.connectionAddress;
      })
      {
        assertions = [
          {
            assertion = lib.any (user: user.isAdmin) (lib.attrValues cfg.users);
            message = "At least one Navidrome user must have isAdmin = true.";
          }
        ];
      }
      {
        services.navidrome = builtins.removeAttrs cfg [
          "connectionAddress"
          "libraries"
          "plugins"
          "reverseProxy"
          "subdomain"
          "users"
          "vpn"
        ];

        systemd = {
          targets = ready.mkTargets "Navidrome";

          services.navidrome = {
            after = config.nixflix.serviceDependencies;
            requires = config.nixflix.serviceDependencies;
            serviceConfig = {
              ExecStartPost = import ../../lib/mkWaitForApi.nix { inherit pkgs; } {
                app = "navidrome";
                name = "Navidrome";
                url = "http://${cfg.connectionAddress}:${toString cfg.settings.Port}/ping";
              };
              TimeoutStartSec = 180;
              BindPaths = [
                cfg.settings.MusicFolder
              ]
              ++ lib.mapAttrsToList (_: library: library.path) cfg.libraries;
              BindReadOnlyPaths = lib.mkForce (
                [
                  "${config.security.pki.caBundle}:/etc/ssl/certs/ca-certificates.crt"
                  builtins.storeDir
                  "/etc"
                ]
                ++ lib.optionals config.services.resolved.enable [
                  "/run/systemd/resolve/stub-resolv.conf"
                  "/run/systemd/resolve/resolv.conf"
                ]
              );
            };
          };

          tmpfiles.settings.navidromeDirs = {
            "${cfg.settings.DataFolder}"."d" = lib.mkForce {
              mode = "755";
              inherit (cfg) user group;
            };
            "${cfg.settings.CacheFolder}"."d" = lib.mkForce {
              mode = "755";
              inherit (cfg) user group;
            };
            "${cfg.settings.MusicFolder}"."d" = lib.mkForce {
              group = ":${cfg.group}";
              mode = ":0775";
            };
          }
          // lib.mapAttrs' (
            _: library:
            lib.nameValuePair library.path {
              "d" = lib.mkForce {
                group = ":${cfg.group}";
                mode = ":0775";
              };
            }
          ) cfg.libraries;
        };

        users = {
          # nixpkgs' `service.navidrome.[user|group]` only gets created
          # when the value is "navidrome", so we create it here
          users.${cfg.user} = lib.mkForce (
            {
              inherit (cfg) group;
              isSystemUser = true;
            }
            // lib.optionalAttrs (config.nixflix.globals.uids ? ${cfg.user}) {
              uid = config.nixflix.globals.uids.${cfg.user};
            }
          );
        };
      }
      (network.mkVpnConfinement {
        unit = "navidrome";
        ports = [ cfg.settings.Port ];
      })
    ]
  );
}
