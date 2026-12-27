# 0004: How apps listen, connect and are reached

## Status

Accepted, 2026-12-17.

## Context

Nixflix runs many apps that connect to each other, that people open in a browser, and that may have to stay inside a
VPN. Each of these affects the address an app uses. The rules grew one problem at a time:

- Web UIs used to listen on every address, so they were
  [reachable from the network by accident](https://github.com/kiriwalawren/nixflix/issues/364).
- After that was fixed, opening the firewall for an app
  [did nothing on its own](https://github.com/kiriwalawren/nixflix/issues/453), because the app still only listened
  locally.
- The address an app listens on is not always one that others can use. `0.0.0.0` means every address, and the arr apps
  [reject requests sent to it](https://github.com/kiriwalawren/nixflix/pull/465).

Apps also worked out these addresses separately. They did not all agree, and one had a VPN option that did not confine
it.

## Decision

We will keep two addresses for every app: the bind address, where it listens, and the connection address, where other
services on the machine connect to it.

### Bind address

The bind address is where an app listens. The first that applies:

| Situation                             | Address                          |
| ------------------------------------- | -------------------------------- |
| The user set one                      | That address                     |
| The app is confined to the VPN        | The address of the VPN namespace |
| `openFirewall` opens the app's web UI | `0.0.0.0`                        |
| Otherwise                             | `127.0.0.1`                      |

The option is called `bindAddress`, unless the app already has a setting for it, such as
`nixflix.navidrome.settings.Address`.

Some apps always listen on every address, such as Pinchflat and Aurral. The firewall keeps those off the network.

### Connection address

`connectionAddress` is the address that services on the same machine use to connect to an app. That includes other apps,
the reverse proxy, and the app's own setup services. It is not the address people open in a browser.

By default it follows from where the app listens:

| The app listens on                            | `connectionAddress`                                          |
| --------------------------------------------- | ------------------------------------------------------------ |
| `127.0.0.1`                                   | `127.0.0.1`                                                  |
| Every address, such as `0.0.0.0`, `::` or `*` | `127.0.0.1`                                                  |
| A specific address, such as `192.168.1.10`    | That address, because the app does not answer on `127.0.0.1` |
| The VPN namespace                             | The address of the namespace                                 |

Apps without a bind address option use the namespace address when they are confined, and `127.0.0.1` otherwise.

Users can set it when the host and the reverse proxy reach the app at another address than the one it listens on, such
as when each app runs in its own network namespace.

Code that connects to an app always uses its `connectionAddress`. It never uses the bind address, and never assumes
`127.0.0.1`.

### VPN

Apps that connect to the internet have the options `vpn.enable` and `vpn.namespace`. Confining an app puts its main
service in a separate network namespace, where the VPN is the only way out.

1. The main service gets `vpnConfinement`, and its web UI gets a port mapping. The mapping lets the host reach the app,
   and also the networks in `nixflix.vpn.allowedIngress`. An app that nothing outside the namespace uses, such as
   FlareSolverr, does not get one.
1. Setup services stay outside the namespace. They reach the app on its `connectionAddress`.
1. A confined app cannot reach an app outside the namespace. The app that makes the connection lists the other one in
   `reaches`, which adds an assertion that it is confined too.
1. An assertion also requires `nixflix.vpn.enable`. An app must never run outside the VPN when the user asked for it to
   be inside.
1. Confinement is off by default, except for download clients. FlareSolverr does the same as Prowlarr.

### Proxies

Every web UI is added to the reverse proxy with `mkVirtualHost`, which supports both nginx and Caddy. It uses the
options `subdomain` and `reverseProxy.expose`.

Each app gets its own subdomain. We do not use paths, because
[some apps cannot run under one](https://github.com/kiriwalawren/nixflix/pull/107).

An app that reads the client's address from forwarded headers only trusts those headers from the reverse proxy.
Otherwise a client could pretend to be another. For a confined app, the proxy's address is the `bridgeAddress` of the
namespace and not `127.0.0.1`.

A proxy for an app's own outgoing traffic is an ordinary setting of that app, such as
`nixflix.seerr.settings.network.proxy`. Its username and password are secrets, as described in
[0002](0002-secret-options.md).

### Shared code

`lib/network.nix` creates the options, the port mappings and the assertions above. Given an app's option path and name,
it provides:

- `mkBindAddressOption` and `mkConnectionAddressOption` for the two addresses.
- `mkVpnOptions` for `vpn.enable` and `vpn.namespace`.
- `mkVpnConfinement`, which confines the main service, maps its ports and adds the assertions. `reaches` lists the apps
  it connects to.

An app uses these and does not write its own version.

## Considered Options

- Listen on every address and rely on the firewall. One wrong firewall rule would then expose every app.
- Use one address for listening and connecting. This does not work for `0.0.0.0`.
- Make the connection address read-only. Nixflix could then not support setups where an app is reached at another
  address than the one it listens on.
- Work out the connection address in each app. This is what we did, and the apps drifted apart.
- Run the setup services in the namespace as well. They can already reach the app from outside, and would lose access to
  everything else on the host.

## Consequences

Better:

- Apps are not reachable from the network until the user asks for it.
- A change to how an app listens does not affect the code that connects to it.
- `tests/unit-tests/networking.nix` checks the addresses, proxy and VPN of every app. It fails when an app with a VPN
  option is missing from its list.

Worse:

- Using an app directly from another device needs an extra setting.
- Confining one app can mean that others have to be confined too.
- Apps that always listen on every address depend on the firewall.
