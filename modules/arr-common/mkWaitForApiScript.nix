{ lib, pkgs }:
serviceName: serviceConfig:
pkgs.writeShellScript "${serviceName}-wait-for-api" (
  let
    mkSecureCurl = import ../../lib/mk-secure-curl.nix { inherit lib pkgs; };
    capitalizedName =
      lib.toUpper (builtins.substring 0 1 serviceName) + builtins.substring 1 (-1) serviceName;
    inherit (serviceConfig.hostConfig) bindAddress;
    # Same mapping as the service's `connectionAddress` option, which callers
    # don't pass (they pass `cfg.config`). With a wildcard bind the request
    # would carry `Host: 0.0.0.0`, which Servarr's host filter rejects (400)
    # as soon as Allowed Hosts is set.
    connectionAddress = if bindAddress == "0.0.0.0" then "127.0.0.1" else bindAddress;
  in
  ''
    BASE_URL="http://${connectionAddress}:${builtins.toString serviceConfig.hostConfig.port}${serviceConfig.hostConfig.urlBase}/api/${serviceConfig.apiVersion}"

    echo "Waiting for ${capitalizedName} API to be available..."
    for i in {1..90}; do
      if ${
        mkSecureCurl serviceConfig.apiKey {
          url = "$BASE_URL/system/status";
          extraArgs = "-f";
        }
      } >/dev/null 2>&1; then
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
