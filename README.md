# ns8-unbound

Private recursive DNS resolver with DNSSEC validation for [NethServer 8](https://github.com/NethServer/ns8-core).

The module runs [Unbound](https://nlnetlabs.nl/projects/unbound/) in a rootless Podman pod. The `unbound-server` image runs `unbound-anchor` and keeps `root.key` in the `unbound` volume.

Slice 1 publishes no port at all. Unbound listens on `127.0.0.1:5335` inside the pod only, and nothing new binds port 53 on the node.

## Install

Only one instance per node is allowed. Instantiate the module with:

    add-module ghcr.io/stephdl/unbound:latest 1

The output of the command returns the instance name. Example:

    {"module_id": "unbound1", "image_name": "unbound", "image_url": "ghcr.io/stephdl/unbound:latest"}

The module is installed disabled. No service starts at install.

In private mode, clients on the node itself, such as Samba DC or dig, can query an IPv4 listen address that is on the network interface of the default route. Pasta then shows their queries to Unbound as coming from 169.254.1.2, which the module allows. For any other listen address, such as an IPv6 address or an address on another interface, a query from the node reaches Unbound with the node address as its source. A private address is allowed like any private client, and a public address is refused.

## Configure

This step is temporary. It only starts the pod and the `unbound-server` container, so the service can be tested. A later slice replaces it with an `enabled` switch.

    api-cli run module/unbound1/configure-module --data '{}'

The Forwarding page sends the queries of a domain, for example an Active Directory domain or a reverse zone, to the DNS servers you give. The servers are IPv4 only, written `IP` or `IP#port`. The module refuses every address of the network interface that holds the node main address, and its own listen address on port 53, because the query would never leave the module. To forward to a DNS server on this node, use an address on another interface.

## Uninstall

    remove-module --no-preserve unbound1

## Release checklist

- Compare `unbound/unbound.conf`, `unbound/entrypoint.sh` and the `drill` health check of `imageroot/systemd/user/unbound-server.service` with [stephdl/ns8-pihole](https://github.com/stephdl/ns8-pihole). Only the header comment of `unbound.conf` may differ.

## Running tests locally

This module uses the NS8 standard testing infrastructure. For instructions on how to run the test suite locally, refer to the [Running tests locally](https://github.com/NethServer/ns8-github-actions/blob/v1/README.md#running-tests-locally) section of the ns8-github-actions README.

## UI translation

Translated with [Weblate](https://hosted.weblate.org/projects/ns8/).

To setup the translation process:

- add [GitHub Weblate app](https://docs.weblate.org/en/latest/admin/code-hosting.html#code-hosting-github-notifications) to your repository
- add your repository to [hosted.weblate.org](https://hosted.weblate.org) or ask a NethServer developer to add it to ns8 Weblate project
