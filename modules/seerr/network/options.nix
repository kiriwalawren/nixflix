{ lib, ... }:
with lib;
let
  secrets = import ../../../lib/secrets { inherit lib; };
in
{
  options.nixflix.seerr.settings.network = mkOption {
    type = types.submodule {
      options = {
        trustProxy = mkOption {
          type = types.bool;
          default = false;
          description = ''
            Read client IP addresses from the `X-Forwarded-For` header set by a reverse proxy.

            Seerr uses the left-most address in that header. Clients can forge it if they can reach
            Seerr directly, or if the proxy appends to the header they send instead of overwriting it.
            See the [Express documentation](https://expressjs.com/en/guide/behind-proxies.html).
          '';
        };

        forceIpv4First = mkOption {
          type = types.bool;
          default = false;
          description = "Connect to external services over IPv4 only. Seerr calls this \"Force IPv4 Resolution First\".";
        };

        apiRequestTimeout = mkOption {
          type = types.ints.unsigned;
          default = 10000;
          description = "Maximum time in milliseconds to wait for external services such as Radarr and Sonarr (0 = no timeout)";
        };

        dnsCache = mkOption {
          type = types.submodule {
            options = {
              enabled = mkOption {
                type = types.bool;
                default = false;
                description = "Cache DNS lookups";
              };
              forceMinTtl = mkOption {
                type = types.ints.unsigned;
                default = 0;
                description = "Minimum time in seconds to cache a DNS lookup";
              };
              forceMaxTtl = mkOption {
                type = types.ints.between (-1) 2147483647;
                default = -1;
                description = "Maximum time in seconds to cache a DNS lookup (-1 = unlimited)";
              };
            };
          };
          default = { };
          description = "DNS cache settings";
        };

        proxy = mkOption {
          type = types.submodule {
            options = {
              enabled = mkOption {
                type = types.bool;
                default = false;
                description = "Send Seerr's outgoing HTTP(S) requests through a proxy server";
              };
              hostname = mkOption {
                type = types.str;
                default = "";
                description = "Proxy server hostname. Required when the proxy is enabled.";
              };
              port = mkOption {
                type = types.port;
                default = 8080;
                description = "Proxy server port";
              };
              useSsl = mkOption {
                type = types.bool;
                default = false;
                description = "Use SSL to connect to the proxy server";
              };
              user = secrets.mkSecretOption {
                default = "";
                description = "Proxy username";
              };
              password = secrets.mkSecretOption {
                default = "";
                description = "Proxy password";
              };
              bypassFilter = mkOption {
                type = types.str;
                default = "";
                example = "*.example.com,jellyfin.lan";
                description = "Comma-separated addresses that bypass the proxy. Use `*.` as a wildcard for subdomains.";
              };
              bypassLocalAddresses = mkOption {
                type = types.bool;
                default = true;
                description = "Bypass the proxy for local addresses";
              };
            };
          };
          default = { };
          description = "Outgoing HTTP(S) proxy settings";
        };
      };
    };
    default = { };
    description = ''
      Network settings for Seerr. Seerr is restarted when these differ from its current settings.

      Seerr's CSRF protection is not available here, because it blocks the API writes Nixflix configures Seerr with.
    '';
  };
}
