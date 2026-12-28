# Network options and VPN confinement for the app at `nixflix.<app>`. See docs/adrs/0004-app-networking.md.
{
  lib,
  config,
  app,
  name,
}:
let
  inherit (lib) mkOption types literalExpression;

  get = path: lib.getAttrFromPath (lib.splitString "." path) config.nixflix;
  cfg = get app;
  confined = config.nixflix.vpn.enable && cfg.vpn.enable;
in
rec {
  # follows: path of the `vpn` options to take the defaults from
  mkVpnOptions =
    {
      default ? false,
      follows ? null,
      note ? "",
    }:
    let
      namespaceSource = if follows == null then "vpn" else follows;
    in
    {
      enable = mkOption (
        {
          type = types.bool;
          default = if follows == null then default else (get follows).enable;
          description = ''
            Whether to route ${name} traffic through the VPN.

            When `false`, ${name} bypasses the VPN.
            When `true`, ${name} is confined to the WireGuard network namespace (requires `nixflix.vpn.enable = true`).
          ''
          + lib.optionalString (note != "") "\n${note}";
        }
        // lib.optionalAttrs (follows != null) {
          defaultText = literalExpression "config.nixflix.${follows}.enable";
        }
      );

      namespace = mkOption {
        type = types.str;
        default = (get namespaceSource).namespace;
        defaultText = literalExpression "config.nixflix.${namespaceSource}.namespace";
        description = "Name of the VPN network namespace to confine ${name} to when `vpn.enable = true`.";
      };
    };

  defaultBindAddress =
    if confined then
      config.vpnNamespaces.${cfg.vpn.namespace}.namespaceAddress
    else if cfg.openFirewall or false then
      "0.0.0.0"
    else
      "127.0.0.1";

  mkBindAddressOption =
    description:
    mkOption {
      type = types.str;
      default = defaultBindAddress;
      defaultText = literalExpression ''
        if config.nixflix.vpn.enable && config.nixflix.${app}.vpn.enable
        then config.vpnNamespaces.''${config.nixflix.${app}.vpn.namespace}.namespaceAddress
        else if config.nixflix.${app}.openFirewall then "0.0.0.0"
        else "127.0.0.1"
      '';
      example = "0.0.0.0";
      inherit description;
    };

  mkConnectionAddressOption =
    bindAddress:
    mkOption {
      type = types.str;
      default =
        if
          builtins.elem bindAddress [
            "0.0.0.0"
            "::"
            "[::]"
            "*"
          ]
        then
          "127.0.0.1"
        else
          bindAddress;
      defaultText = "The bind address of ${name}, or `127.0.0.1` when it listens on every address";
      example = "10.0.0.5";
      description = ''
        Address that services on this machine use to connect to ${name}: other apps, the reverse proxy
        and the setup services of ${name}.

        Only set it when they reach ${name} at an address other than the one it listens on, such as when
        each app runs in its own network namespace. The address must then be reachable from the host and
        from the reverse proxy.
      '';
    };

  # A confined app cannot connect to an app outside the namespace
  mkReachAssertions = map (other: {
    assertion = (cfg.vpn.enable && (get other).enable) -> (get other).vpn.enable;
    message = "${name} is VPN-confined but `nixflix.${other}` is not. Services inside the VPN namespace cannot reach services outside it. Set `nixflix.${other}.vpn.enable = true` or disable VPN for ${name}.";
  });

  # ports: what the host and `nixflix.vpn.allowedIngress` can reach. reaches: apps this one connects to
  mkVpnConfinement =
    {
      unit,
      ports ? [ ],
      reaches ? [ ],
    }:
    lib.mkMerge [
      {
        assertions = [
          {
            assertion = cfg.vpn.enable -> config.nixflix.vpn.enable;
            message = "`nixflix.${app}.vpn.enable = true` requires `nixflix.vpn.enable = true`.";
          }
        ]
        ++ mkReachAssertions reaches;
      }
      (lib.mkIf confined {
        systemd.services.${unit}.vpnConfinement = {
          enable = true;
          vpnNamespace = cfg.vpn.namespace;
        };
        vpnNamespaces.${cfg.vpn.namespace}.portMappings = map (port: {
          from = port;
          to = port;
          protocol = "tcp";
        }) ports;
      })
    ];
}
