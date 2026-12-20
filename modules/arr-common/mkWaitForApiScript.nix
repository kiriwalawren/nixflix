{ lib, pkgs }:
serviceName: cfg:
pkgs.writeShellScript "${serviceName}-wait-for-api" (
  let
    serviceConfig = cfg.config;
    mkSecureCurl = import ../../lib/mk-secure-curl.nix { inherit lib pkgs; };
    capitalizedName =
      lib.toUpper (builtins.substring 0 1 serviceName) + builtins.substring 1 (-1) serviceName;
  in
  ''
    BASE_URL="http://${cfg.connectionAddress}:${builtins.toString serviceConfig.hostConfig.port}${serviceConfig.hostConfig.urlBase}/api/${serviceConfig.apiVersion}"

    echo "Waiting for ${capitalizedName} API to be available..."
    for i in {1..90}; do
      if ${
        mkSecureCurl serviceConfig.apiKey {
          url = "$BASE_URL/system/status";
          extraArgs = "-f";
        }
      } >/dev/null 2>&1${
        lib.optionalString (cfg.waitForInitialUser or false)
          " && ${
             mkSecureCurl serviceConfig.apiKey {
               url = "$BASE_URL/config/host";
               extraArgs = "-f";
             }
           } 2>/dev/null | ${pkgs.jq}/bin/jq -e '.username != \"\"' >/dev/null"
      }; then
        echo "${capitalizedName} API is available"
        exit 0
      fi
      echo "Waiting for ${capitalizedName} API... ($i/90)"
      sleep 1
    done

    echo "${capitalizedName} API not available after 90 seconds" >&2
    exit 1
  ''
)
