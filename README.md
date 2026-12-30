# ns8-unbound

**English** · [Français](README.fr.md) · [Español](README.es.md) · [Italiano](README.it.md) · [Deutsch](README.de.md)

Private recursive DNS resolver with DNSSEC validation for [NethServer 8](https://github.com/NethServer/ns8-core).

The module runs [Unbound](https://nlnetlabs.nl/projects/unbound/) in a rootless Podman pod. It has no ad blocking. It answers your local names, forwards chosen domains to other DNS servers, fills in the names of the cluster, and can serve DNS over TLS and DNS over HTTPS.

## Documentation

- [Admin guide](docs/admin-guide.md): install, settings, local names, forwarding, DoT and DoH, tools, backup.
- [Client guide](docs/client-guide.md): set up the devices, DHCP, DoT and DoH.
- [Architecture](docs/architecture.md): how the module works inside.

## Install

Run one instance per node. `add-module` does not block a second one, but port 53 will. Instantiate
the module with:

    add-module ghcr.io/stephdl/unbound:latest 1

The output of the command returns the instance name. Example:

    {"module_id": "unbound1", "image_name": "unbound", "image_url": "ghcr.io/stephdl/unbound:latest"}

The module is installed disabled. Open its Settings page, choose the listen address and enable the resolver. See the [admin guide](docs/admin-guide.md#settings).

## Uninstall

    remove-module --no-preserve unbound1

## Release checklist

- Compare `unbound/unbound.conf`, `unbound/entrypoint.sh` and the `drill` health check of `imageroot/systemd/user/unbound-server.service` with [stephdl/ns8-pihole](https://github.com/stephdl/ns8-pihole). They must match, except for the parts each module needs: the header comment, the `interface` line (`0.0.0.0@53` here, `127.0.0.1@5335` in Pi-hole), `tls-cert-bundle`, the two `include:` lines, the `install-tls` line of `entrypoint.sh` and the port of the health check.

## Running tests locally

This module uses the NS8 standard testing infrastructure. For instructions on how to run the test suite locally, refer to the [Running tests locally](https://github.com/NethServer/ns8-github-actions/blob/v1/README.md#running-tests-locally) section of the ns8-github-actions README.

## Translations

The UI is translated into English, French, Italian, German, Spanish, Portuguese, Brazilian
Portuguese, Basque, Arabic, Tamil and Ukrainian, in `ui/public/i18n/<lang>/translation.json`.
This README and the pages of `docs/` are translated into French, Spanish, Italian and German, in
`README.<lang>.md` and `docs/<lang>/`.
