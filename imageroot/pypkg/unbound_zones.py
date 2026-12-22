#
# Copyright (C) 2026 Nethesis S.r.l.
# SPDX-License-Identifier: GPL-3.0-or-later
#

# Local names and forwards: validation and compilation of state/dns.json into the text of
# unbound.d/local.conf. Pure functions, no I/O, so they run in the unit tests.
#
# compile() builds a model, then emits it once. Each feature is one
# contributor that adds zones and data to the model, run in order.

import ipaddress
import re

TTL = 300
VERSION = 1
# Forward over TLS: the port is fixed, the text after # is the TLS name of the upstream
TLS_PORT = 853

ZONE_TYPES = {"closed": "static", "open": "transparent", "wildcard": "redirect"}
ADDRESS_TYPES = ("A", "AAAA")

_LABEL = re.compile(r"[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?")
# The only characters compile writes inside a quoted value: Unbound reads a backslash as an escape
_SAFE = re.compile(r"[a-z0-9.:-]+")


def normalize_name(name):
    return str(name).strip().lower().rstrip(".")


def _normalize_value(rtype, value):
    value = str(value).strip()
    if rtype == "CNAME":
        return normalize_name(value)
    try:
        # IPv6 is stored compressed, so one address has one spelling
        return str(ipaddress.ip_address(value))
    except ValueError:
        return value


def split_server(server):
    """Return (address, port text or None) of a server written IP or IP#port."""
    address, sep, port = str(server).strip().partition("#")
    return address, (port if sep else None)


def _normalize_server(server):
    address, port = split_server(server)
    try:
        address = str(ipaddress.ip_address(address))
    except ValueError:
        pass
    return address if port is None else f"{address}#{port}"


def normalize_tls_server(server):
    """Return a forward over TLS upstream written IP#name with a compressed IP and a lowercase name."""
    address, sep, name = str(server).strip().partition("#")
    try:
        address = str(ipaddress.ip_address(address))
    except ValueError:
        pass
    return f"{address}#{normalize_name(name)}" if sep else address


def _normalize_tls_servers(servers):
    # A hand-edited string would be read one character at a time
    if not isinstance(servers, list):
        return []
    return [normalize_tls_server(server) for server in servers]


def _normalize_forward(item):
    servers = item.get("servers")
    # A hand-edited string would be read one character at a time
    if not isinstance(servers, list):
        servers = []
    return {"domain": normalize_name(item.get("domain", "")),
            "servers": [_normalize_server(server) for server in servers]}


def _normalize_domain(item):
    domain = {"name": normalize_name(item.get("name", "")), "mode": item.get("mode")}
    if domain["mode"] == "wildcard":
        # A missing address stays empty, validate() refuses it
        domain["address"] = _normalize_value("A", item.get("address") or "")
        domain["address6"] = _normalize_value("AAAA", item.get("address6") or "")
    return domain


def normalize(state):
    """Return a copy of state with lowercase names without the trailing dot, compressed IPv6,
    the wildcard defaults, and ptr turned off on CNAME and wildcard rows."""
    domains = [_normalize_domain(item) for item in state.get("domains", [])]
    records = []
    for item in state.get("records", []):
        rtype = item.get("type")
        # Kept as sent on a CNAME, so validate() can refuse it
        subdomains = bool(item.get("subdomains"))
        records.append({
            "name": normalize_name(item.get("name", "")),
            "type": rtype,
            "value": _normalize_value(rtype, item.get("value", "")),
            "ptr": bool(item.get("ptr")) and rtype in ADDRESS_TYPES and not subdomains,
            "subdomains": subdomains,
        })
    forwards = [_normalize_forward(item) for item in state.get("forwards", [])]
    return {
        "domains": domains,
        "records": records,
        "forwards": forwards,
        "cluster_exclusions": _normalize_exclusions(state.get("cluster_exclusions", [])),
        "node_overrides": [_normalize_override(item) for item in state.get("node_overrides", [])],
        # Kept here because the local names, forwards and cluster actions write the normalized state back
        "forward_tls_servers": _normalize_tls_servers(state.get("forward_tls_servers", [])),
        "cluster": state.get("cluster") if isinstance(state.get("cluster"), dict) else {},
        "autofill": bool(state.get("autofill", True)),
    }


def _normalize_exclusions(names):
    exclusions = []
    for name in names:
        name = normalize_name(name)
        if name not in exclusions:
            exclusions.append(name)
    return exclusions


def _node_id(value):
    """Return value as a node id, None when it is not one."""
    # bool is an int subclass: true would read as node 1
    if isinstance(value, bool):
        return None
    try:
        return int(value)
    except (TypeError, ValueError):
        return None


def _normalize_override(item):
    node_id = _node_id(item.get("node_id"))
    return {"node_id": item.get("node_id") if node_id is None else node_id,
            "address": _normalize_value("A", item.get("address") or "")}


def is_valid_name(name):
    if not name or len(name) > 253:
        return False
    # fullmatch: a $ anchor accepts a final newline, which would split the config line
    return all(_LABEL.fullmatch(label) for label in name.split("."))


def is_local(name):
    # .local belongs to mDNS
    return name == "local" or name.endswith(".local")


def is_reverse(name):
    return any(name == zone or name.endswith("." + zone) for zone in ("in-addr.arpa", "ip6.arpa"))


def _in_zone(name, zone):
    return name == zone or name.endswith("." + zone)


def _error(field, value, error):
    return {"field": field, "parameter": field.rsplit(".", 1)[-1], "value": value, "error": error}


def _name_error(name):
    if not is_valid_name(name):
        return "invalid_name"
    if is_local(name):
        return "local_domain_refused"
    return None


def _value_error(rtype, value):
    if rtype == "A":
        try:
            ipaddress.IPv4Address(value)
        except ValueError:
            return "invalid_ipv4"
    elif rtype == "AAAA":
        try:
            # A scope id after % is free text, it could inject config lines
            if ipaddress.IPv6Address(value).scope_id is not None:
                return "invalid_ipv6"
        except ValueError:
            return "invalid_ipv6"
    elif rtype != "CNAME":
        return None
    elif not is_valid_name(value):
        return "invalid_cname_target"
    elif is_local(value):
        return "local_domain_refused"
    return None


def _resolve(cnames, name):
    """Follow local CNAMEs from name. Return (final name, True on a loop)."""
    seen = {name}
    while name in cnames:
        name = cnames[name]
        if name in seen:
            return name, True
        seen.add(name)
    return name, False


def _wildcard_values(domains, records, forwards, name):
    """Return the (type, value) pairs a wildcard gives to name, an empty list when name is not
    covered by one. The nearest zone decides: a closed or open domain, a forward or a name with
    its own record below a wildcard is not covered."""
    zones = {}
    for item in domains:
        values = None
        if item["mode"] == "wildcard":
            values = [("A", item["address"])] + ([("AAAA", item["address6"])] if item["address6"] else [])
        zones[item["name"]] = values
    for item in records:
        if item["type"] not in ADDRESS_TYPES:
            continue
        if item["subdomains"]:
            zones[item["name"]] = (zones.get(item["name"]) or []) + [(item["type"], item["value"])]
        else:
            zones.setdefault(item["name"], None)
    for domain_name in forwards:
        zones.setdefault(domain_name, None)
    best = _longest_zone(zones, name)
    return (zones[best] or []) if best else []


def validate(state):
    """Return the NS8 field errors of state, an empty list when it is valid.
    The field holds the index of the row in the sent list."""
    errors = []
    norm = normalize(state)

    # A static or transparent zone on the same name would hide the forward
    forwarded = {item["domain"] for item in norm["forwards"]}
    seen_domains = set()
    domain_modes = {}
    for i, (raw, item) in enumerate(zip(state.get("domains", []), norm["domains"])):
        field = f"domains.{i}.name"
        name = item["name"]
        error = _name_error(name)
        if not error and is_reverse(name):
            error = "reverse_domain_refused"
        if not error and name in seen_domains:
            error = "duplicate_domain"
        if not error and name in forwarded:
            error = "domain_is_forwarded"
        if error:
            errors.append(_error(field, raw.get("name"), error))
            continue
        if item["mode"] not in ZONE_TYPES:
            # Only a hand-edited dns.json gets here, the input schema has an enum
            errors.append(_error(f"domains.{i}.mode", item["mode"], "invalid_mode"))
            continue
        if item["mode"] == "wildcard":
            address_error = _value_error("A", item["address"])
            address6_error = _value_error("AAAA", item["address6"]) if item["address6"] else None
            if address_error:
                errors.append(_error(f"domains.{i}.address", raw.get("address"), address_error))
            if address6_error:
                errors.append(_error(f"domains.{i}.address6", raw.get("address6"), address6_error))
            if address_error or address6_error:
                continue
        seen_domains.add(name)
        domain_modes[name] = item["mode"]

    wildcard_domains = {name for name, mode in domain_modes.items() if mode == "wildcard"}

    # Rows without a row error, for the checks across rows
    valid = []
    for i, (raw, item) in enumerate(zip(state.get("records", []), norm["records"])):
        if item["type"] not in ADDRESS_TYPES + ("CNAME",):
            errors.append(_error(f"records.{i}.type", item["type"], "invalid_type"))
            continue
        if item["type"] == "CNAME" and item["subdomains"]:
            errors.append(_error(f"records.{i}.subdomains", raw.get("subdomains"), "subdomains_on_cname"))
            continue
        name_error = _name_error(item["name"])
        if not name_error and item["type"] == "CNAME" and item["name"] in forwarded:
            # Its redirect zone would answer every name of the forwarded domain
            name_error = "cname_is_forwarded"
        value_error = _value_error(item["type"], item["value"])
        if name_error:
            errors.append(_error(f"records.{i}.name", raw.get("name"), name_error))
        if value_error:
            errors.append(_error(f"records.{i}.value", raw.get("value"), value_error))
        if not name_error and not value_error:
            valid.append((i, raw, item))

    # A wildcard name owns its apex: every row on it must be part of the wildcard
    wildcard_types = {}
    kept = []
    for i, raw, item in valid:
        name, rtype = item["name"], item["type"]
        error = None
        if item["subdomains"]:
            if name in wildcard_domains or rtype in wildcard_types.get(name, ()):
                error = "duplicate_wildcard"
            elif name in domain_modes:
                error = "wildcard_is_domain"
            elif name in forwarded:
                error = "wildcard_is_forwarded"
            else:
                wildcard_types.setdefault(name, set()).add(rtype)
        if error:
            errors.append(_error(f"records.{i}.name", raw["name"], error))
        else:
            kept.append((i, raw, item))
    valid = kept

    keys = set()
    types_by_name = {}
    cnames = {}
    accepted = []
    for i, raw, item in valid:
        name, rtype = item["name"], item["type"]
        if not item["subdomains"] and (name in wildcard_types or name in wildcard_domains):
            errors.append(_error(f"records.{i}.name", raw["name"], "duplicate_wildcard"))
            continue
        key = (name, rtype, item["value"])
        if key in keys:
            errors.append(_error(f"records.{i}.name", raw["name"], "duplicate_record"))
            continue
        keys.add(key)
        types = types_by_name.setdefault(name, set())
        if types and (rtype == "CNAME" or "CNAME" in types):
            errors.append(_error(f"records.{i}.name", raw["name"], "cname_not_alone"))
            continue
        types.add(rtype)
        accepted.append((i, raw, item))
        if rtype == "CNAME":
            cnames[name] = item["value"]

    addresses = {item["name"] for _, _, item in valid if item["type"] in ADDRESS_TYPES}
    known_domains = [item for item in norm["domains"] if item["name"] in domain_modes]
    accepted_records = [item for _, _, item in accepted]
    redirects = set()
    for i, raw, item in accepted:
        if item["type"] != "CNAME":
            continue
        final, loop = _resolve(cnames, item["name"])
        if loop:
            errors.append(_error(f"records.{i}.value", raw["value"], "cname_loop"))
            continue
        zone = _longest_zone(domain_modes, final)
        # A name under a wildcard answers the wildcard address, the alias is flattened to it
        covered = _wildcard_values(known_domains, accepted_records, forwarded, final)
        if final in addresses or covered:
            continue
        if zone and domain_modes[zone] == "closed":
            errors.append(_error(f"records.{i}.value", raw["value"], "cname_target_unknown"))
        else:
            redirects.add(item["name"])

    # The redirect zone of an alias to an external target answers its CNAME for every name below it
    for i, raw, item in accepted:
        if any(item["name"].endswith("." + alias) for alias in redirects):
            errors.append(_error(f"records.{i}.name", raw["name"], "name_below_cname_alias"))

    return errors + validate_cluster(state)


def _override_address_error(address):
    error = _value_error("A", address)
    if not error:
        ip = ipaddress.IPv4Address(address)
        if ip.is_loopback or ip.is_unspecified:
            error = "loopback_address_refused"
    return error


def validate_cluster(state):
    """Return the field errors of the cluster exclusions and node overrides."""
    errors = []
    for i, raw in enumerate(state.get("cluster_exclusions", [])):
        error = _name_error(normalize_name(raw))
        if error:
            errors.append(_error(f"cluster_exclusions.{i}", raw, error))
    seen = set()
    for i, raw in enumerate(state.get("node_overrides", [])):
        item = _normalize_override(raw)
        if _node_id(raw.get("node_id")) is None:
            errors.append(_error(f"node_overrides.{i}.node_id", raw.get("node_id"), "invalid_node_id"))
        elif item["node_id"] in seen:
            errors.append(_error(f"node_overrides.{i}.node_id", raw.get("node_id"), "duplicate_override"))
        else:
            seen.add(item["node_id"])
        error = _override_address_error(item["address"])
        if error:
            errors.append(_error(f"node_overrides.{i}.address", raw.get("address"), error))
    return errors


def _server_error(server, own):
    address, port = split_server(server)
    try:
        ip = ipaddress.ip_address(address)
    except ValueError:
        return "invalid_server"
    if ip.version == 6:
        return "ipv6_server_refused"
    if ip.is_loopback or ip.is_unspecified:
        return "loopback_server_refused"
    if port is not None and not (re.fullmatch(r"[0-9]+", port) and 1 <= int(port) <= 65535):
        return "invalid_port"
    number = int(port) if port is not None else 53
    if any(str(ip) == own_address and own_port in (None, number) for own_address, own_port in own):
        return "own_address_refused"
    return None


def validate_forwards(forwards, domains, own=(), records=()):
    """Return the NS8 field errors of the forwards list, an empty list when it is valid.
    domains and records are the stored local names. own lists (address, port) pairs that lead
    back to the module, a port None meaning every port."""
    errors = []
    local = {normalize_name(item.get("name", "")) for item in domains}
    aliases = {normalize_name(item.get("name", "")) for item in records if item.get("type") == "CNAME"}
    wildcards = {normalize_name(item.get("name", "")) for item in records
                 if item.get("subdomains") and item.get("type") in ADDRESS_TYPES}
    seen = set()
    for i, raw in enumerate(forwards):
        item = _normalize_forward(raw)
        name = item["domain"]
        error = _name_error(name)
        if not error and name in seen:
            error = "duplicate_forward"
        if not error and name in local:
            error = "forward_is_local_domain"
        if not error and name in aliases:
            error = "forward_is_cname_alias"
        if not error and name in wildcards:
            error = "forward_is_wildcard"
        if error:
            errors.append(_error(f"forwards.{i}.domain", raw.get("domain"), error))
        else:
            seen.add(name)
        if not item["servers"]:
            errors.append(_error(f"forwards.{i}.servers", "", "invalid_server"))
        for server in item["servers"]:
            error = _server_error(server, own)
            if error:
                errors.append(_error(f"forwards.{i}.servers", server, error))
    return errors


def _tls_server_error(server, own):
    address, sep, name = str(server).strip().partition("#")
    try:
        ip = ipaddress.ip_address(address)
    except ValueError:
        return "invalid_server"
    if ip.version == 6:
        return "ipv6_server_refused"
    if ip.is_loopback or ip.is_unspecified:
        return "loopback_server_refused"
    if any(str(ip) == own_address and own_port in (None, TLS_PORT) for own_address, own_port in own):
        return "own_address_refused"
    name = normalize_name(name)
    if not sep or not name:
        return "tls_name_required"
    # All digits is the IP#port of a domain forward, not a TLS name
    if not is_valid_name(name) or name.replace(".", "").isdigit():
        return "invalid_tls_name"
    return None


def validate_tls_servers(servers, enabled, own=()):
    """Return the NS8 field errors of the forward over TLS upstreams, an empty list when they are valid.
    own lists (address, port) pairs that lead back to the module, a port None meaning every port."""
    if not isinstance(servers, list):
        servers = []
    errors = []
    if enabled and not servers:
        errors.append(_error("forward_tls_servers", [], "forward_tls_servers_required"))
    seen = set()
    for i, raw in enumerate(servers):
        error = _tls_server_error(raw, own)
        server = normalize_tls_server(raw)
        if not error and server in seen:
            error = "duplicate_server"
        if error:
            errors.append(_error(f"forward_tls_servers.{i}", raw, error))
        else:
            seen.add(server)
    return errors


def valid_tls_servers(servers):
    """Return (the normalized upstreams without the rows that have an error, the errors).
    For a list that was restored or edited by hand. The own addresses of the node are not checked here."""
    errors = validate_tls_servers(servers, False)
    bad = {e["field"] for e in errors}
    kept = [normalize_tls_server(server) for i, server in enumerate(servers if isinstance(servers, list) else [])
            if f"forward_tls_servers.{i}" not in bad]
    return kept, errors


def forward_tls_lines(servers):
    """Return the lines of the root forward zone that sends every other name to servers over TLS."""
    lines = ["forward-zone:", '    name: "."', "    forward-tls-upstream: yes"]
    for server in servers:
        address, _, name = normalize_tls_server(server).partition("#")
        lines.append(f"    forward-addr: {_safe(address)}@{TLS_PORT}#{_safe(name)}")
    return lines


def drop_invalid(state):
    """Return (normalized state without the rows that have an error, the errors).
    For a dns.json that was restored or edited by hand, which no input schema checked.
    The own addresses of the node are not checked here."""
    errors = validate(state)
    bad = {tuple(e["field"].split(".")[:2]) for e in errors}
    norm = normalize(state)
    domains = [item for i, item in enumerate(norm["domains"]) if ("domains", str(i)) not in bad]
    records = [item for i, item in enumerate(norm["records"]) if ("records", str(i)) not in bad]
    # Checked against the kept rows, so a clash drops the local name and keeps the forward
    forward_errors = validate_forwards(state.get("forwards", []), domains, records=records)
    bad |= {tuple(e["field"].split(".")[:2]) for e in forward_errors}
    exclusions = [name for i, name in enumerate(state.get("cluster_exclusions", []))
                  if ("cluster_exclusions", str(i)) not in bad]
    return {
        "domains": domains,
        "records": records,
        "forwards": [item for i, item in enumerate(norm["forwards"]) if ("forwards", str(i)) not in bad],
        "cluster_exclusions": _normalize_exclusions(exclusions),
        "node_overrides": [item for i, item in enumerate(norm["node_overrides"])
                           if ("node_overrides", str(i)) not in bad],
        "forward_tls_servers": norm["forward_tls_servers"],
        "cluster": norm["cluster"],
        "autofill": norm["autofill"],
    }, errors + forward_errors


# Cluster names. The snapshot of state/cluster-names.json comes from other modules,
# so every value is checked here before it reaches local.conf.

def usable_ipv4(value):
    """Return value as an IPv4 address a client can reach, None otherwise."""
    try:
        ip = ipaddress.IPv4Address(str(value).strip())
    except ValueError:
        return None
    if ip.is_loopback or ip.is_unspecified:
        return None
    return str(ip)


def _cluster_name(value):
    name = normalize_name(value) if isinstance(value, str) else ""
    # A single label like localhost would replace a default zone of Unbound
    if _name_error(name) or is_reverse(name) or "." not in name:
        return None
    return name


def _snapshot_list(state, key):
    items = state["cluster"].get(key)
    return [item for item in items if isinstance(item, dict)] if isinstance(items, list) else []


def cluster_nodes(state):
    """Return the nodes of the snapshot sorted by id. address is the override, else main_ip,
    empty when the node is unknown. known tells if main_ip is usable."""
    state = normalize(state)
    overrides = {item["node_id"]: item["address"] for item in state["node_overrides"]}
    nodes = {}
    for item in _snapshot_list(state, "nodes"):
        node_id = _node_id(item.get("node_id"))
        if node_id is None or node_id in nodes:
            continue
        main_ip = str(item.get("main_ip") or "")
        override = overrides.get(node_id, "")
        nodes[node_id] = {
            "node_id": node_id,
            "name": str(item.get("ui_name") or ""),
            "fqdn": _cluster_name(item.get("fqdn")) or "",
            "main_ip": main_ip,
            "known": usable_ipv4(main_ip) is not None,
            "override": override,
            "address": usable_ipv4(override) or usable_ipv4(main_ip) or "",
        }
    return [nodes[node_id] for node_id in sorted(nodes)]


def automatic_forwards(state, own=()):
    """Return the forwards of the AD realms of the snapshot. overridden is true when a manual
    forward or a local name takes the domain. own_servers lists the servers that lead back to
    this node, see validate_forwards for own."""
    state = normalize(state)
    manual = {item["domain"] for item in state["forwards"]}
    result = {}
    for item in _snapshot_list(state, "realms"):
        domain = _cluster_name(item.get("domain"))
        servers = item.get("servers") if isinstance(item.get("servers"), list) else []
        servers = sorted({usable_ipv4(server) for server in servers} - {None}, key=ipaddress.IPv4Address)
        if domain is None or not servers or domain in result:
            continue
        clash = validate_forwards([{"domain": domain, "servers": servers}], state["domains"], records=state["records"])
        own_servers = [server for server in servers if _server_error(server, own) == "own_address_refused"]
        result[domain] = {"domain": domain, "servers": servers, "own_servers": own_servers,
                          "overridden": domain in manual or bool(clash)}
    return [result[domain] for domain in sorted(result)]


def merge_realms(state, own=()):
    """Return the manual forwards plus the realm forwards that no manual setting overrides.
    A server that leads back to this node is left out, and a realm with no server left is dropped."""
    state = normalize(state)
    realms = []
    for item in automatic_forwards(state, own):
        servers = [server for server in item["servers"] if server not in item["own_servers"]]
        if servers and not item["overridden"]:
            realms.append({"domain": item["domain"], "servers": servers})
    return state["forwards"] + realms


def _external_aliases(state, forwards, targets):
    """Return the CNAME aliases that get a redirect zone, as _cnames compiles them.
    targets maps the cluster names a CNAME can be flattened to, to their addresses."""
    records = state["records"]
    cnames = {item["name"]: item["value"] for item in records if item["type"] == "CNAME"}
    aliases = set()
    for alias in cnames:
        final, _ = _resolve(cnames, alias)
        if any(item["name"] == final and item["type"] in ADDRESS_TYPES for item in records):
            continue
        if final in targets:
            continue
        if _wildcard_values(state["domains"], records, [item["domain"] for item in forwards], final):
            continue
        aliases.add(alias)
    return aliases


def _cluster_candidates(state):
    """Return the cluster rows, overridden only by a manual row or a wildcard name."""
    nodes = {node["node_id"]: node for node in cluster_nodes(state)}
    candidates = [(node["fqdn"], node["node_id"], "node") for node in nodes.values() if node["fqdn"]]
    for item in _snapshot_list(state, "hosts"):
        name = _cluster_name(item.get("name"))
        node_ids = item.get("node_ids") if isinstance(item.get("node_ids"), list) else []
        if name is None:
            continue
        for node_id in sorted({_node_id(value) for value in node_ids} - {None}):
            candidates.append((name, node_id, "traefik"))

    # A manual row on the name, or a wildcard name, wins
    manual = {item["name"] for item in state["records"]}
    manual |= {item["name"] for item in state["domains"] if item["mode"] == "wildcard"}
    exclusions = set(state["cluster_exclusions"])
    rows = {}
    for name, node_id, source in candidates:
        node = nodes.get(node_id)
        if node is None or not node["address"] or (name, node["address"]) in rows:
            continue
        rows[(name, node["address"])] = {
            "name": name,
            "address": node["address"],
            "node_id": node_id,
            "source": source,
            "excluded": name in exclusions,
            "overridden": name in manual,
        }
    return [rows[key] for key in sorted(rows)]


def cluster_targets(state):
    """Return {cluster name: [addresses]} of the names a manual CNAME is flattened to, empty
    with auto-fill off. The rule of the names below an external alias is left out: it depends on
    this map."""
    state = normalize(state)
    targets = {}
    if not state["autofill"]:
        return targets
    for row in _cluster_candidates(state):
        if not row["excluded"] and not row["overridden"]:
            targets.setdefault(row["name"], []).append(row["address"])
    return targets


def cluster_rows(state, own=()):
    """Return every cluster name with a known address, one row per name and address.
    excluded and overridden tell why compile leaves a row out."""
    state = normalize(state)
    aliases = _external_aliases(state, merge_realms(state, own), cluster_targets(state))
    rows = _cluster_candidates(state)
    for row in rows:
        # The redirect zone of an external alias answers its CNAME for every name below it
        if any(_in_zone(row["name"], alias) for alias in aliases):
            row["overridden"] = True
    return rows


def _longest_zone(zones, name):
    best = None
    for zone in zones:
        if _in_zone(name, zone) and (best is None or len(zone) > len(best)):
            best = zone
    return best


def enclosing_zone(model, name):
    """Return the declared domain that holds name, the longest one, or None."""
    return _longest_zone(model["domains"], name)


def _add_zone(model, name, ztype):
    # A declared domain keeps its own type
    model["zones"].setdefault(name, ztype)


def _add_data(model, owner, rtype, value):
    model["data"].add((owner, rtype, value))


def _below_wildcard(model, name):
    """Tell if name is strictly below a wildcard name."""
    return any(name.endswith("." + wildcard) for wildcard in model["wildcards"])


def _add_address(model, name, rtype, value):
    _add_data(model, name, rtype, value)
    if enclosing_zone(model, name) is None and not _below_wildcard(model, name):
        # A name outside every domain answers alone, other names go to the Internet
        _add_zone(model, name, "transparent")


def _domains(model):
    for item in model["state"]["domains"]:
        model["domains"][item["name"]] = item["mode"]
        _add_zone(model, item["name"], ZONE_TYPES[item["mode"]])


def _wildcards(model):
    for item in model["state"]["domains"]:
        if item["mode"] == "wildcard":
            model["wildcards"].add(item["name"])
            _add_data(model, item["name"], "A", item["address"])
            if item["address6"]:
                _add_data(model, item["name"], "AAAA", item["address6"])
    for item in model["state"]["records"]:
        if item["subdomains"] and item["type"] in ADDRESS_TYPES:
            # No PTR: one address can serve many names
            model["wildcards"].add(item["name"])
            _add_zone(model, item["name"], "redirect")
            _add_data(model, item["name"], item["type"], item["value"])


def _records(model):
    for item in model["state"]["records"]:
        if item["type"] in ADDRESS_TYPES and not item["subdomains"]:
            _add_address(model, item["name"], item["type"], item["value"])


def _cnames(model):
    records = model["state"]["records"]
    cnames = {item["name"]: item["value"] for item in records if item["type"] == "CNAME"}
    for alias in cnames:
        final, _ = _resolve(cnames, alias)
        values = [(item["type"], item["value"]) for item in records
                  if item["name"] == final and item["type"] in ADDRESS_TYPES]
        if not values:
            values = [("A", address) for address in model["cluster_targets"].get(final, [])]
        if not values:
            state = model["state"]
            values = _wildcard_values(state["domains"], records, [f["domain"] for f in state["forwards"]], final)
        if values:
            # Unbound does not chase a local target, so glibc clients would get no address
            for rtype, value in values:
                _add_address(model, alias, rtype, value)
        else:
            # Unbound chases an external target only in a redirect zone
            _add_zone(model, alias, "redirect")
            _add_data(model, alias, "CNAME", f"{final}.")


def _cluster(model):
    if not model["state"]["autofill"]:
        return
    for row in model["cluster_rows"]:
        # No PTR: one node address serves many names
        if not row["excluded"] and not row["overridden"]:
            _add_address(model, row["name"], "A", row["address"])
            model["cluster_owners"].add(row["name"])
            model["cluster_data"].add((row["name"], "A", row["address"]))


def _ptrs(model):
    for item in model["state"]["records"]:
        if item["type"] not in ADDRESS_TYPES or not item["ptr"] or item["subdomains"]:
            continue
        reverse = ipaddress.ip_address(item["value"]).reverse_pointer
        # The most specific zone wins over the default empty RFC 1918 zones
        _add_zone(model, reverse, "transparent")
        _add_data(model, reverse, "PTR", f"{item['name']}.")


def _forwards(model):
    for item in sorted(model["state"]["forwards"], key=lambda item: item["domain"]):
        name = _safe(item["domain"])
        # The forwarded zone may answer private addresses, and it is often not signed
        model["server_lines"].append(f'    domain-insecure: "{name}."')
        model["server_lines"].append(f'    private-domain: "{name}."')
        # The most specific zone wins over a default empty zone and over a declared parent domain
        _add_zone(model, item["domain"], "transparent")
        model["forwards"].append(item)


def _exceptions(model):
    # Runs last. A name below a wildcard with no zone of its own would answer the wildcard address
    for owner in sorted({owner for owner, rtype, _ in model["data"] if rtype != "PTR"}):
        if owner not in model["zones"] and _below_wildcard(model, owner):
            _add_zone(model, owner, "static")


CONTRIBUTORS = [_domains, _wildcards, _records, _cnames, _cluster, _ptrs, _forwards, _exceptions]


def _forward_addr(server):
    address, port = split_server(server)
    # Unbound reads # as a TLS name: the port goes after @
    return _safe(address) if port is None else f"{_safe(address)}@{int(port)}"


def _emit(model):
    lines = ["server:"]
    lines += model["server_lines"]
    for name in sorted(model["zones"]):
        lines.append(f'    local-zone: "{_safe(name)}." {model["zones"][name]}')
    for owner, rtype, value in sorted(model["data"]):
        lines.append(f'    local-data: "{_safe(owner)}. {TTL} IN {rtype} {_safe(value)}"')
    for item in model["forwards"]:
        lines.append("forward-zone:")
        lines.append(f'    name: "{_safe(item["domain"])}."')
        lines += [f"    forward-addr: {_forward_addr(server)}" for server in item["servers"]]
    return "\n".join(lines) + "\n"


def _safe(text):
    # Last guard, also on the configure-module path: anything else could break or inject a config line
    if not _SAFE.fullmatch(text):
        raise ValueError(f"unsafe local.conf value: {text!r}")
    return text


def _build_model(state, own=()):
    norm = normalize(state)
    model = {
        # The AD realms compile like manual forwards
        "state": dict(norm, forwards=merge_realms(norm, own)),
        "cluster_rows": cluster_rows(norm, own),
        "cluster_targets": cluster_targets(norm),
        "domains": {},
        "wildcards": set(),
        "zones": {},
        "data": set(),
        "server_lines": [],
        "forwards": [],
        "cluster_owners": set(),
        "cluster_data": set(),
    }
    for contributor in CONTRIBUTORS:
        contributor(model)
    return model


def compile(state, own=()):
    """Return the text of unbound.d/local.conf for a valid state.
    own lists the (address, port) pairs that lead back to this node, the AD realm forwards skip them."""
    return _emit(_build_model(state, own))


def answer_source(state, name, own=()):
    """Tell where Unbound takes the answer for name: local, cluster, forward or recursion.
    This is an estimate from the compiled state, recursion is the fallback."""
    name = normalize_name(name)
    model = _build_model(state, own)
    rows = {row for row in model["data"] if row[0] == name}
    if rows:
        if name in model["cluster_owners"] and rows <= model["cluster_data"]:
            return "cluster"
        return "local"
    zone = _longest_zone(model["zones"], name)
    forward = _longest_zone([item["domain"] for item in model["forwards"]], name)
    local = zone is not None and model["zones"][zone] in ("static", "redirect")
    # A forward wins over a longer zone that only makes the name transparent
    if forward is not None and (zone is None or not local or len(forward) >= len(zone)):
        return "forward"
    if local:
        return "local"
    return "recursion"
