#
# Copyright (C) 2026 Nethesis S.r.l.
# SPDX-License-Identifier: GPL-3.0-or-later
#

# Local names: validation and compilation of state/dns.json into the text of
# unbound.d/local.conf. Pure functions, no I/O, so they run in the unit tests.
#
# compile() builds a model, then emits it once. Each feature is one
# contributor that adds zones and data to the model, run in order.

import ipaddress
import re

TTL = 300
VERSION = 1

ZONE_TYPES = {"closed": "static", "open": "transparent"}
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


def normalize(state):
    """Return a copy of state with lowercase names without the trailing dot,
    compressed IPv6 and ptr turned off on CNAME rows."""
    domains = [{"name": normalize_name(item.get("name", "")), "mode": item.get("mode")}
               for item in state.get("domains", [])]
    records = []
    for item in state.get("records", []):
        rtype = item.get("type")
        records.append({
            "name": normalize_name(item.get("name", "")),
            "type": rtype,
            "value": _normalize_value(rtype, item.get("value", "")),
            "ptr": bool(item.get("ptr")) and rtype in ADDRESS_TYPES,
        })
    return {"domains": domains, "records": records}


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


def validate(state):
    """Return the NS8 field errors of state, an empty list when it is valid.
    The field holds the index of the row in the sent list."""
    errors = []
    norm = normalize(state)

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
        if error:
            errors.append(_error(field, raw.get("name"), error))
            continue
        if item["mode"] not in ZONE_TYPES:
            # Only a hand-edited dns.json gets here, the input schema has an enum
            errors.append(_error(f"domains.{i}.mode", item["mode"], "invalid_mode"))
            continue
        seen_domains.add(name)
        domain_modes[name] = item["mode"]

    # Rows without a row error, for the checks across rows
    valid = []
    for i, (raw, item) in enumerate(zip(state.get("records", []), norm["records"])):
        if item["type"] not in ADDRESS_TYPES + ("CNAME",):
            errors.append(_error(f"records.{i}.type", item["type"], "invalid_type"))
            continue
        name_error = _name_error(item["name"])
        value_error = _value_error(item["type"], item["value"])
        if name_error:
            errors.append(_error(f"records.{i}.name", raw.get("name"), name_error))
        if value_error:
            errors.append(_error(f"records.{i}.value", raw.get("value"), value_error))
        if not name_error and not value_error:
            valid.append((i, raw, item))

    keys = set()
    types_by_name = {}
    cnames = {}
    accepted = []
    for i, raw, item in valid:
        name, rtype = item["name"], item["type"]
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
    redirects = set()
    for i, raw, item in accepted:
        if item["type"] != "CNAME":
            continue
        final, loop = _resolve(cnames, item["name"])
        if loop:
            errors.append(_error(f"records.{i}.value", raw["value"], "cname_loop"))
            continue
        zone = _longest_zone(domain_modes, final)
        if final not in addresses and zone and domain_modes[zone] == "closed":
            errors.append(_error(f"records.{i}.value", raw["value"], "cname_target_unknown"))
        elif final not in addresses:
            redirects.add(item["name"])

    # The redirect zone of an alias to an external target answers its CNAME for every name below it
    for i, raw, item in accepted:
        if any(item["name"].endswith("." + alias) for alias in redirects):
            errors.append(_error(f"records.{i}.name", raw["name"], "name_below_cname_alias"))

    return errors


def drop_invalid(state):
    """Return (normalized state without the rows that have an error, the errors).
    For a dns.json that was restored or edited by hand, which no input schema checked."""
    errors = validate(state)
    bad = {tuple(e["field"].split(".")[:2]) for e in errors}
    norm = normalize(state)
    return {
        "domains": [item for i, item in enumerate(norm["domains"]) if ("domains", str(i)) not in bad],
        "records": [item for i, item in enumerate(norm["records"]) if ("records", str(i)) not in bad],
    }, errors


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


def _add_address(model, name, rtype, value):
    _add_data(model, name, rtype, value)
    if enclosing_zone(model, name) is None:
        # A name outside every domain answers alone, other names go to the Internet
        _add_zone(model, name, "transparent")


def _domains(model):
    for item in model["state"]["domains"]:
        model["domains"][item["name"]] = item["mode"]
        _add_zone(model, item["name"], ZONE_TYPES[item["mode"]])


def _records(model):
    for item in model["state"]["records"]:
        if item["type"] in ADDRESS_TYPES:
            _add_address(model, item["name"], item["type"], item["value"])


def _cnames(model):
    records = model["state"]["records"]
    cnames = {item["name"]: item["value"] for item in records if item["type"] == "CNAME"}
    for alias in cnames:
        final, _ = _resolve(cnames, alias)
        targets = [item for item in records if item["name"] == final and item["type"] in ADDRESS_TYPES]
        if targets:
            # Unbound does not chase a local target, so glibc clients would get no address
            for item in targets:
                _add_address(model, alias, item["type"], item["value"])
        else:
            # Unbound chases an external target only in a redirect zone
            _add_zone(model, alias, "redirect")
            _add_data(model, alias, "CNAME", f"{final}.")


def _ptrs(model):
    for item in model["state"]["records"]:
        if item["type"] not in ADDRESS_TYPES or not item["ptr"]:
            continue
        reverse = ipaddress.ip_address(item["value"]).reverse_pointer
        # The most specific zone wins over the default empty RFC 1918 zones
        _add_zone(model, reverse, "transparent")
        _add_data(model, reverse, "PTR", f"{item['name']}.")


CONTRIBUTORS = [_domains, _records, _cnames, _ptrs]


def _emit(model):
    lines = ["server:"]
    lines += model["server_lines"]
    for name in sorted(model["zones"]):
        lines.append(f'    local-zone: "{_safe(name)}." {model["zones"][name]}')
    for owner, rtype, value in sorted(model["data"]):
        lines.append(f'    local-data: "{_safe(owner)}. {TTL} IN {rtype} {_safe(value)}"')
    return "\n".join(lines) + "\n"


def _safe(text):
    # Last guard, also on the configure-module path: anything else could break or inject a config line
    if not _SAFE.fullmatch(text):
        raise ValueError(f"unsafe local.conf value: {text!r}")
    return text


def compile(state):
    """Return the text of unbound.d/local.conf for a valid state."""
    model = {
        "state": normalize(state),
        "domains": {},
        "zones": {},
        "data": set(),
        "server_lines": [],
    }
    for contributor in CONTRIBUTORS:
        contributor(model)
    return _emit(model)
