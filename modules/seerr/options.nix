{
  config,
  lib,
  pkgs,
  ...
}:
with lib;
let
  secrets = import ../../lib/secrets { inherit lib; };
  network = import ../../lib/network.nix {
    inherit lib config;
    app = "seerr";
    name = "Seerr";
  };
in
{
  options.nixflix.seerr = {
    enable = mkEnableOption "Seerr media request manager";

    package = mkPackageOption pkgs "seerr" { };

    apiKey = secrets.mkSecretOption {
      description = ''
        API key for Seerr. Can be created with:

        ```bash
        uuidgen | base64
        ```
      '';
    };

    postgres.password = secrets.mkSecretOption {
      nullable = true;
      default = null;
      description = ''
        Password Seerr uses to connect to the external PostgreSQL server set in
        `nixflix.postgres.host`. Required when that option is set, ignored for
        the local server. Seerr connects as the role `nixflix.seerr.user` to a
        database of the same name, which must already exist (see
        `nixflix.postgres.host`).
      '';
    };

    externalUrlScheme = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "https";
      description = ''
        Scheme to use for external linking to other services
        from within Seerr.
      '';
    };

    user = mkOption {
      type = types.str;
      default = "seerr";
      description = "User under which the service runs";
    };

    group = mkOption {
      type = types.str;
      default = "seerr";
      description = "Group under which the service runs";
    };

    dataDir = mkOption {
      type = types.path;
      default = "${config.nixflix.stateDir}/seerr";
      defaultText = literalExpression ''"''${nixflix.stateDir}/seerr"'';
      description = "Directory containing Seerr data and configuration";
    };

    port = mkOption {
      type = types.port;
      default = 5055;
      description = "Port on which Seerr listens";
    };

    bindAddress = network.mkBindAddressOption "Address Seerr listens on.";

    openFirewall = mkOption {
      type = types.bool;
      default = false;
      description = "Open port in firewall for Seerr. Also makes Seerr listen on all interfaces unless `bindAddress` is set.";
    };

    subdomain = mkOption {
      type = types.str;
      default = "seerr";
      description = "Subdomain prefix for reverse proxy.";
    };

    reverseProxy = {
      expose = mkOption {
        type = types.bool;
        default = true;
        description = "Whether to expose Seerr via the reverse proxy.";
      };
    };

    vpn = network.mkVpnOptions { };

    connectionAddress = network.mkConnectionAddressOption config.nixflix.seerr.bindAddress;
  };

  config = {
    warnings =
      lib.optional (config.nixflix.seerr.externalUrlScheme != null)
        "nixflix.seerr.externalUrlScheme is deprecated; it does not need to be set; It will be removed in a future version.";
  };
}
