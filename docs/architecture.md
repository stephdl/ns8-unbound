# Architecture

**English** · [Français](fr/architecture.md) · [Español](es/architecture.md) · [Italiano](it/architecture.md) · [Deutsch](de/architecture.md)

How ns8-unbound works inside. For the daily use of the module, see the
[admin guide](admin-guide.md). For the devices, see the [client guide](client-guide.md).

The design choices and the answers of the owner are in the decision log of
[stephdl/dev#24](https://github.com/stephdl/dev/issues/24).

## Images

The module has two images, both built by `build-images.sh`.

| Image | Content |
| --- | --- |
| `unbound` | The module itself: `imageroot` and the UI. It has no container at run time. |
| `unbound-server` | Alpine with Unbound, `drill` and `ca-certificates`. The Alpine and Unbound versions are pinned in `build-images.sh` and bumped by Renovate. |

The `unbound` image carries these labels:

- `org.nethserver.max-per-node=1`. Port 53 allows one instance per node. The core enforces this
  label only in the Software Center install dialog, not in the `add-module` action.
- `org.nethserver.tcp-ports-demand=1`. The TCP port is used for the DoH route.
- `org.nethserver.rootfull=0`. The module is rootless.
- `org.nethserver.authorizations`, see [Grants](#grants).
- `org.nethserver.min-core=3.16.0`.

The `unbound-server` entrypoint does three things before it starts Unbound:

1. It copies the root trust anchor from the image to `/var/lib/unbound/root.key` if the file is
   missing, then runs `unbound-anchor`. Without Internet, the stored anchor is used.
2. It runs `install-tls`, which writes `/run/unbound-dot/dot.conf`. The file is empty when DoT
   is off or the certificate is missing, so port 53 never depends on DoT.
3. It starts `unbound -d`.

`unbound/unbound.conf` and `unbound/entrypoint.sh` follow the files of ns8-pihole. The release
checklist in the README compares them and lists the parts that differ on purpose: the listen
address and port, the TLS bundle, the includes and `install-tls`. These parts exist because this
module serves the LAN and DoT, while Pi-hole's Unbound listens only inside its pod.

## The pod

```mermaid
flowchart LR
    D["LAN devices"]
    B["DoH clients"]
    subgraph NS8["NS8 node"]
        FW["firewall, default zone<br/>53 and 853 on LISTEN_IP"]
        T["Traefik :443<br/>route unbound1, /dns-query"]
        subgraph Pod["rootless pod unbound"]
            U["unbound-server<br/>0.0.0.0:53, :853, :5380"]
        end
    end
    R["Root and authoritative<br/>DNS servers"]
    D -- "DNS, DoT" --> FW -- "LISTEN_IP:53, :853" --> U
    B -- "https://host/dns-query" --> T -- "127.0.0.1:TCP_PORT" --> U
    U --> R
```

Two systemd user units run it:

- `unbound.service` creates the pod `unbound`. The publish arguments come from three variables of
  `state/environment`: `DNS_PUBLISH`, `DOT_PUBLISH` and `DOH_PUBLISH`. An `ExecCondition` skips
  the start while `ENABLED` is not `True`.
- `unbound-server.service` runs the container in the pod. It is bound to `unbound.service`. It
  mounts the `unbound` volume on `/var/lib/unbound`, and `state/unbound.d` and `state/tls-certs`
  read only.
  - A `drill` health check asks for the version, `version.bind`, every 30 seconds. Unbound
    answers it by itself with a refusal, without Internet. Any answer passes, and no local name
    or forward can change it.
  - After three failures, podman restarts the container, in about 2 to 3 minutes. This is for a
    frozen Unbound. The pod stays.
  - An outage does not restart the container. `get-health` reports it.
  - The container still restarts after a crash (`Restart=always`), a save that needs it, an
    update, or a certificate reload that fails.
  - `unbound-anchor` runs only at start, so an old trust anchor may need a restart by hand.

Two more units help:

- `get-certificate.service` fetches the DoT certificate before the server starts. It is skipped
  when DoT is off.
- `cluster-names.timer` refreshes the names of the cluster, see [Cluster names](#cluster-names).

The pod publishes:

- `LISTEN_IP:53`, TCP and UDP, always.
- `LISTEN_IP:853`, TCP only, with DoT.
- `127.0.0.1:TCP_PORT` to the container port 5380, with DoH. Only Traefik uses it.

The pod joins no dedicated Podman network. It uses pasta, so a published port keeps the real
address of the client.

## Source addresses with pasta

Unbound filters clients with `access-control`, so it must know which source address pasta shows.
Two cases were measured on a node.

A client on the node itself, such as a Samba DC or `dig`, that queries an IPv4 listen address on
the network interface of the default route. Pasta copies that address into the pod, so it cannot
keep it as a source. Podman 5.3 and later start pasta with `--map-guest-addr 169.254.1.2`, and
Unbound sees the query coming from `169.254.1.2`. In private mode `network.conf` has the line
`access-control: 169.254.1.2/32 allow`. The address is not in the private source list, so the
firewall rules and the Traefik allow list do not change. A remote packet with this source is
dropped by the firewall.

For any other listen address, such as an IPv6 address or an address on another interface, a query
from the node reaches Unbound with the node address as its source. A private address is allowed
like any private client. A public address is refused.

The DoH publish on `127.0.0.1` is also delivered by pasta to the `eth0` address of the pod, with
a node address as source. A listener on the loopback of the pod gets nothing. For this reason,
`doh.conf` binds `0.0.0.0@5380` and sets `interface-action allow` on it. This is safe because the
pod publishes the port on the node loopback only. Port 53 keeps the `access-control` of
`network.conf`. All DoH clients reach Unbound from the same address, so they share one rate limit
when "any network" is on.

## Configuration files

The image holds `unbound.conf` with the fixed settings: DNSSEC hardening, the trust anchor, the
control socket and the CA bundle. The module writes the rest in `state/unbound.d`, mounted read
only in the container.

| File | Written by | Content |
| --- | --- | --- |
| `network.conf` | `10configure` | `access-control` lines, and `ip-ratelimit: 1000` only with "any network" |
| `doh.conf` | `10configure` | The DoH listener, empty while DoH is off |
| `advanced.conf` | `10configure` | `log-queries`, `do-ip6` and, with forward over TLS, the root `forward-zone` |
| `local.conf` | the zone compiler | Local names, forwards, cluster names |

Unbound reads the control socket `/run/unbound.ctl` inside the container. The module reaches it
with `podman exec`. Nothing listens on the node for it.

`tls-cert-bundle` stays in `unbound.conf` and not in `advanced.conf`. Unbound builds its outgoing
TLS context only at start, and a reload does not load that line.

## Zone compiler

`imageroot/pypkg/unbound_zones.py` has one pure function, `compile(state)`. It reads the state,
builds a model, and writes the text of `local.conf` once. It does no I/O, so `unit-tests/` run it
under pytest.

The model is filled by contributors that run in this order:

1. `_domains`. Each declared domain gets a zone: `static` for a closed domain, `transparent` for
   an open one, `redirect` for a wildcard domain.
2. `_wildcards`. The address of a wildcard domain, and the records with "all sub-domains", become
   `redirect` zones with `local-data`. A wildcard value has an IPv4 address and an optional IPv6
   address, written as two `local-data` lines. A wildcard has no PTR.
3. `_records`. A record in a declared domain is `local-data` of that zone. A record outside every
   domain gets its own `transparent` zone, so only that name is local and the rest of its parent
   still comes from the Internet.
4. `_cnames`. An alias to a name that has an address, in the records, in the cluster names or under
   a wildcard, is flattened to the address. Unbound does not chase a local target, so glibc
   clients would get no answer otherwise. An alias to an external name gets a `redirect` zone with
   the CNAME.
5. `_cluster`. Each cluster name is `local-data`, unless a manual row or an exclusion takes it, or
   auto-fill is off. A name inside a declared domain goes into that zone. A name outside gets its
   own `transparent` zone. A cluster name has no PTR.
6. `_ptrs`. A record with PTR gets a reverse zone, `transparent`, so it wins over the empty
   RFC 1918 zones that Unbound has by default.
7. `_forwards`. Each forward writes `domain-insecure` and `private-domain` for its domain, a
   `transparent` zone, and a `forward-zone` block. The realm forwards of Active Directory join the
   manual ones here, unless a manual forward or a local name takes the domain.
8. `_exceptions`. A name below a wildcard with no zone of its own would answer the wildcard
   address. It gets a `static` zone.

Most specific zone wins in Unbound, which is why the forwards and the PTR zones are `transparent`
zones of their own name.

Every value goes through a last guard (`_safe`) before it reaches the file. A value with a
character outside letters, digits, dot, colon and hyphen raises an error, so a hand-edited
`dns.json` cannot inject a config line.

`validate` returns NS8 field errors, such as `cname_not_alone` or `duplicate_wildcard`. The actions
call it at the input step. A restored or hand-edited `dns.json` has passed no input check, so
`drop_invalid` skips each bad row with a warning, and a restore never fails on it.

## Expired answers

`serve-expired: yes` keeps an answer usable for 86400 seconds after its TTL (`serve-expired-ttl`).
Unbound first tries for a fresh one for 1800 ms (`serve-expired-client-timeout`), then sends the
old one with a TTL of 30 at most (`serve-expired-reply-ttl`). A timeout of 0 would send old answers
every day, even with the servers up. `reload_keep_cache` keeps the old answers, a restart or a
full `reload` drops them. "Flush all" (`flush_zone .`) drops only the answers whose TTL still runs.
`get-health` flushes `iana.org` first, so an old answer cannot prove DNSSEC.

## Live apply

`set-local-names`, `set-forwards`, `set-cluster-names`, the hourly refresh and the cluster
events apply without a restart, so the cache is kept. `unbound_local.apply` does this:

1. It writes `local.conf`.
2. It runs `unbound-checkconf` on the whole config. With the pod stopped, it runs it in a
   one-shot container of the same image. A refused file is put back and the action fails.
3. It writes `dns.json`.
4. It waits up to 30 seconds for the control socket, then runs `reload_keep_cache`. If that fails
   it runs `reload`, which drops the cache. If the socket still does not answer after 30 seconds,
   it keeps the new files, skips the reload and returns success. Unbound reads them at its next
   start.
5. If the reload fails, both files are put back, so the saved state matches what Unbound runs.

`apply_if_changed` skips all this when the compiled text did not change. A lock file serializes
the writers of `dns.json`, `cluster-names.json` and `local.conf`.

`configure-module` restarts both units, which drops the cache, with these exceptions:

- Only `advanced.conf` changed: the query log, IPv6 recursion, forward over TLS. A reload is
  enough then. The save falls back to a restart when the reload fails.
- A restart is still needed when any of `ENABLED`, `LISTEN_IP`, `DNS_ANY_NETWORK`,
  `TRAEFIK_HOST`, `TRAEFIK_LETS_ENCRYPT`, `DOT_ENABLED`, `DOH_ENABLED` or `AUTOFILL_ENABLED`
  changed, because the pod publish arguments or the listeners change.
- Turning IPv6 recursion on needs a pod that already has IPv6. A pod started before the node
  got IPv6 must be restarted.
- Turning forward over TLS on needs a running Unbound that loaded `tls-cert-bundle` at start.
- Disabling the module stops and disables both units.

A renewed DoT certificate is put in use by the `certificate-changed` handler. It fetches the
files, runs `install-tls` in the container and reloads. If that fails, it restarts
`unbound-server.service`.

## Update

The core action `update-module` does this, in order:

1. It pulls the new images, installs the new `imageroot`, reloads the systemd units and updates
   `state/environment`.
2. It runs the scripts of `imageroot/update-module.d/` in alphabetical order. A script that fails
   gives a warning in the journal, and the next one runs. A script that is not executable is
   skipped.
3. It removes the `unbound-server` image of the replaced version.

`20restart` runs `try-restart` on `unbound.service` and `unbound-server.service`. A running
instance moves to the new image, and its cache is lost. An instance that is down stays down, if it
is disabled, stopped by hand or failed.

An update does not write the generated files again. These are `network.conf`, `doh.conf`,
`advanced.conf` and the variables `DNS_PUBLISH`, `DOT_PUBLISH` and `DOH_PUBLISH`. A change of their
template must ship a script in `imageroot/update-module.d/` that writes them again, with a number
lower than `20restart`. `local.conf` needs no script, because the hourly refresh compiles it again.

## Cluster names

The auto-fill feature keeps a snapshot of the cluster in `state/cluster-names.json`. The snapshot
holds raw facts:

- The nodes, from the cluster action `list-nodes`: id, name, FQDN and `main_ip`.
- The host names of the Traefik routes, from `list-routes` of the default Traefik of each node.
  Only `module-removed` leaves out the routes of the removed module. The DoH route of this
  module is a cluster name too.
- The Active Directory realms and the address of each Samba DC, from `get-configuration` of each
  DC that the cluster lists as an `ldap` provider with `schema=ad`.

`unbound_zones` resolves the addresses at compile time: the override of the node, else its
`main_ip`. A node whose `main_ip` is loopback or empty is unknown, and its names are not answered.

The snapshot is rebuilt:

- By `cluster-names.timer`, 2 minutes after the start and then every hour, with a random delay
  of up to 5 minutes.
- By the events `hosts-changed` and `fqdn-changed`. The first one refreshes a second time after
  10 seconds, because Traefik sends the event before its API lists the new route.
- By `module-removed`, which leaves out the routes and the DC of the removed module.
- By `service-ldap-changed` of a Samba module, when a DC is created or changes its address.
  OpenLDAP sends the same event, and it is ignored.
- By `configure-module` and `set-cluster-names`.

A refresh is best effort. If a call to the cluster fails, the last snapshot stays and the action
goes on. A node that has no metrics for a moment, which `list-nodes` shows as `127.0.0.1` with no
FQDN, keeps its last FQDN and address. A node that left the cluster is no longer listed, so it
loses its names. Two refreshes can run in parallel, and a snapshot older than the stored one is
dropped.

The realm forward of Active Directory follows a DC anywhere in the cluster. It stays when
auto-fill is off. It is not checked against the addresses that pasta copies into the pod: a DC
on this node at an address of the default route interface gets a forward that loops. The admin
guide tells what to do.

## State

`state/environment` holds the settings that are one value each:

| Variable | Meaning |
| --- | --- |
| `ENABLED` | The resolver is on |
| `LISTEN_IP` | IPv4 address where port 53 is published |
| `DNS_ANY_NETWORK` | Any network may query |
| `AUTOFILL_ENABLED` | Answer the names of the cluster, on by default |
| `TRAEFIK_HOST`, `TRAEFIK_LETS_ENCRYPT` | Host name and certificate request |
| `DOT_ENABLED`, `DOH_ENABLED` | DoT and DoH switches |
| `LOG_QUERIES`, `IPV6_RECURSION`, `FORWARD_TLS` | Advanced switches |
| `DNS_PUBLISH`, `DOT_PUBLISH`, `DOH_PUBLISH` | Podman publish arguments, computed |
| `DNS_FW_ADDRESS` | The address the firewall rules were applied for |

The core also sets `TCP_PORT`, the local port of the DoH route, and `UNBOUND_SERVER_IMAGE`, the
image the units run.

`state/dns.json` holds the lists, with `"version": 1`: `domains`, `records`, `forwards`,
`cluster_exclusions`, `node_overrides` and `forward_tls_servers`. A version it does not know makes
the actions fail instead of overwrite the file. A future schema change goes in
`imageroot/update-module.d/`, never in the restore.

`state/cluster-names.json` holds the cluster snapshot above.

Backup keeps `state/dns.json`, listed in `imageroot/etc/state-include.conf`, and the values of
`state/environment` that restore reads. It does not keep:

- `cluster-names.json`. The restore runs `configure-module`, which builds it again.
- The `unbound` volume. The trust anchor comes back from the image.
- The certificates in `state/tls-certs`, and the generated files of `state/unbound.d`.

Restore and clone run `configure-module` with every field except `forward_tls_servers`, which
comes back in `dns.json`, and with `lets_encrypt`, `dot_enabled`
and `doh_enabled` set to `false`, as no certificate request may happen during a restore. DoT and
DoH come back off, and the host name stays. If `LISTEN_IP` is not on the target node, or port 53
is busy there, the module comes back with `enabled` false and all the data kept. The UI shows the
banner "Listen address not available" only when the address is missing from the node. A busy
port 53 gives no banner. The IPv6 flag and the forward over TLS list are kept even
on a node without IPv6, and bad upstream rows are skipped with a warning, so a restore never
fails on them.

## Firewall

`bin/apply-dns-firewall` owns the rich rules of the module in the default zone. Each rule names
the listen address as destination, so rules of ns8-pihole on the same node are not touched.

- Private mode: 53/tcp and 53/udp, plus 853/tcp with DoT, from `10.0.0.0/8`, `172.16.0.0/12`,
  `192.168.0.0/16` and `100.64.0.0/10`. An IPv6 listen address would use `fc00::/7` and
  `fe80::/10`, but the listen address is IPv4 only for now.
- "Any network": the same ports from any source.

The helper adds the new rules before it removes the old ones, so the LAN keeps port 53 during a
switch. `DNS_FW_ADDRESS` remembers the address of the last run, and a failed removal is tried
again. The helper takes the address as a parameter, with no IPv4 assumption. Disabling the module
and `destroy-module` remove all the rules.

The DoH route follows the same policy. Traefik gets `ip_allowlist` with all the private sources,
IPv6 included, or an empty list with "any network".

## Grants

`org.nethserver.authorizations` is `node:fwadm cluster:reader traefik@any:fulladm samba@any:reader`.

- `node:fwadm`: the firewall rules.
- `cluster:reader`: `list-nodes`, for the node FQDN and address.
- `samba@any:reader`: `get-configuration` of the Samba DCs, for the realm and its address.
- `traefik@any:fulladm`: `set-certificate`, `set-route`, `get-route`, `delete-route` of the
  Traefik of this node, and `list-routes` on the Traefik of every node.

The last one is wide on purpose. The core keeps one role per agent, so the pair
`traefik@any:reader` and `traefik@node:fulladm` is not reliable: either label could win, and
`set-certificate` got a 403. The cost is route and certificate admin on every Traefik.

## Actions and events

| Action | Role |
| --- | --- |
| `configure-module` | Settings. Steps: `05validate`, `07certificate`, `08route`, `10configure`, `12cluster_names`, `15local_names`, `20firewall`, `80start_services` |
| `get-configuration` | Settings, node addresses with the state of ports 53 and 853 |
| `get-local-names`, `set-local-names` | Domains and records, the whole list each time |
| `get-forwards`, `set-forwards` | Forwards, the whole list each time |
| `get-cluster-names`, `set-cluster-names` | Cluster rows, exclusions, node overrides, auto-fill switch |
| `get-health` | Container health, DNSSEC, outgoing port 53, TLS upstreams, certificate |
| `get-statistics` | Counters of `unbound-control stats_noreset` |
| `lookup`, `flush-cache` | Tools page |
| `restore-module`, `clone-module` | See [State](#state) |

Events: `hosts-changed`, `fqdn-changed`, `module-removed`, `service-ldap-changed` refresh the
cluster names.
`certificate-changed` reloads the DoT certificate.

The first release has no migration: `dns.json` starts at version 1.

## Tests

- `unit-tests/` holds pytest tests of `imageroot/pypkg`, the compiler first, and of
  `unbound/unbound.conf`. `AGENTS.md` gives the command.
- `tests/` holds the Robot Framework suite, split by area, run on a node by the NS8 test
  infrastructure.
  The CI runs it in two scenarios: `install` installs the image under test, and `update` installs
  the last release, then updates it to that image.
