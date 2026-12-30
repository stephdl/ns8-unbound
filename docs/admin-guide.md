# Admin guide

**English** · [Français](fr/admin-guide.md) · [Español](es/admin-guide.md) · [Italiano](it/admin-guide.md) · [Deutsch](de/admin-guide.md)

This guide is for the NS8 administrator who runs the module. Setting up the devices is in the
[client guide](client-guide.md). How the module works inside is in
[architecture](architecture.md).

The examples use the instance `unbound1`, the domain `example.org` and the documentation
addresses `192.0.2.0/24`, `198.51.100.0/24` and `203.0.113.0/24`. Replace them with your own.

## What the module does

ns8-unbound is a private recursive DNS resolver with DNSSEC validation and no ad blocking. It
also answers the names you declare, forwards some domains to other DNS servers, and fills in the
names of the cluster by itself. DNS over TLS (DoT) and DNS over HTTPS (DoH) are optional.

The menu has six pages: Status, Local names, Forwarding, Tools, Settings and About.

## Before you install

The module publishes port 53, TCP and UDP, on one address of the node. That address must be free
on port 53. Other DNS servers of the node may hold it, see [Port conflicts](#port-conflicts).

Only one instance can run on a node.

Every device asks the resolver at this address. Give the node a fixed address, or a DHCP
reservation on your router.

## Install

```sh
add-module ghcr.io/stephdl/unbound:latest 1
```

The output of the command returns the instance name, for example `unbound1`.

The module is installed disabled. No service starts, and nothing new binds port 53. Turn it on in
Settings.

## Settings

Fill in the Settings page, or run `configure-module`:

```sh
api-cli run module/unbound1/configure-module --data - <<EOF
{
  "enabled": true,
  "listen_ip": "192.0.2.10",
  "dns_any_network": false
}
EOF
```

`enabled`, `listen_ip` and `dns_any_network` are required. The other fields are optional. A field
you leave out keeps its saved value.

- `enabled`: **Enable DNS resolver**. Off stops the pod and removes the firewall rules.
- `listen_ip`: **Listen address**. An IPv4 address of the node. It is empty only when `enabled` is
  false.
- `dns_any_network`: **Answer queries from any network**.
- `autofill_enabled`: answer the names of the cluster, see [Auto-fill](#auto-fill-from-the-cluster).
- `host`, `lets_encrypt`, `dot_enabled`, `doh_enabled`: see [DoT and DoH](#dns-over-tls-and-dns-over-https).
- `log_queries`: see [Query log](#query-log).
- `ipv6_recursion`: see [IPv6 recursion](#ipv6-recursion).
- `forward_tls`, `forward_tls_servers`: see [Forward over TLS](#forward-over-tls).

Each address of the node in the **Listen address** list shows the state of port 53: "port 53
free", "port 53 in use" or "port 53 used by this instance".

On a node with a public address, such as a cloud server, the list also shows the addresses of
the public interface. Choose the address of the private network when the clients are on it.
Choose the public address only to serve DoT to devices on the Internet. Port 53 stays closed to
public sources while **Answer queries from any network** is off. A query sent from the node itself
to an address of the default route interface gets no answer, because pasta copies those addresses
into the pod.

A save restarts the pod, which empties the cache, except when only the advanced settings changed.
See [architecture](architecture.md#live-apply). The switch of the Cluster nodes tab uses
`set-cluster-names` instead, so it keeps the cache.

### Errors

| Code | Meaning |
| --- | --- |
| `listen_ip_unknown` | The address is not an IPv4 address of this node |
| `port_53_in_use` | Another program holds port 53 on this address |
| `port_853_in_use` | Another program holds port 853 on this address, with DoT |
| `dot_requires_lets_encrypt` | DoT needs a host name and Let's Encrypt |
| `doh_requires_lets_encrypt` | DoH needs a host name and Let's Encrypt |
| `invalid_host` | The host name is empty with Let's Encrypt on, or is not a host name with at least one dot |
| `lets_encrypt_failed` | Traefik could not request the certificate |
| `domain_already_used_in_traefik` | Another route of Traefik already serves this host name |
| `doh_route_failed` | Traefik could not create the DoH route |
| `ipv6_unavailable` | IPv6 recursion is on, and the node has no usable IPv6 |

The errors of forward over TLS are in [that section](#forward-over-tls).

### Disabled after a restore

A restore or a clone to a node that does not have the saved address, or where port 53 is busy,
comes back disabled. All the data is kept. When the saved address is missing from the node, the
Settings page shows the banner **Listen address not available**. When port 53 is busy, no banner
shows: the resolver is only off. In both cases, choose a free address and enable the resolver
again.

## Port conflicts

The Settings page and `configure-module` test the port with a real `bind()` on the address. A busy
port gives **Port 53 is already in use on this address**, code `port_53_in_use`.

The listen address is a global address of the node. The loopback stub of `systemd-resolved` on
`127.0.0.53` never conflicts with it.

| Module on the same node | How it holds port 53 | Can it run next to ns8-unbound? |
| --- | --- | --- |
| ns8-pihole | All addresses of the node | No, whatever address ns8-unbound uses |
| ns8-adguard-home | The addresses you choose, or all of them | Yes on another address, if AdGuard Home does not listen on all |
| Samba DC | Its own dedicated address | Yes on another address. See [Active Directory](#active-directory) |
| ns8-dnsmasq with DNS on | Every address of its network interface | Only on an address of another interface |

ns8-pihole with DoT on also holds `0.0.0.0:853`. It blocks DoT of ns8-unbound on the whole node.

To free a port, turn the other DNS service off, or move it to another address.

## Allowed networks

By default only private networks can query the resolver:

- `10.0.0.0/8`
- `172.16.0.0/12`
- `192.168.0.0/16`
- `100.64.0.0/10`

The module opens port 53 in the firewall for these sources only. It also writes the matching
`access-control` lines in Unbound. The DoH route of Traefik and the `access-control` lines also
accept the private IPv6 ranges `fc00::/7` and `fe80::/10`. Ports 53 and 853 are on an IPv4
address, so they are reached over IPv4 only. Clients on the node itself, such as a Samba DC or `dig`, are
allowed too.

Turn on **Answer queries from any network** to accept every source. The page then shows the
warning **Open resolver**:

> Any host that can reach this address can use the resolver. Queries are rate limited per client,
> but you should restrict access with an external firewall to avoid abuse.

In this mode Unbound limits each client address to 1000 queries per second (`ip-ratelimit`). The
limit is off in private mode. A resolver open to the Internet can be used in DNS amplification
attacks, so do not turn this on unless you need it, and put a firewall in front.

Port 853 (DoT) and the DoH route follow the same setting. Devices outside the private networks
can use them only when this option is on. All DoH clients reach Unbound from the same address, so
they share one rate limit.

## Local names

The Local names page has two tabs: Records and Cluster nodes. Changes apply at once, without a
restart, and the cache is kept. If the resolver is off, the names are saved and answer once you
enable it. Both tabs have a search box that filters the table on the text shown, addresses
included.

### Records

A record has a name, a type and a value:

- `A`: an IPv4 address.
- `AAAA`: an IPv6 address.
- `CNAME`: an alias to another name.

Example: the name `nas.home.arpa` with the address `192.0.2.20`.

A record needs no domain. A name answers alone, and the other names of its parent still come from
the Internet, unless a domain set on the command line covers it (see Domains below).

**Answer reverse lookups (PTR)** adds a reverse record for an `A` or `AAAA` record, so a lookup
of the address returns the name. An alias has no reverse lookup.

**Also answer for all sub-domains** makes a wildcard of an `A` or `AAAA` record. For the name
`apps.home.arpa`, the name itself and every name below it answer the address. It has no PTR,
because one address can serve many names. An alias cannot be a wildcard.

A name with its own record below a wildcard answers its own record. The page marks it **Exception,
a dedicated zone will be created**. A forwarded name below a wildcard goes to its forward.

Rules for the rows:

- An alias is alone on its name (`cname_not_alone`).
- Aliases cannot point to each other (`cname_loop`).
- An alias to a name in a closed domain needs a record for that target (`cname_target_unknown`).
- An alias that points outside this server hides the names below it (`name_below_cname_alias`).
- A name cannot be both a domain set on the command line and a record that answers for all
  sub-domains (`wildcard_is_domain`).
- The same record twice (`duplicate_record`) or two wildcards on one name (`duplicate_wildcard`)
  are refused.
- A name that is forwarded cannot be an alias or a wildcard (`cname_is_forwarded`,
  `wildcard_is_forwarded`). Delete its forward first.

Names are checked: letters, digits and hyphens, separated by dots (`invalid_name`). The other
checks of the page:

- A type other than `A`, `AAAA` or `CNAME` (`invalid_type`).
- A value that is not an IPv4 address for `A` (`invalid_ipv4`), or not an IPv6 address for `AAAA`
  (`invalid_ipv6`). An IPv6 address with a `%` scope is refused.
- An alias target that is not a valid name (`invalid_cname_target`).
- An alias with **Also answer for all sub-domains** (`subdomains_on_cname`).

### Command line

`set-local-names` takes the whole list each time, and `get-local-names` returns it:

```sh
api-cli run module/unbound1/set-local-names --data - <<EOF
{
  "domains": [
    {"name": "home.arpa", "mode": "closed"}
  ],
  "records": [
    {"name": "nas.home.arpa", "type": "A", "value": "192.0.2.20", "ptr": true},
    {"name": "files.home.arpa", "type": "CNAME", "value": "nas.home.arpa", "ptr": false},
    {"name": "apps.example.org", "type": "A", "value": "192.0.2.30", "ptr": false, "subdomains": true}
  ]
}
EOF
```

#### Domains

A domain tells what happens to the names you did not add. A record needs none, and most
installations have none. The page does not show the domains. It keeps them when you add, edit or
delete a record. Choose a mode:

- **closed**: only the records you add exist. Other names of the domain do not exist and answer
  NXDOMAIN, they are never looked up on the Internet.
- **open**: your records answer first. Other names of the domain are looked up on the Internet.
  Plain records without a domain do the same and are the preferred way.
- **wildcard**: every name of the domain answers one IPv4 address, and an optional IPv6 address
  (`address` and `address6`). Without the IPv6 address, an IPv6 lookup returns an empty answer.
  A record with **Also answer for all sub-domains** does the same and is the preferred way.

Unbound already answers NXDOMAIN for the names of `home.arpa` that have no record, so `home.arpa`
needs no closed domain. Use a sub-domain of a domain you own, such as `lan.example.org`, for
another one. These are refused:

- `.local`, which is reserved for mDNS (`local_domain_refused`).
- Reverse domains such as `168.192.in-addr.arpa` (`reverse_domain_refused`). The reverse lookups
  are made from your records.
- A domain that is also forwarded (`domain_is_forwarded`). Delete its forward first.
- A domain listed twice (`duplicate_domain`).

To list the domains, run `get-local-names`. It returns the `domains` and the `records`:

```sh
api-cli run module/unbound1/get-local-names --data '{}'
```

To remove a domain, send both full lists again without it. `set-local-names` replaces both lists,
so copy the records from the output too, or they are erased. Removing a domain keeps its records.
The names without a record then follow a parent domain, a wildcard record or an alias if there is
one. Otherwise they are looked up on the Internet.

## Forwarding

Forwarding sends the questions about one domain to the DNS servers you give, instead of looking
on the Internet. Use it for names that exist only in your network: an Active Directory domain,
the names given by the DHCP of your router, reverse lookups of your LAN, a remote site over VPN.
All other names are still resolved by the module. A search box filters the list of forwards.

A forward has a domain and a list of servers. A server is `IP` or `IP#port`, for example
`198.51.100.10` or `198.51.100.11#5300`. A forward has 1 to 8 servers. In the page, separate
them with commas or spaces. On the command line, `set-forwards` takes a JSON array.

The module sets the DNSSEC and private address exceptions for the domain, so private answers and
unsigned zones work. The questions of a forwarded domain are not validated with DNSSEC.

Servers are refused when they are:

- IPv6 (`ipv6_server_refused`). Forward servers are IPv4 only for now.
- Loopback or `0.0.0.0` (`loopback_server_refused`).
- Wrong in form (`invalid_server`) or with a wrong port (`invalid_port`).
- An address that leads back to the module (`own_address_refused`): every address of the network
  interface of the default route of the node, and the listen address on port 53. Pasta
  copies those addresses into the pod, so the query would never leave the module. To forward to a
  DNS server on this node, use an address on another interface.

A domain cannot be forwarded when it is a local domain, an alias or a wildcard of Local names
(`forward_is_local_domain`, `forward_is_cname_alias`, `forward_is_wildcard`), or when it is
already forwarded (`duplicate_forward`).

### Reverse zones

To forward the reverse lookups of a LAN, type its network in **Network**, for example
`192.0.2.0/24`. The page fills **Domain** with the reverse zone, `2.0.192.in-addr.arpa`. Only
`/8`, `/16` and `/24` networks work this way.

### Active Directory

A Samba domain controller of the cluster adds a forward for its realm by itself. It appears in the
list with the tag **Active Directory**. It is added within a minute when the DC is created, and
follows a change of its address (event `service-ldap-changed`). It follows a DC anywhere in the
cluster, and it stays when auto-fill is off, so the logons keep working. A forward you add for the
same domain replaces it, and the automatic row shows **Replaced by a manual forward**. A local
domain, an alias or a wildcard of Local names on the same name replaces it too.

The automatic forward is not checked against the addresses of this node. If the DC runs on this
node, at an address of the network interface of the default route of the node, the forward
loops: pasta copies that address into the pod, so the query never leaves the module and the
realm does not resolve. Put the DC, or the listen address of the module, on another interface. Or
add a manual forward for the realm to an address that the pod can reach. The manual forward
replaces the automatic one. This cannot happen when that interface has a public address:
ns8-samba does not offer it for the DC.

The recommended setup is to let the Samba DC forward its other questions to ns8-unbound.

1. Give ns8-unbound a listen address that is not the address of the DC.
2. Set that address as the DNS forwarder of the Samba DC.
3. Keep the clients of the domain on the DC as their DNS server.

The domain controller answers the AD names. Everything else goes to ns8-unbound, with DNSSEC
validation. The DC is a client on the node or on your LAN, and both are allowed in private mode.

### Command line

```sh
api-cli run module/unbound1/set-forwards --data - <<EOF
{
  "forwards": [
    {"domain": "ad.example.org", "servers": ["198.51.100.10", "198.51.100.11"]},
    {"domain": "2.0.192.in-addr.arpa", "servers": ["198.51.100.10"]}
  ]
}
EOF
```

## Auto-fill from the cluster

On the Cluster nodes tab of Local names, the switch **Fill names from the cluster** answers:

- The host name of every Traefik route of the cluster, with the address of the node that serves it.
- The FQDN of every node, with the address of the node.
- The DoH host name of this module, when DoH is on.

The change applies at once and keeps the cache. The switch is on after the install. When it is
off, the cluster names are not answered, but the Active Directory forward stays.

The address of each node comes from the cluster. The table shows the **Cluster address**, an
**Override** and the **Address in use**. A node with no usable address, for example one at
`127.0.0.1`, is shown as unknown, and its names are not answered. Set an override with the IPv4
address of the node in your LAN when the cluster address is wrong or unknown. An override is
refused when it is not an IPv4 address (`invalid_ipv4`), when it is loopback or `0.0.0.0`
(`loopback_address_refused`), when the node does not exist (`invalid_node_id`) or when the node
already has one (`duplicate_override`).

The Records tab lists the cluster names too. Filter them with **Source**: Manual or Cluster. For a
cluster name you can:

- **Exclude** it, so it is not answered. **Include** brings it back.
- Add a manual record for the same name. The manual record wins, and the cluster row shows
  **Replaced by a manual record**.

The names refresh about every hour, and at once when a route, an FQDN, a Samba DC or a module changes. If the cluster
does not answer, the last names stay. A node that left the cluster loses its names.

## DNS over TLS and DNS over HTTPS

Both need a host name and a Let's Encrypt certificate. In Settings, fill:

- **Host name**: a public name for this server, for example `dns.example.org`. Port 80 must reach
  Traefik of this node for the certificate request. For DoH, the name must resolve to Traefik of
  this node. For DoT, the name must reach the listen address on port 853, directly or through a
  NAT forward. DoT is published on the listen address only. With a LAN listen address and a public
  name, devices outside the LAN fail unless the router forwards port 853 to it.
- **Request Let's Encrypt certificate**: on.

Then turn on one or both:

- **DNS over TLS (port 853)**: Unbound serves DoT on the listen address, port 853.
- **DNS over HTTPS**: Traefik serves `https://dns.example.org/dns-query` on port 443 and sends it
  to Unbound. Another module must not already route this host name (`domain_already_used_in_traefik`).

Both follow **Answer queries from any network**. In private mode only private sources reach them.
With DoH, all clients share the rate limit of "any network", see [Allowed networks](#allowed-networks).

A change of the host name asks Traefik for a new certificate. A renewal puts the new certificate
in use with a reload, no restart. If you turn Let's Encrypt off, DoT and DoH turn off with it. The
page warns you before you save.

The Status page shows the DoT host name, the DoH URL with a copy button, and a **Certificate**
row. It says whether the served certificate is a valid Let's Encrypt certificate, who issued it
and when it expires. It checks the certificate served by DoT, or by DoH when DoT is off. A certificate that expires in less than 14 days is flagged.

A restore or a clone brings Let's Encrypt, DoT and DoH back off. The host name stays. Turn
**Request Let's Encrypt certificate** on again first, then DoT and DoH. Turning DoT or DoH on alone
fails with `dot_requires_lets_encrypt` or `doh_requires_lets_encrypt`.

```sh
api-cli run module/unbound1/configure-module --data - <<EOF
{
  "enabled": true,
  "listen_ip": "192.0.2.10",
  "dns_any_network": false,
  "host": "dns.example.org",
  "lets_encrypt": true,
  "dot_enabled": true,
  "doh_enabled": true
}
EOF
```

## Forward over TLS

Some networks block outgoing port 53. With **Forward over TLS** the module sends every name that
is not local, cluster or forwarded to servers you choose, over TLS on port 853.

Turn it on in Settings, under Advanced, and add the **TLS upstreams**. Write each one as
`IPv4#name`, for example `203.0.113.53#dns.example.net`. Here `#name` is the TLS name of the
server, which Unbound checks against its certificate. It is not a port as in Forwarding. The
port is always 853. There is no default list.

The CA bundle of the unbound-server image checks the certificates. Unbound checks the upstream
when it connects, not when you save.

It is a manual switch. There is no automatic fallback to port 53 when every upstream fails,
because a silent fallback would leak the queries this mode protects. The Status page shows one
row per upstream, **TLS upstream** with **Reachable, certificate valid**, **Unreachable** or
**Certificate not valid**, and a health summary tells when to switch.

Rules:

- `forward_tls_servers_required`: add at least one upstream, or turn the mode off.
- `tls_name_required`: add the TLS name after `#`.
- `invalid_tls_name`: use the host name of the certificate, not a port.
- `invalid_server`: use an IPv4 address followed by `#name`.
- `ipv6_server_refused` and `loopback_server_refused`: as for forwards.
- `own_address_refused`: the address leads back to this server. The listen address is refused on
  any port, because port 853 may be the DoT of this module. An address on another interface of the
  node, such as a VPN address, is accepted.
- `duplicate_server`: the server is already in the list.

```sh
api-cli run module/unbound1/configure-module --data - <<EOF
{
  "enabled": true,
  "listen_ip": "192.0.2.10",
  "dns_any_network": false,
  "forward_tls": true,
  "forward_tls_servers": ["203.0.113.53#dns.example.net", "203.0.113.54#dns.example.net"]
}
EOF
```

## Tools

The Tools page works only while the resolver runs.

**Look up a name** asks this server a name and a type (`A`, `AAAA`, `CNAME`, `MX`, `NS`, `PTR`,
`SOA`, `SRV`, `TXT`, `CAA`), as a device of your network would. The answer can come from the
cache. The result shows:

- The response, and the answer records with their TTL.
- The DNSSEC state: **Secure** (signed and validated), **Insecure** (not signed), **Bogus** (the
  signature check failed, devices get no answer) or **Unknown**.
- The source: Local names, Cluster, Forwarding or Internet (recursion). It is an estimate from the
  saved settings. With forward over TLS on, Internet (recursion) means the TLS upstreams.
- The query time.

**Flush the cache** drops one name from the cache, so the next query fetches it again. **Flush
all** drops the cached answers that have not expired. Unbound keeps running and the statistics are
kept.

When no fresh answer comes, Unbound serves the last known one, for up to one day after it expired.
So avoid **Flush all** during an outage. An old answer can also hide a domain whose DNSSEC is
broken: flush its name to see the failure.

Both tools fail with `server_not_running` when the resolver is off. From the command line:

```sh
api-cli run module/unbound1/lookup --data '{"name": "www.iana.org", "type": "A"}'
api-cli run module/unbound1/flush-cache --data '{"name": "example.com"}'
api-cli run module/unbound1/flush-cache --data '{"all": true}'
```

The Status page shows the statistics since the last reload: queries, cache hit rate and
rate-limited queries.

## Query log

**Query log** is in Settings, under Advanced. It is off by default. Turn it on only to
troubleshoot a client.

Privacy note, as the page shows it:

> Each query is written to the cluster log with the client address and the name asked. Anyone who
> can read the cluster logs can see them. Turn it on only to troubleshoot.

The log goes to the node journal and to the cluster log with the cluster retention. Nothing is
stored in the container, and the module has no log viewer.

Failures are always logged, even with the query log off. When a name gets no answer, its reason
shows in the journal, for example a DNSSEC signature that does not validate:

```sh
journalctl -t unbound-server | grep -E 'SERVFAIL|validation failure' | grep example.org
```

## IPv6 recursion

**IPv6 recursion** lets the resolver reach the upstream DNS servers over IPv6. Clients still
connect over IPv4, because the listen address is IPv4 only. It is off by default.

The save is refused with `ipv6_unavailable` when the node has no global IPv6 address or no default
IPv6 route. If the setting was already on, for example after a restore to a node without IPv6, it
is kept, shown disabled, and not applied.

## Backup and restore

The module is included in the NS8 backup. The backup keeps the settings, and your domains,
records, forwards, exclusions, node overrides and TLS upstreams. It does not keep the cluster
names, which are rebuilt, the trust anchor, which is recreated from the image, and the
certificates.

After a restore or a clone:

- Let's Encrypt, DoT and DoH are off. Turn Let's Encrypt on again first, then DoT and DoH.
- If the saved listen address is not on the new node, or port 53 is busy there, the module is
  disabled until you choose an address.
- The cluster names come back after the first refresh.

## Update

```sh
update-module ghcr.io/stephdl/unbound:latest unbound1 --force
```

`--force` downloads the image again. Without it, an instance installed from `latest` is not updated.

An update restarts the resolver. DNS stops for a short time, and the cache is emptied. The settings
and the local names are kept.

An instance that was down before the update stays down:

- If it is disabled, enable it in Settings when you need it.
- If it had failed or was stopped by hand, fix the cause, then save in Settings.

## Status page

The Status page shows the state of the module, the listen address with a copy button, the health
and the statistics.

- **Health** shows **All good** or the number of problems. It checks the containers, **DNSSEC
  validation**, **Outgoing DNS (port 53)**, the date of the **Trust anchor updated** and the
  certificate. **Internet blocked** means no root server answers on port 53. **DNSSEC failure**
  means the validation of a signed name failed.
- With forward over TLS on, the outgoing port 53 check is replaced by one row per TLS upstream.
- **Configure your devices** gives the address to put in your DHCP server, see the
  [client guide](client-guide.md).

## Uninstall

```sh
remove-module --no-preserve unbound1
```

This removes the firewall rules, the DoH route and, when no other route uses the name, the
Let's Encrypt request.
