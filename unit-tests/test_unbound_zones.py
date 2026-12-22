#
# Copyright (C) 2026 Nethesis S.r.l.
# SPDX-License-Identifier: GPL-3.0-or-later
#

import os
import shutil
import socket
import subprocess
import time

import pytest

import unbound_zones


def domain(name, mode="closed"):
    return {"name": name, "mode": mode}


def record(name, rtype, value, ptr=True):
    return {"name": name, "type": rtype, "value": value, "ptr": ptr}


def wdomain(name, address, address6=""):
    return {"name": name, "mode": "wildcard", "address": address, "address6": address6}


def wrecord(name, rtype, value):
    return {"name": name, "type": rtype, "value": value, "ptr": True, "subdomains": True}


def state(domains=(), records=(), forwards=(), exclusions=(), overrides=(), cluster=None, autofill=True,
          tls_servers=()):
    return {"domains": list(domains), "records": list(records), "forwards": list(forwards),
            "cluster_exclusions": list(exclusions), "node_overrides": list(overrides),
            "forward_tls_servers": list(tls_servers), "cluster": cluster or {}, "autofill": autofill}


def forward(name, *servers):
    return {"domain": name, "servers": list(servers)}


def lines(text):
    return text.splitlines()


def errors_of(st):
    return [(e["field"], e["error"]) for e in unbound_zones.validate(st)]


HOME = state(
    [domain("home.arpa"), domain("iana.org", "open")],
    [
        record("nas.home.arpa", "A", "192.168.1.10"),
        record("nas.home.arpa", "AAAA", "fd00::10"),
        record("box.home.arpa", "A", "10.0.0.5"),
        record("nop.home.arpa", "A", "192.168.1.20", ptr=False),
        record("files.home.arpa", "CNAME", "nas.home.arpa"),
        record("www.home.arpa", "CNAME", "www.iana.org"),
        record("test.iana.org", "A", "192.0.2.1"),
    ],
)

WILD = state([wdomain("home.arpa", "192.168.1.20")], [record("nas.home.arpa", "A", "192.168.1.30", ptr=False)])

WILD_ALL = state(
    [wdomain("home.arpa", "192.168.1.20", "fd00::20"), domain("lan.example")],
    [
        record("nas.home.arpa", "A", "192.168.1.30", ptr=False),
        wrecord("apps.home.arpa", "A", "192.168.1.40"),
        wrecord("apps.home.arpa", "AAAA", "fd00::40"),
        wrecord("git.apps.home.arpa", "A", "192.168.1.41"),
        record("www.home.arpa", "CNAME", "nas.home.arpa"),
        record("ext.home.arpa", "CNAME", "www.iana.org"),
        wrecord("tools.lan.example", "A", "192.168.1.50"),
        wrecord("other.example", "A", "192.0.2.40"),
        record("x.other.example", "A", "192.0.2.41", ptr=False),
    ],
    [forward("ad.home.arpa", "192.168.1.10#5300")],
)

def node(node_id, fqdn="", main_ip="192.0.2.10", ui_name=""):
    return {"node_id": node_id, "ui_name": ui_name, "fqdn": fqdn, "main_ip": main_ip}


def host(name, *node_ids):
    return {"name": name, "node_ids": list(node_ids)}


def realm(name, *servers):
    return {"domain": name, "servers": list(servers)}


def snap(nodes=(), hosts=(), realms=()):
    return {"nodes": list(nodes), "hosts": list(hosts), "realms": list(realms)}


CLUSTER = state(
    [domain("lan.example"), wdomain("wild.example", "192.0.2.99")],
    [record("manual.example.org", "A", "192.0.2.50", ptr=False)],
    cluster=snap([node(1, "node1.example.org", "192.0.2.10"), node(2, "node2.example.org", "192.0.2.20")],
                 [host("app.example.org", 1, 2), host("nas.lan.example", 1), host("x.wild.example", 2)],
                 [realm("ad.example.com", "192.0.2.31", "192.0.2.30")]),
)

FIXTURES = [
    state(),
    HOME,
    state([domain("lan.example", "open")], [record("pc.other.example", "AAAA", "2001:db8::1")]),
    state([], [record("alias.example", "CNAME", "a.example"), record("a.example", "A", "192.0.2.7")]),
    state([domain("home.arpa")], forwards=[forward("ad.home.arpa", "192.168.1.10#5300"),
                                           forward("1.168.192.in-addr.arpa", "192.168.1.10", "192.168.1.11")]),
    WILD,
    WILD_ALL,
    CLUSTER,
]


# Pure tests

def test_empty_state():
    assert unbound_zones.compile(state()) == "server:\n"


def test_closed_domain_is_static():
    assert '    local-zone: "home.arpa." static' in lines(unbound_zones.compile(state([domain("home.arpa")])))


def test_open_domain_is_transparent():
    out = unbound_zones.compile(state([domain("Example.ORG.", "open")]))
    assert '    local-zone: "example.org." transparent' in lines(out)


def test_record_outside_domains_gets_transparent_zone():
    out = lines(unbound_zones.compile(state([], [record("pc.lan.example", "A", "192.0.2.9", ptr=False)])))
    assert '    local-zone: "pc.lan.example." transparent' in out
    assert '    local-data: "pc.lan.example. 300 IN A 192.0.2.9"' in out


def test_record_inside_domain_gets_no_zone():
    out = unbound_zones.compile(state([domain("home.arpa")], [record("nas.home.arpa", "A", "192.168.1.10", ptr=False)]))
    assert 'local-zone: "nas.home.arpa."' not in out
    assert '    local-data: "nas.home.arpa. 300 IN A 192.168.1.10"' in lines(out)


def test_ptr_for_a():
    out = lines(unbound_zones.compile(state([domain("home.arpa")], [record("nas.home.arpa", "A", "192.168.1.10")])))
    assert '    local-zone: "10.1.168.192.in-addr.arpa." transparent' in out
    assert '    local-data: "10.1.168.192.in-addr.arpa. 300 IN PTR nas.home.arpa."' in out


def test_ptr_for_aaaa():
    out = lines(unbound_zones.compile(state([domain("home.arpa")], [record("nas.home.arpa", "AAAA", "FD00:0:0::10")])))
    reverse = "0.1.0.0." + "0." * 26 + "d.f.ip6.arpa."
    assert f'    local-zone: "{reverse}" transparent' in out
    assert f'    local-data: "{reverse} 300 IN PTR nas.home.arpa."' in out
    assert '    local-data: "nas.home.arpa. 300 IN AAAA fd00::10"' in out


def test_ptr_off():
    out = unbound_zones.compile(state([domain("home.arpa")], [record("nas.home.arpa", "A", "192.168.1.10", ptr=False)]))
    assert "in-addr.arpa" not in out


def test_no_ptr_for_cname():
    out = unbound_zones.compile(state([], [record("www.example.org", "CNAME", "example.net", ptr=True)]))
    assert "PTR" not in out
    assert unbound_zones.normalize(state([], [record("a.example", "CNAME", "b.example", ptr=True)]))["records"][0]["ptr"] is False


def test_cname_local_target_is_flattened():
    out = lines(unbound_zones.compile(HOME))
    assert '    local-data: "files.home.arpa. 300 IN A 192.168.1.10"' in out
    assert '    local-data: "files.home.arpa. 300 IN AAAA fd00::10"' in out
    assert not [line for line in out if "files.home.arpa. 300 IN CNAME" in line]
    # The address keeps one PTR, the one of the real record
    assert [line for line in out if "IN PTR" in line and "10.1.168.192" in line] == [
        '    local-data: "10.1.168.192.in-addr.arpa. 300 IN PTR nas.home.arpa."']


def test_cname_chain_is_flattened():
    st = state([], [record("a.example", "CNAME", "b.example"), record("b.example", "CNAME", "c.example"),
                    record("c.example", "A", "192.0.2.3", ptr=False)])
    out = lines(unbound_zones.compile(st))
    assert '    local-data: "a.example. 300 IN A 192.0.2.3"' in out
    assert '    local-zone: "a.example." transparent' in out


def test_cname_external_target_gets_redirect_zone():
    out = lines(unbound_zones.compile(HOME))
    assert '    local-zone: "www.home.arpa." redirect' in out
    assert '    local-data: "www.home.arpa. 300 IN CNAME www.iana.org."' in out


def test_output_ignores_input_order():
    shuffled = state(reversed(HOME["domains"]), reversed(HOME["records"]))
    assert unbound_zones.compile(shuffled) == unbound_zones.compile(HOME)


def test_output_starts_with_server():
    assert unbound_zones.compile(HOME).startswith("server:\n")


def test_enclosing_zone_longest_suffix():
    model = {"domains": {"arpa": "open", "home.arpa": "closed"}}
    assert unbound_zones.enclosing_zone(model, "nas.home.arpa") == "home.arpa"
    assert unbound_zones.enclosing_zone(model, "home.arpa") == "home.arpa"
    assert unbound_zones.enclosing_zone(model, "x.arpa") == "arpa"
    assert unbound_zones.enclosing_zone(model, "myhome.arpa") == "arpa"
    assert unbound_zones.enclosing_zone(model, "example.org") is None


# Validation

def test_valid_state_has_no_errors():
    assert unbound_zones.validate(HOME) == []


def test_local_refused():
    st = state([domain("lan.local")], [record("nas.lan.local", "A", "192.168.1.10"),
                                       record("x.home.arpa", "CNAME", "printer.local"),
                                       record("local", "A", "192.168.1.11")])
    assert errors_of(st) == [
        ("domains.0.name", "local_domain_refused"),
        ("records.0.name", "local_domain_refused"),
        ("records.1.value", "local_domain_refused"),
        ("records.2.name", "local_domain_refused"),
    ]


def test_invalid_name_names_the_row():
    st = state([domain("bad_name.example"), domain("")],
               [record("ok.example", "A", "192.0.2.1"), record("-bad.example", "A", "192.0.2.2"),
                record("a" * 64 + ".example", "A", "192.0.2.3"), record(".", "A", "192.0.2.4")])
    assert errors_of(st) == [
        ("domains.0.name", "invalid_name"),
        ("domains.1.name", "invalid_name"),
        ("records.1.name", "invalid_name"),
        ("records.2.name", "invalid_name"),
        ("records.3.name", "invalid_name"),
    ]
    error = unbound_zones.validate(st)[2]
    assert error == {"field": "records.1.name", "parameter": "name", "value": "-bad.example", "error": "invalid_name"}


def test_invalid_ipv4_and_ipv6_values():
    st = state([], [record("a.example", "A", "192.0.2.1"), record("b.example", "A", "192.168.1.300"),
                    record("c.example", "A", "fd00::1"), record("d.example", "AAAA", "192.0.2.1"),
                    record("e.example", "AAAA", "fd00::zz"), record("f.example", "CNAME", "bad..name")])
    assert errors_of(st) == [
        ("records.1.value", "invalid_ipv4"),
        ("records.2.value", "invalid_ipv4"),
        ("records.3.value", "invalid_ipv6"),
        ("records.4.value", "invalid_ipv6"),
        ("records.5.value", "invalid_cname_target"),
    ]


def test_cname_next_to_other_type_refused():
    st = state([], [record("a.example", "A", "192.0.2.1"), record("a.example", "CNAME", "b.example"),
                    record("c.example", "CNAME", "b.example"), record("c.example", "AAAA", "2001:db8::1"),
                    record("d.example", "CNAME", "x.example"), record("d.example", "CNAME", "y.example")])
    assert errors_of(st) == [
        ("records.1.name", "cname_not_alone"),
        ("records.3.name", "cname_not_alone"),
        ("records.5.name", "cname_not_alone"),
    ]


def test_cname_loop():
    st = state([], [record("a.example", "CNAME", "b.example"), record("b.example", "CNAME", "a.example"),
                    record("c.example", "CNAME", "c.example")])
    assert errors_of(st) == [
        ("records.0.value", "cname_loop"),
        ("records.1.value", "cname_loop"),
        ("records.2.value", "cname_loop"),
    ]


def test_cname_target_unknown():
    st = state([domain("home.arpa"), domain("iana.org", "open")],
               [record("a.home.arpa", "CNAME", "missing.home.arpa"),
                record("b.home.arpa", "CNAME", "www.iana.org"),
                record("c.home.arpa", "CNAME", "example.net")])
    assert errors_of(st) == [("records.0.value", "cname_target_unknown")]


def test_reverse_domain_refused():
    st = state([domain("168.192.in-addr.arpa"), domain("d.f.ip6.arpa", "open"), domain("home.arpa")])
    assert errors_of(st) == [
        ("domains.0.name", "reverse_domain_refused"),
        ("domains.1.name", "reverse_domain_refused"),
    ]


def test_duplicates():
    st = state([domain("home.arpa"), domain("HOME.arpa.", "open")],
               [record("nas.home.arpa", "AAAA", "fd00::10"), record("NAS.home.arpa", "AAAA", "fd00:0::10"),
                record("nas.home.arpa", "AAAA", "fd00::11")])
    assert errors_of(st) == [
        ("domains.1.name", "duplicate_domain"),
        ("records.1.name", "duplicate_record"),
    ]


INJECTIONS = [
    'fe80::1%a"\n    local-zone: "evil." static\n#',
    "fe80::1%eth0",
]


def test_ipv6_scope_id_refused():
    st = state([], [record(f"n{i}.example", "AAAA", value) for i, value in enumerate(INJECTIONS)])
    assert errors_of(st) == [(f"records.{i}.value", "invalid_ipv6") for i in range(len(INJECTIONS))]


def test_newline_in_names_refused():
    # A trailing newline is stripped by normalize, one inside the name must be refused
    bad = ["x\n.home.arpa", "a.x\n.home.arpa", 'x".home.arpa', "x\r.home.arpa", "x\t.home.arpa"]
    for name in bad:
        assert errors_of(state([domain(name)])) == [("domains.0.name", "invalid_name")], repr(name)
        assert errors_of(state([], [record(name, "A", "192.0.2.1")])) == [("records.0.name", "invalid_name")], repr(name)
        assert errors_of(state([], [record("a.example", "CNAME", name)])) == [
            ("records.0.value", "invalid_cname_target")], repr(name)


def test_compile_never_breaks_a_quoted_value():
    for st in FIXTURES:
        for line in unbound_zones.compile(st).splitlines()[1:]:
            if line == "forward-zone:":
                continue
            if line.startswith("    forward-addr: "):
                assert '"' not in line and len(line.split()) == 2, line
                continue
            assert line.startswith(("    local-", "    domain-insecure: ", "    private-domain: ", "    name: "))
            assert line.count('"') == 2, line
    # Compile refuses an unvalidated state rather than emit an injected line
    with pytest.raises(ValueError):
        unbound_zones.compile(state([], [record("n.example", "AAAA", INJECTIONS[0])]))
    with pytest.raises(ValueError):
        unbound_zones.compile(state([domain("x\n.home.arpa")]))


def test_name_below_external_cname_alias_refused():
    st = state([domain("home.arpa")], [
        record("files.home.arpa", "CNAME", "ext.example.org"),
        record("x.files.home.arpa", "A", "192.168.1.30"),
        record("y.files.home.arpa", "CNAME", "files.home.arpa"),
        record("nas.home.arpa", "A", "192.168.1.10"),
        record("box.home.arpa", "CNAME", "nas.home.arpa"),
        # Below an alias to a local target, Unbound answers the record itself
        record("z.box.home.arpa", "A", "192.168.1.31"),
    ])
    assert errors_of(st) == [
        ("records.1.name", "name_below_cname_alias"),
        ("records.2.name", "name_below_cname_alias"),
    ]

def test_compile_refuses_unsafe_characters():
    # A trailing backslash escapes the closing quote and Unbound refuses the whole file
    for st in [state([], [record("a.example", "A", "1.2.3.4 \\")]),
               state([], [record("a b.example", "A", "192.0.2.1")]),
               state([], [record("a.example", "AAAA", "fe80::1%x y")]),
               state([], [record("a.example", "CNAME", "b.example\\")]),
               state([domain("home\\.arpa")])]:
        assert unbound_zones.validate(st), st
        with pytest.raises(ValueError):
            unbound_zones.compile(st)


def test_drop_invalid_keeps_the_good_rows():
    raw = {
        "domains": [domain("home.arpa"), {"name": "x.example", "mode": "wild"}, {"mode": "open"}],
        "records": [
            record("nas.home.arpa", "A", "192.168.1.10"),
            record("bad.home.arpa", "A", "1.2.3.4 \\"),
            {"name": "t.home.arpa", "type": "TXT", "value": "hi", "ptr": False},
            record("a b.home.arpa", "A", "192.0.2.1"),
            {"name": "c.home.arpa", "type": "A"},
        ],
    }
    clean, errors = unbound_zones.drop_invalid(raw)
    assert [(e["field"], e["error"]) for e in errors] == [
        ("domains.1.mode", "invalid_mode"),
        ("domains.2.name", "invalid_name"),
        ("records.1.value", "invalid_ipv4"),
        ("records.2.type", "invalid_type"),
        ("records.3.name", "invalid_name"),
        ("records.4.value", "invalid_ipv4"),
    ]
    assert clean == state([domain("home.arpa")], [dict(record("nas.home.arpa", "A", "192.168.1.10"), subdomains=False)])
    assert "nas.home.arpa" in unbound_zones.compile(clean)


# Forwards

MAIN = "192.0.2.5"
LISTEN = "192.0.2.6"
OWN = [(MAIN, None), (LISTEN, 53)]


def forward_errors(forwards, domains=(), own=OWN):
    return [(e["field"], e["value"], e["error"])
            for e in unbound_zones.validate_forwards(forwards, list(domains), own)]


def test_forward_compiles_zone_and_exceptions():
    text = unbound_zones.compile(state(forwards=[forward("corp.example", "192.168.1.10", "192.168.1.11#5300")]))
    out = lines(text)
    for line in ['    domain-insecure: "corp.example."',
                 '    private-domain: "corp.example."',
                 '    local-zone: "corp.example." transparent',
                 'forward-zone:',
                 '    name: "corp.example."',
                 '    forward-addr: 192.168.1.10',
                 '    forward-addr: 192.168.1.11@5300']:
        assert line in out, line
    assert "#" not in text


def test_forward_of_reverse_zone_gets_its_own_exception():
    out = lines(unbound_zones.compile(state(forwards=[forward("1.168.192.in-addr.arpa", "192.168.1.10")])))
    assert '    local-zone: "1.168.192.in-addr.arpa." transparent' in out
    assert not any('"168.192.in-addr.arpa."' in line for line in out)


def test_forward_under_closed_and_open_domains():
    for mode, ztype in unbound_zones.ZONE_TYPES.items():
        out = lines(unbound_zones.compile(state([wdomain("home.arpa", "192.168.1.20") if mode == "wildcard" else domain("home.arpa", mode)],
                                                forwards=[forward("ad.home.arpa", "192.168.1.10")])))
        assert f'    local-zone: "home.arpa." {ztype}' in out
        assert '    local-zone: "ad.home.arpa." transparent' in out


def test_forward_zones_come_last_in_any_input_order():
    forwards = [forward("b.example", "192.0.2.1"), forward("a.example", "192.0.2.2")]
    text = unbound_zones.compile(state([domain("home.arpa")], [record("nas.home.arpa", "A", "192.168.1.10")],
                                       forwards))
    assert text == unbound_zones.compile(state([domain("home.arpa")], [record("nas.home.arpa", "A", "192.168.1.10")],
                                               list(reversed(forwards))))
    out = lines(text)
    first = out.index("forward-zone:")
    assert all(line == "forward-zone:" or line.startswith("    name:") or line.startswith("    forward-addr:")
               for line in out[first:])
    assert out[first + 1] == '    name: "a.example."'


def test_valid_forwards_have_no_errors():
    assert forward_errors([forward("corp.example", "192.168.1.10", "192.168.1.11#5300"),
                           forward("1.168.192.in-addr.arpa", "192.168.1.10#53")]) == []


def test_forward_refusals():
    cases = [
        (forward("bad_name.example", "192.0.2.1"), ("forwards.0.domain", "bad_name.example", "invalid_name")),
        (forward("lan.local", "192.0.2.1"), ("forwards.0.domain", "lan.local", "local_domain_refused")),
        (forward("a.example", "dns.example"), ("forwards.0.servers", "dns.example", "invalid_server")),
        (forward("a.example", "fd00::1"), ("forwards.0.servers", "fd00::1", "ipv6_server_refused")),
        (forward("a.example", "127.0.0.1"), ("forwards.0.servers", "127.0.0.1", "loopback_server_refused")),
        (forward("a.example", "127.1.2.3"), ("forwards.0.servers", "127.1.2.3", "loopback_server_refused")),
        (forward("a.example", "0.0.0.0"), ("forwards.0.servers", "0.0.0.0", "loopback_server_refused")),
        (forward("a.example", "192.0.2.1#0"), ("forwards.0.servers", "192.0.2.1#0", "invalid_port")),
        (forward("a.example", "192.0.2.1#65536"), ("forwards.0.servers", "192.0.2.1#65536", "invalid_port")),
        (forward("a.example", "192.0.2.1#ab"), ("forwards.0.servers", "192.0.2.1#ab", "invalid_port")),
    ]
    for item, expected in cases:
        assert forward_errors([item]) == [expected], item


def test_forward_refusal_names_the_row():
    errors = forward_errors([forward("ok.example", "192.0.2.1"), forward("a.example", "192.0.2.1", "fd00::1")])
    assert errors == [("forwards.1.servers", "fd00::1", "ipv6_server_refused")]


def test_duplicate_forward_after_normalization():
    errors = forward_errors([forward("corp.example", "192.0.2.1"), forward("Corp.Example.", "192.0.2.2")])
    assert errors == [("forwards.1.domain", "Corp.Example.", "duplicate_forward")]


def test_forward_equal_to_local_domain():
    errors = forward_errors([forward("Home.Arpa.", "192.0.2.1")], [domain("home.arpa")])
    assert errors == [("forwards.0.domain", "Home.Arpa.", "forward_is_local_domain")]


def test_own_addresses_refused():
    for server in [MAIN, MAIN + "#53", MAIN + "#5300", LISTEN, LISTEN + "#53"]:
        assert forward_errors([forward("a.example", server)]) == [
            ("forwards.0.servers", server, "own_address_refused")], server
    assert forward_errors([forward("a.example", LISTEN + "#5300")]) == []


def test_domain_is_forwarded():
    st = state([domain("corp.example"), domain("home.arpa")], forwards=[forward("Corp.Example", "192.0.2.1")])
    assert errors_of(st) == [("domains.0.name", "domain_is_forwarded")]


def test_cname_is_forwarded():
    st = state([], [record("ad.example.org", "CNAME", "x.example.com"), record("www.example.org", "CNAME", "x.example.com")],
               [forward("AD.example.org.", "192.0.2.1")])
    assert errors_of(st) == [("records.0.name", "cname_is_forwarded")]


def test_forward_is_cname_alias():
    records = [record("Ad.Example.Org.", "CNAME", "x.example.com"), record("nas.example.org", "A", "192.0.2.7")]
    errors = [(e["field"], e["value"], e["error"]) for e in unbound_zones.validate_forwards(
        [forward("nas.example.org", "192.0.2.1"), forward("ad.example.org", "192.0.2.1")], [], OWN, records)]
    assert errors == [("forwards.1.domain", "ad.example.org", "forward_is_cname_alias")]


def test_drop_invalid_keeps_the_forward_over_a_cname_alias():
    clean, errors = unbound_zones.drop_invalid(state([], [record("ad.example.org", "CNAME", "x.example.com")],
                                                     [forward("ad.example.org", "192.0.2.1")]))
    assert [(e["field"], e["error"]) for e in errors] == [("records.0.name", "cname_is_forwarded")]
    assert clean["records"] == [] and clean["forwards"] == [forward("ad.example.org", "192.0.2.1")]
    assert "redirect" not in unbound_zones.compile(clean)


def test_drop_invalid_keeps_the_good_forwards():
    raw = state([domain("home.arpa")], forwards=[
        forward("corp.example", "192.168.1.10"),
        forward("bad.example", "fd00::1"),
        forward("home.arpa", "192.0.2.1"),
        {"domain": "x.example", "servers": "192.0.2.1"},
        forward("ok.example", "192.0.2.9#5300"),
    ])
    clean, errors = unbound_zones.drop_invalid(raw)
    assert [(e["field"], e["error"]) for e in errors] == [
        ("domains.0.name", "domain_is_forwarded"),
        ("forwards.1.servers", "ipv6_server_refused"),
        ("forwards.3.servers", "invalid_server"),
    ]
    assert clean["domains"] == []
    assert clean["forwards"] == [forward("corp.example", "192.168.1.10"), forward("home.arpa", "192.0.2.1"),
                                 forward("ok.example", "192.0.2.9#5300")]
    assert "forward-addr: 192.0.2.9@5300" in unbound_zones.compile(clean)


def test_compile_refuses_newline_in_forward():
    for st in [state(forwards=[forward("a.example\nserver:", "192.0.2.1")]),
               state(forwards=[forward("a.example", "192.0.2.1\nserver:")])]:
        with pytest.raises(ValueError):
            unbound_zones.compile(st)


def test_state_keeps_forwards(tmp_path, monkeypatch):
    import unbound_local
    monkeypatch.setenv("AGENT_STATE_DIR", str(tmp_path))
    assert unbound_local.read_state() == state()
    st = state([domain("home.arpa")], [record("nas.home.arpa", "A", "192.168.1.10")],
               [forward("corp.example", "192.168.1.10#5300")])
    unbound_local.write_state(st)
    assert unbound_local.read_state() == st
    # A local names save keeps the stored forwards
    changed = unbound_local.updated_state({"domains": [], "records": []})
    assert changed == state(forwards=[forward("corp.example", "192.168.1.10#5300")])

# Live tests: a real unbound with the compiled text

def _unbound_or_skip():
    if shutil.which("unbound") and shutil.which("unbound-checkconf") and shutil.which("drill"):
        return
    message = "unbound, unbound-checkconf or drill is missing"
    if os.environ.get("UNBOUND_REQUIRED") == "1":
        pytest.fail(message)
    pytest.skip(message)


def _free_port():
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


def _write_conf(directory, st, port=0, extra="", body=None):
    header = f"""server:
    interface: 127.0.0.1@{port or 53}
    do-ip6: no
    username: ""
    chroot: ""
    directory: "{directory}"
    pidfile: "{directory}/unbound-{port}.pid"
    use-syslog: no
    logfile: ""
    access-control: 127.0.0.0/8 allow
    module-config: "iterator"
"""
    path = os.path.join(directory, f"unbound-{port}.conf")
    with open(path, "w") as fp:
        fp.write(header + extra + (body if body is not None else unbound_zones.compile(st)))
    return path


@pytest.fixture
def resolver(tmp_path):
    _unbound_or_skip()
    procs = []

    def start(st, extra="", body=None):
        port = _free_port()
        path = _write_conf(str(tmp_path), st, port, extra, body)
        proc = subprocess.Popen(["unbound", "-d", "-c", path], stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, text=True)
        procs.append(proc)
        for _ in range(50):
            if _query(port, "localhost")[0] == 0:
                return port
            if proc.poll() is not None:
                pytest.fail("unbound exited: " + proc.stdout.read())
            time.sleep(0.1)
        pytest.fail("unbound did not answer")

    yield start
    for proc in procs:
        proc.terminate()
        proc.wait(timeout=10)


def _query(port, name, rtype="A"):
    # A reverse query is a name of the form -x <address>
    args = name.split() if name.startswith("-x ") else [name]
    proc = subprocess.run(["drill", "-p", str(port), *args, "@127.0.0.1", rtype if args[0] != "-x" else "PTR"],
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=30)
    return proc.returncode, proc.stdout


def _answer(port, name, rtype="A"):
    code, out = _query(port, name, rtype)
    assert code == 0, out
    rcode = out.split("rcode: ", 1)[1].split(",", 1)[0]
    section = out.split(";; ANSWER SECTION:", 1)[1].split(";;", 1)[0]
    answers = [line.split() for line in section.splitlines() if line.strip()]
    return rcode, answers


def test_checkconf_accepts_every_fixture(tmp_path):
    _unbound_or_skip()
    for st in FIXTURES:
        path = _write_conf(str(tmp_path), st)
        proc = subprocess.run(["unbound-checkconf", path], stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT, text=True)
        assert proc.returncode == 0, proc.stdout


def test_live_closed_domain_nxdomain_and_record(resolver):
    port = resolver(HOME)
    rcode, answers = _answer(port, "nas.home.arpa", "A")
    assert rcode == "NOERROR"
    assert [a[-1] for a in answers] == ["192.168.1.10"]
    assert _answer(port, "zz.home.arpa", "A")[0] == "NXDOMAIN"


def test_live_private_ptr_answered_despite_default_zone(resolver):
    port = resolver(HOME)
    for address, name in [("192.168.1.10", "nas.home.arpa."), ("10.0.0.5", "box.home.arpa."),
                          ("fd00::10", "nas.home.arpa.")]:
        rcode, answers = _answer(port, f"-x {address}")
        assert rcode == "NOERROR", address
        assert [a[-1] for a in answers if a[3] == "PTR"] == [name]
    # Neighbors and a record with ptr off keep the NXDOMAIN of the default empty zone
    assert _answer(port, "-x 192.168.1.99")[0] == "NXDOMAIN"
    assert _answer(port, "-x 192.168.1.20")[0] == "NXDOMAIN"


def test_live_cname_local_target_resolves(resolver):
    port = resolver(HOME)
    rcode, answers = _answer(port, "files.home.arpa", "A")
    assert rcode == "NOERROR"
    assert [(a[3], a[-1]) for a in answers] == [("A", "192.168.1.10")]


def test_live_cname_external_target_resolves(resolver):
    port = resolver(HOME)
    rcode, answers = _answer(port, "www.home.arpa", "A")
    assert rcode == "NOERROR"
    types = [a[3] for a in answers]
    assert types[0] == "CNAME" and "A" in types, answers


# A fake upstream that serves a private domain and a private reverse zone
UPSTREAM = """server:
    local-zone: "corp.example." static
    local-data: "dc1.corp.example. 300 IN A 192.168.1.10"
    local-zone: "1.168.192.in-addr.arpa." static
    local-data: "10.1.168.192.in-addr.arpa. 300 IN PTR dc1.corp.example."
"""

# Test only: the fake upstream is on loopback, and private-address would drop its answers without the exception
FORWARDER = """    do-not-query-localhost: no
    private-address: 192.168.0.0/16
"""


def test_live_forward_answers_private_address_and_reverse(resolver):
    upstream = resolver(state(), body=UPSTREAM)
    # compile() without validate(): the test may forward to 127.0.0.1
    st = state(forwards=[forward("corp.example", f"127.0.0.1#{upstream}"),
                         forward("1.168.192.in-addr.arpa", f"127.0.0.1#{upstream}")])
    port = resolver(st, extra=FORWARDER)
    rcode, answers = _answer(port, "dc1.corp.example", "A")
    assert rcode == "NOERROR"
    assert [a[-1] for a in answers] == ["192.168.1.10"]
    rcode, answers = _answer(port, "-x 192.168.1.10")
    assert rcode == "NOERROR"
    assert [a[-1] for a in answers if a[3] == "PTR"] == ["dc1.corp.example."]
    # The rest of the /16 keeps the default empty zone
    assert _answer(port, "-x 192.168.2.10")[0] == "NXDOMAIN"


def _addresses(answers):
    return [a[-1] for a in answers if a[3] in ("A", "AAAA")]


def test_live_wildcard_apex(resolver):
    port = resolver(WILD)
    assert _addresses(_answer(port, "home.arpa", "A")[1]) == ["192.168.1.20"]


def test_live_wildcard_any_name(resolver):
    port = resolver(WILD)
    assert _addresses(_answer(port, "anything.home.arpa", "A")[1]) == ["192.168.1.20"]


def test_live_wildcard_any_depth(resolver):
    port = resolver(WILD)
    assert _addresses(_answer(port, "a.b.c.home.arpa", "A")[1]) == ["192.168.1.20"]


def test_live_static_exception(resolver):
    port = resolver(WILD)
    assert _addresses(_answer(port, "nas.home.arpa", "A")[1]) == ["192.168.1.30"]


def test_live_static_exception_closes_subnames(resolver):
    port = resolver(WILD)
    assert _answer(port, "x.nas.home.arpa", "A")[0] == "NXDOMAIN"


def test_live_wildcard_without_ipv6_aaaa_empty(resolver):
    port = resolver(WILD)
    assert _answer(port, "x.home.arpa", "AAAA") == ("NOERROR", [])


def test_live_wildcard_with_ipv6_answers_aaaa(resolver):
    port = resolver(WILD_ALL)
    assert _addresses(_answer(port, "x.home.arpa", "AAAA")[1]) == ["fd00::20"]
    assert _addresses(_answer(port, "x.apps.home.arpa", "A")[1]) == ["192.168.1.40"]
    assert _addresses(_answer(port, "x.apps.home.arpa", "AAAA")[1]) == ["fd00::40"]


def test_live_record_wildcard(resolver):
    port = resolver(WILD_ALL)
    assert _addresses(_answer(port, "tools.lan.example", "A")[1]) == ["192.168.1.50"]
    assert _addresses(_answer(port, "x.y.tools.lan.example", "A")[1]) == ["192.168.1.50"]
    assert _answer(port, "zz.lan.example", "A")[0] == "NXDOMAIN"


def test_live_redirect_exception(resolver):
    port = resolver(WILD_ALL)
    assert _addresses(_answer(port, "git.apps.home.arpa", "A")[1]) == ["192.168.1.41"]
    assert _addresses(_answer(port, "x.git.apps.home.arpa", "A")[1]) == ["192.168.1.41"]


def test_live_cname_exception_local_target(resolver):
    port = resolver(WILD_ALL)
    assert _addresses(_answer(port, "www.home.arpa", "A")[1]) == ["192.168.1.30"]


def test_live_cname_exception_external_target(resolver):
    port = resolver(WILD_ALL)
    rcode, answers = _answer(port, "ext.home.arpa", "A")
    assert rcode == "NOERROR"
    assert answers[0][3] == "CNAME"
    assert "192.168.1.20" not in [a[-1] for a in answers]


def test_live_wildcard_domain_forward_trap(resolver):
    upstream = resolver(state(), body="""server:
    local-zone: "ad.home.arpa." static
    local-data: "dc1.ad.home.arpa. 300 IN A 192.168.1.10"
""")
    st = state([wdomain("home.arpa", "192.168.1.20")], forwards=[forward("ad.home.arpa", f"127.0.0.1#{upstream}")])
    port = resolver(st, extra=FORWARDER)
    assert _addresses(_answer(port, "dc1.ad.home.arpa", "A")[1]) == ["192.168.1.10"]
    assert _answer(port, "nope.ad.home.arpa", "A")[0] == "NXDOMAIN"
    assert _addresses(_answer(port, "other.home.arpa", "A")[1]) == ["192.168.1.20"]


def test_live_wildcard_has_no_ptr(resolver):
    port = resolver(WILD_ALL)
    assert _answer(port, "-x 192.168.1.20")[0] == "NXDOMAIN"
    assert _answer(port, "-x 192.168.1.40")[0] == "NXDOMAIN"


CNAME_WILD = state(
    [wdomain("home.arpa", "192.168.1.20", "fd00::20"), domain("lan2.example")],
    [
        record("www.example.org", "CNAME", "foo.home.arpa"),
        record("apex.example.org", "CNAME", "home.arpa"),
        wrecord("apps.lan", "A", "192.168.1.40"),
        record("w.lan2.example", "CNAME", "x.apps.lan"),
    ],
)


def test_live_cname_to_name_under_wildcard_domain(resolver):
    port = resolver(CNAME_WILD)
    for name in ("www.example.org", "apex.example.org"):
        rcode, answers = _answer(port, name, "A")
        assert rcode == "NOERROR"
        assert [(a[3], a[-1]) for a in answers] == [("A", "192.168.1.20")], name
        rcode, answers = _answer(port, name, "AAAA")
        assert [(a[3], a[-1]) for a in answers] == [("AAAA", "fd00::20")], name


def test_live_cname_to_name_under_record_wildcard(resolver):
    port = resolver(CNAME_WILD)
    rcode, answers = _answer(port, "w.lan2.example", "A")
    assert rcode == "NOERROR"
    assert [(a[3], a[-1]) for a in answers] == [("A", "192.168.1.40")]


def test_apply_keeps_the_files_while_unbound_starts(tmp_path, monkeypatch):
    import unbound_local
    monkeypatch.setenv("AGENT_STATE_DIR", str(tmp_path))
    calls = []
    monkeypatch.setattr(unbound_local, "is_server_active", lambda: True)
    monkeypatch.setattr(unbound_local, "checkconf", lambda active: (0, ""))
    monkeypatch.setattr(unbound_local, "_control", lambda command: calls.append(command) or False)
    # Unbound never answers on the control socket
    monkeypatch.setattr(unbound_local, "_exec", lambda *args, timeout=None: (1, "", ""))
    monkeypatch.setattr(unbound_local, "CONTROL_WAIT", 0)
    st = state([domain("home.arpa")], forwards=[forward("corp.example", "192.0.2.1")])
    assert unbound_local.apply(unbound_zones.normalize(st))
    assert calls == []
    assert unbound_local.read_state() == unbound_zones.normalize(st)
    assert "corp.example" in (tmp_path / "unbound.d" / "local.conf").read_text()


def test_wait_control_socket_needs_an_answer(monkeypatch):
    import unbound_local
    probes = []

    def fake_exec(*args, timeout=None):
        probes.append((args, timeout))
        # A stale socket file: status fails twice before Unbound listens
        return (0 if len(probes) == 3 else 1), "", ""

    monkeypatch.setattr(unbound_local, "_exec", fake_exec)
    monkeypatch.setattr(unbound_local.time, "sleep", lambda seconds: None)
    assert unbound_local.wait_control_socket(30)
    assert probes == [(("unbound-control", "status"), unbound_local.CONTROL_PROBE_TIMEOUT)] * 3


def test_exec_timeout_counts_as_a_failure(monkeypatch):
    import subprocess
    import unbound_local

    def hang(*args, **kwargs):
        raise subprocess.TimeoutExpired(args[0], kwargs["timeout"])

    monkeypatch.setattr(unbound_local.subprocess, "run", hang)
    assert unbound_local._exec("unbound-control", "status", timeout=5)[0] != 0


# Wildcards

def test_wildcard_domain_compiles_redirect_and_data():
    out = lines(unbound_zones.compile(WILD))
    assert '    local-zone: "home.arpa." redirect' in out
    assert '    local-data: "home.arpa. 300 IN A 192.168.1.20"' in out
    assert not [line for line in out if "IN AAAA" in line]
    out = lines(unbound_zones.compile(state([wdomain("home.arpa", "192.168.1.20", "FD00:0::20")])))
    assert '    local-data: "home.arpa. 300 IN AAAA fd00::20"' in out


def test_record_wildcard_compiles_redirect():
    out = lines(unbound_zones.compile(state([domain("lan.example")], [wrecord("Tools.lan.example.", "A", "192.168.1.50")])))
    assert '    local-zone: "tools.lan.example." redirect' in out
    assert '    local-data: "tools.lan.example. 300 IN A 192.168.1.50"' in out


def test_record_wildcard_outside_domains_is_redirect_not_transparent():
    out = lines(unbound_zones.compile(state([], [wrecord("apps.example", "A", "192.0.2.40")])))
    assert '    local-zone: "apps.example." redirect' in out
    assert '    local-zone: "apps.example." transparent' not in out


def test_exception_static_under_record_wildcard_outside_domains():
    out = lines(unbound_zones.compile(state([], [wrecord("other.example", "A", "192.0.2.40"),
                                                 record("x.other.example", "A", "192.0.2.41", ptr=False)])))
    assert '    local-zone: "x.other.example." static' in out
    assert '    local-zone: "x.other.example." transparent' not in out


def test_exception_types_under_wildcard_domain():
    out = lines(unbound_zones.compile(WILD_ALL))
    assert '    local-zone: "nas.home.arpa." static' in out
    # A CNAME to a local target is flattened, so it gets a static zone
    assert '    local-zone: "www.home.arpa." static' in out
    assert '    local-zone: "ext.home.arpa." redirect' in out
    assert '    local-zone: "git.apps.home.arpa." redirect' in out
    assert '    local-zone: "apps.home.arpa." redirect' in out


def test_forward_under_wildcard_keeps_transparent():
    out = lines(unbound_zones.compile(WILD_ALL))
    assert '    local-zone: "ad.home.arpa." transparent' in out


def test_no_exception_for_name_outside_wildcards():
    out = lines(unbound_zones.compile(state([wdomain("home.arpa", "192.168.1.20")],
                                            [record("pc.lan.example", "A", "192.0.2.9", ptr=False)])))
    assert '    local-zone: "pc.lan.example." transparent' in out
    assert not [line for line in out if "pc.lan.example." in line and line.endswith("static")]


def test_wildcard_gets_no_ptr():
    st = state([], [wrecord("apps.example", "A", "192.0.2.40")])
    assert "PTR" not in unbound_zones.compile(st)
    assert unbound_zones.normalize(st)["records"][0]["ptr"] is False


def test_cname_subdomains_refused():
    item = record("a.example", "CNAME", "b.example")
    item["subdomains"] = True
    assert errors_of(state([], [item])) == [("records.0.subdomains", "subdomains_on_cname")]


def test_cname_under_wildcard_allowed():
    st = state([], [wrecord("apps.example", "A", "192.0.2.40"), record("c.apps.example", "CNAME", "www.iana.org")])
    assert errors_of(st) == []


def test_duplicate_wildcard_same_type():
    st = state([], [wrecord("apps.example", "A", "192.0.2.40"), wrecord("apps.example", "A", "192.0.2.41")])
    assert errors_of(st) == [("records.1.name", "duplicate_wildcard")]


def test_a_and_aaaa_wildcards_same_name_allowed():
    st = state([], [wrecord("apps.example", "A", "192.0.2.40"), wrecord("apps.example", "AAAA", "fd00::40")])
    assert errors_of(st) == []


def test_record_wildcard_on_wildcard_domain_refused():
    st = state([wdomain("home.arpa", "192.168.1.20")], [wrecord("home.arpa", "A", "192.168.1.40")])
    assert errors_of(st) == [("records.0.name", "duplicate_wildcard")]


def test_plain_record_on_wildcard_name_refused():
    for rows in ([wrecord("apps.example", "A", "192.0.2.40"), record("apps.example", "A", "192.0.2.41")],
                 [record("apps.example", "AAAA", "fd00::41"), wrecord("apps.example", "A", "192.0.2.40")],
                 [wrecord("apps.example", "A", "192.0.2.40"), record("apps.example", "CNAME", "b.example")]):
        errs = errors_of(state([], rows))
        assert [e[1] for e in errs] == ["duplicate_wildcard"], rows
    st = state([wdomain("home.arpa", "192.168.1.20")], [record("home.arpa", "A", "192.168.1.5")])
    assert errors_of(st) == [("records.0.name", "duplicate_wildcard")]


def test_wildcard_is_domain():
    for mode in ("closed", "open"):
        st = state([domain("lan.example", mode)], [wrecord("lan.example", "A", "192.0.2.40")])
        assert errors_of(st) == [("records.0.name", "wildcard_is_domain")]


def test_wildcard_is_forwarded():
    st = state([], [wrecord("corp.example", "A", "192.0.2.40")], [forward("corp.example", "192.168.1.10")])
    assert errors_of(st) == [("records.0.name", "wildcard_is_forwarded")]


def test_forward_is_wildcard():
    records = [unbound_zones.normalize(state([], [wrecord("apps.example", "A", "192.0.2.40")]))["records"][0]]
    errs = unbound_zones.validate_forwards([forward("Apps.example", "192.168.1.10")], [], OWN, records)
    assert [(e["field"], e["error"]) for e in errs] == [("forwards.0.domain", "forward_is_wildcard")]
    # A forward below the wildcard name is fine
    assert unbound_zones.validate_forwards([forward("x.apps.example", "192.168.1.10")], [], OWN, records) == []


def test_wildcard_domain_address_required_and_checked():
    for bad in ("", "nope", "fd00::1", "192.168.1.300"):
        st = state([wdomain("home.arpa", bad)])
        assert errors_of(st) == [("domains.0.address", "invalid_ipv4")], bad
    missing = state([{"name": "home.arpa", "mode": "wildcard"}])
    assert errors_of(missing) == [("domains.0.address", "invalid_ipv4")]


def test_wildcard_domain_address6_invalid_and_scope_id():
    for bad in ("nope", "192.168.1.1", "fd00::1%eth0"):
        st = state([wdomain("home.arpa", "192.168.1.20", bad)])
        assert errors_of(st) == [("domains.0.address6", "invalid_ipv6")], bad


def test_normalize_defaults_for_old_rows():
    norm = unbound_zones.normalize({"domains": [{"name": "a.example", "mode": "closed"},
                                                {"name": "b.example", "mode": "wildcard", "address": "192.0.2.1"}],
                                    "records": [{"name": "x.a.example", "type": "A", "value": "192.0.2.2", "ptr": True}]})
    assert norm["records"][0]["subdomains"] is False
    assert norm["records"][0]["ptr"] is True
    assert norm["domains"][0] == {"name": "a.example", "mode": "closed"}
    assert norm["domains"][1] == {"name": "b.example", "mode": "wildcard", "address": "192.0.2.1", "address6": ""}


def test_drop_invalid_skips_bad_wildcard_rows():
    bad_cname = record("a.example", "CNAME", "b.example")
    bad_cname["subdomains"] = True
    st = state([wdomain("home.arpa", ""), wdomain("ok.example", "192.0.2.1")],
               [bad_cname, wrecord("apps.example", "A", "192.0.2.40")],
               [forward("apps.example", "192.168.1.10")])
    kept, errors = unbound_zones.drop_invalid(st)
    assert [d["name"] for d in kept["domains"]] == ["ok.example"]
    # The wildcard record on a forwarded name is dropped, the forward stays
    assert kept["records"] == []
    assert [f["domain"] for f in kept["forwards"]] == ["apps.example"]
    assert {e["error"] for e in errors} == {"invalid_ipv4", "subdomains_on_cname", "wildcard_is_forwarded"}


def test_cname_under_wildcard_is_flattened_and_valid():
    assert errors_of(CNAME_WILD) == []
    out = lines(unbound_zones.compile(CNAME_WILD))
    assert '    local-data: "www.example.org. 300 IN A 192.168.1.20"' in out
    assert '    local-data: "www.example.org. 300 IN AAAA fd00::20"' in out
    assert '    local-data: "apex.example.org. 300 IN A 192.168.1.20"' in out
    assert '    local-data: "w.lan2.example. 300 IN A 192.168.1.40"' in out
    assert not [line for line in out if "IN CNAME" in line]
    assert '    local-zone: "www.example.org." transparent' in out
    # Inside the wildcard domain the flattened alias gets the static exception
    inside = lines(unbound_zones.compile(state([wdomain("home.arpa", "192.168.1.20")],
                                               [record("w.home.arpa", "CNAME", "foo.home.arpa")])))
    assert '    local-zone: "w.home.arpa." static' in inside
    assert '    local-data: "w.home.arpa. 300 IN A 192.168.1.20"' in inside


def test_cname_under_wildcard_stops_at_a_nearer_zone():
    # A forward or a record of its own below the wildcard is not covered by it
    for extra, target in (([], "x.ad.home.arpa"), ([record("nas.home.arpa", "A", "192.168.1.30")], "x.nas.home.arpa")):
        st = state([wdomain("home.arpa", "192.168.1.20")], extra + [record("w.example.org", "CNAME", target)],
                   [forward("ad.home.arpa", "192.168.1.10")] if not extra else [])
        out = lines(unbound_zones.compile(st))
        assert f'    local-data: "w.example.org. 300 IN CNAME {target}."' in out
        assert not [line for line in out if "w.example.org. 300 IN A " in line]


def test_cname_target_unknown_in_closed_domain_still_refused():
    st = state([domain("home.arpa")], [record("w.home.arpa", "CNAME", "foo.home.arpa")])
    assert errors_of(st) == [("records.0.value", "cname_target_unknown")]


# Cluster names

def a_line(name, address):
    return f'    local-data: "{name}. 300 IN A {address}"'


def zone_line(name, ztype):
    return f'    local-zone: "{name}." {ztype}'


def cluster_state(hosts=(), nodes=None, **kwargs):
    nodes = [node(1, "node1.example.org", "192.0.2.10")] if nodes is None else nodes
    return state(cluster=snap(nodes, hosts, kwargs.pop("realms", ())), **kwargs)


def test_cluster_name_outside_domains_is_transparent():
    out = lines(unbound_zones.compile(cluster_state([host("app.example.org", 1)])))
    assert zone_line("app.example.org", "transparent") in out
    assert a_line("app.example.org", "192.0.2.10") in out
    # The node FQDN too, and no PTR
    assert a_line("node1.example.org", "192.0.2.10") in out
    assert not any("PTR" in line for line in out)


def test_cluster_name_inside_domain_gets_data_only():
    for mode in ("closed", "open"):
        out = lines(unbound_zones.compile(cluster_state([host("app.lan.example", 1)], domains=[domain("lan.example", mode)])))
        assert a_line("app.lan.example", "192.0.2.10") in out
        assert not any('"app.lan.example."' in line and "local-zone" in line for line in out)


def test_cluster_name_below_wildcard_gets_static_exception():
    st = cluster_state([host("app.wild.example", 1), host("x.apps.example.org", 1)],
                       domains=[wdomain("wild.example", "192.0.2.99")],
                       records=[wrecord("apps.example.org", "A", "192.0.2.98")])
    out = lines(unbound_zones.compile(st))
    assert zone_line("app.wild.example", "static") in out
    assert a_line("app.wild.example", "192.0.2.10") in out
    assert zone_line("x.apps.example.org", "static") in out
    assert a_line("x.apps.example.org", "192.0.2.10") in out


def test_manual_record_wins_over_cluster_name():
    for rec in (record("app.example.org", "A", "192.0.2.50"), record("app.example.org", "AAAA", "fd00::50"),
                record("app.example.org", "CNAME", "www.iana.org")):
        st = cluster_state([host("app.example.org", 1)], records=[rec])
        assert a_line("app.example.org", "192.0.2.10") not in lines(unbound_zones.compile(st)), rec
        row = [r for r in unbound_zones.cluster_rows(st) if r["name"] == "app.example.org"][0]
        assert row["overridden"] and not row["excluded"]


def test_wildcard_name_wins_over_cluster_name():
    st = cluster_state([host("wild.example", 1), host("apps.example.org", 1)],
                       domains=[wdomain("wild.example", "192.0.2.99")],
                       records=[wrecord("apps.example.org", "A", "192.0.2.98")])
    out = lines(unbound_zones.compile(st))
    assert a_line("wild.example", "192.0.2.10") not in out
    assert a_line("apps.example.org", "192.0.2.10") not in out


def test_cluster_name_below_external_cname_alias_is_skipped():
    st = cluster_state([host("x.www.example.org", 1)], records=[record("www.example.org", "CNAME", "www.iana.org")])
    assert a_line("x.www.example.org", "192.0.2.10") not in lines(unbound_zones.compile(st))
    assert [r["overridden"] for r in unbound_zones.cluster_rows(st) if r["name"] == "x.www.example.org"] == [True]


def test_exclusion_wins():
    st = cluster_state([host("app.example.org", 1)], exclusions=["APP.example.org."])
    out = lines(unbound_zones.compile(st))
    assert a_line("app.example.org", "192.0.2.10") not in out
    assert a_line("node1.example.org", "192.0.2.10") in out
    row = [r for r in unbound_zones.cluster_rows(st) if r["name"] == "app.example.org"][0]
    assert row["excluded"]


def test_autofill_off_compiles_no_cluster_name_and_keeps_the_realm():
    st = cluster_state([host("app.example.org", 1)], realms=[realm("ad.example.com", "192.0.2.30")], autofill=False)
    text = unbound_zones.compile(st)
    assert "example.org" not in text
    assert 'name: "ad.example.com."' in text


def test_two_serving_nodes_give_two_a_records():
    st = cluster_state([host("app.example.org", 1, 2)],
                       nodes=[node(1, "node1.example.org", "192.0.2.10"), node(2, "", "192.0.2.20")])
    out = lines(unbound_zones.compile(st))
    assert a_line("app.example.org", "192.0.2.10") in out
    assert a_line("app.example.org", "192.0.2.20") in out
    # An empty FQDN gives no name
    assert [r["name"] for r in unbound_zones.cluster_rows(st) if r["source"] == "node"] == ["node1.example.org"]


def test_unknown_node_names_are_absent():
    for main_ip in ("127.0.0.1", "fd00::1", "", "0.0.0.0"):
        st = cluster_state([host("app.example.org", 1)], nodes=[node(1, "node1.example.org", main_ip)])
        assert "example.org" not in unbound_zones.compile(st), main_ip
        assert unbound_zones.cluster_rows(st) == []
        assert unbound_zones.cluster_nodes(st)[0]["known"] is False
        # An override makes them present at its address
        st["node_overrides"] = [{"node_id": 1, "address": "192.0.2.77"}]
        assert a_line("app.example.org", "192.0.2.77") in lines(unbound_zones.compile(st))


def test_override_wins_over_main_ip():
    st = cluster_state([host("app.example.org", 1)], overrides=[{"node_id": "1", "address": " 192.0.2.77"}])
    out = lines(unbound_zones.compile(st))
    assert a_line("app.example.org", "192.0.2.77") in out
    assert a_line("app.example.org", "192.0.2.10") not in out
    assert unbound_zones.cluster_nodes(st) == [{
        "node_id": 1, "name": "", "fqdn": "node1.example.org", "main_ip": "192.0.2.10",
        "known": True, "override": "192.0.2.77", "address": "192.0.2.77"}]


def test_host_of_an_unlisted_node_is_skipped():
    st = cluster_state([host("app.example.org", 3)])
    assert "app.example.org" not in unbound_zones.compile(st)


def test_bad_snapshot_values_are_dropped():
    bad = ["App.Example.org", "*.example.org", "printer.local", "a\nb.example.org", "a\\b.example.org",
           'a"b.example.org', "localhost", "", None, 5]
    st = cluster_state([host(name, 1) for name in bad] + [{"name": "ok.example.org", "node_ids": [1, "x", True]}, "junk"],
                       nodes=[node(1, "node1.example.org\nx", "192.0.2.10"), node("x"), "junk"])
    st["cluster"]["realms"] = [realm("bad realm", "192.0.2.30"), realm("ad.example.com", "x", "127.0.0.1"), "junk"]
    text = unbound_zones.compile(st)
    names = [r["name"] for r in unbound_zones.cluster_rows(st)]
    # The uppercase name is normalized, not refused
    assert names == ["app.example.org", "ok.example.org"]
    assert "node1" not in text and "ad.example.com" not in text
    # A snapshot of the wrong shape compiles as empty
    for cluster in ([], "x", {"nodes": "x", "hosts": None}):
        assert unbound_zones.compile(state(cluster=cluster)) == "server:\n"


def test_realm_compiles_like_a_forward():
    st = cluster_state(realms=[realm("AD.example.com", "192.0.2.31", "192.0.2.30", "192.0.2.30")], nodes=[])
    out = lines(unbound_zones.compile(st))
    assert '    domain-insecure: "ad.example.com."' in out
    assert '    private-domain: "ad.example.com."' in out
    assert zone_line("ad.example.com", "transparent") in out
    assert out[out.index("forward-zone:"):] == ["forward-zone:", '    name: "ad.example.com."',
                                                 "    forward-addr: 192.0.2.30", "    forward-addr: 192.0.2.31"]
    assert unbound_zones.automatic_forwards(st) == [
        {"domain": "ad.example.com", "servers": ["192.0.2.30", "192.0.2.31"], "own_servers": [],
         "overridden": False}]


def test_realm_to_an_own_address_is_not_written():
    st = cluster_state(realms=[realm("ad.example.com", "192.0.2.30")], nodes=[])
    own = [("192.0.2.30", None)]
    assert "forward-zone" not in unbound_zones.compile(st, own)
    assert unbound_zones.automatic_forwards(st, own) == [
        {"domain": "ad.example.com", "servers": ["192.0.2.30"], "own_servers": ["192.0.2.30"],
         "overridden": False}]


def test_realm_to_the_listen_address_is_refused_on_port_53_only():
    st = cluster_state(realms=[realm("ad.example.com", "192.0.2.30")], nodes=[])
    assert "forward-zone" not in unbound_zones.compile(st, [("192.0.2.30", 53)])
    assert "forward-addr: 192.0.2.30" in unbound_zones.compile(st, [("192.0.2.30", 853)])


def test_realm_keeps_the_servers_that_are_not_own():
    st = cluster_state(realms=[realm("ad.example.com", "192.0.2.30", "192.0.2.31")], nodes=[])
    out = lines(unbound_zones.compile(st, [("192.0.2.30", None)]))
    assert out[out.index("forward-zone:"):] == ["forward-zone:", '    name: "ad.example.com."',
                                                 "    forward-addr: 192.0.2.31"]
    assert unbound_zones.automatic_forwards(st, [("192.0.2.30", None)])[0]["own_servers"] == ["192.0.2.30"]


def test_realm_is_written_on_a_node_where_the_address_is_not_own():
    st = cluster_state(realms=[realm("ad.example.com", "192.0.2.30")], nodes=[])
    assert "forward-addr: 192.0.2.30" in unbound_zones.compile(st, [("192.0.2.99", None)])
    assert "forward-addr: 192.0.2.30" in unbound_zones.compile(st)


def test_overridden_realm_with_an_own_server_reports_both():
    st = cluster_state(realms=[realm("ad.example.com", "192.0.2.30")], nodes=[],
                       forwards=[forward("ad.example.com", "192.0.2.40")])
    item = unbound_zones.automatic_forwards(st, [("192.0.2.30", None)])[0]
    assert item["overridden"] is True and item["own_servers"] == ["192.0.2.30"]
    text = unbound_zones.compile(st, [("192.0.2.30", None)])
    assert "192.0.2.40" in text and "192.0.2.30" not in text


def test_manual_forward_wins_over_realm():
    st = cluster_state(realms=[realm("ad.example.com", "192.0.2.30")], nodes=[],
                       forwards=[forward("ad.example.com", "192.0.2.40")])
    text = unbound_zones.compile(st)
    assert "192.0.2.40" in text and "192.0.2.30" not in text
    assert text.count('name: "ad.example.com."') == 1
    assert unbound_zones.automatic_forwards(st)[0]["overridden"] is True


def test_realm_equal_to_local_domain_is_skipped():
    st = cluster_state(realms=[realm("ad.example.com", "192.0.2.30")], nodes=[], domains=[domain("ad.example.com")])
    text = unbound_zones.compile(st)
    assert "forward-zone" not in text
    assert zone_line("ad.example.com", "static") in lines(text)
    assert unbound_zones.automatic_forwards(st)[0]["overridden"] is True


def test_cluster_settings_validation():
    st = state(exclusions=["ok.example.org", "bad name", "x.local"],
               overrides=[{"node_id": 1, "address": "127.0.0.1"}, {"node_id": 2, "address": "0.0.0.0"},
                          {"node_id": 3, "address": "fd00::1"}, {"node_id": 3, "address": "192.0.2.5"},
                          {"node_id": "x", "address": "192.0.2.6"}, {"node_id": 4, "address": "192.0.2.7"}])
    assert errors_of(st) == [
        ("cluster_exclusions.1", "invalid_name"),
        ("cluster_exclusions.2", "local_domain_refused"),
        ("node_overrides.0.address", "loopback_address_refused"),
        ("node_overrides.1.address", "loopback_address_refused"),
        ("node_overrides.2.address", "invalid_ipv4"),
        ("node_overrides.3.node_id", "duplicate_override"),
        ("node_overrides.4.node_id", "invalid_node_id"),
    ]
    clean, _ = unbound_zones.drop_invalid(st)
    assert clean["cluster_exclusions"] == ["ok.example.org"]
    assert clean["node_overrides"] == [{"node_id": 4, "address": "192.0.2.7"}]


def test_normalize_keeps_the_cluster_keys():
    st = state(exclusions=["A.example.org.", "a.example.org"], overrides=[{"node_id": "2", "address": "192.0.2.5"}],
               cluster=snap([node(1)]), autofill=False)
    norm = unbound_zones.normalize(st)
    assert norm["cluster_exclusions"] == ["a.example.org"]
    assert norm["node_overrides"] == [{"node_id": 2, "address": "192.0.2.5"}]
    assert norm["cluster"] == snap([node(1)])
    assert norm["autofill"] is False
    # An old state gets the defaults
    assert unbound_zones.normalize({"domains": [], "records": [], "forwards": []}) == state()


def test_live_cluster_names(resolver):
    port = resolver(CLUSTER)
    assert sorted(_addresses(_answer(port, "app.example.org")[1])) == ["192.0.2.10", "192.0.2.20"]
    assert _addresses(_answer(port, "nas.lan.example")[1]) == ["192.0.2.10"]
    # A static exception below the wildcard domain
    assert _addresses(_answer(port, "x.wild.example")[1]) == ["192.0.2.20"]
    assert _answer(port, "y.x.wild.example")[0] == "NXDOMAIN"
    assert _addresses(_answer(port, "node2.example.org")[1]) == ["192.0.2.20"]


def test_cname_to_cluster_name_is_flattened():
    st = cluster_state([host("app.example.org", 1)], records=[record("go.example.net", "CNAME", "app.example.org")])
    out = lines(unbound_zones.compile(st))
    assert a_line("go.example.net", "192.0.2.10") in out
    assert zone_line("go.example.net", "transparent") in out
    assert not any("CNAME" in line or "redirect" in line for line in out)
    # Not an external alias: a cluster name below it is still compiled
    st["cluster"]["hosts"].append(host("x.go.example.net", 1))
    assert a_line("x.go.example.net", "192.0.2.10") in lines(unbound_zones.compile(st))
    assert not [r for r in unbound_zones.cluster_rows(st) if r["overridden"]]


def test_cname_to_cluster_name_of_two_nodes_gets_both_addresses():
    st = cluster_state([host("app.example.org", 1, 2)], records=[record("go.example.net", "CNAME", "app.example.org")],
                       nodes=[node(1, "", "192.0.2.10"), node(2, "", "192.0.2.20")])
    out = lines(unbound_zones.compile(st))
    assert a_line("go.example.net", "192.0.2.10") in out
    assert a_line("go.example.net", "192.0.2.20") in out


def test_cname_to_unused_cluster_name_stays_external():
    for extra in ({"exclusions": ["app.example.org"]}, {"autofill": False}):
        st = cluster_state([host("app.example.org", 1)], records=[record("go.example.net", "CNAME", "app.example.org")],
                           **extra)
        out = lines(unbound_zones.compile(st))
        assert zone_line("go.example.net", "redirect") in out, extra
        assert '    local-data: "go.example.net. 300 IN CNAME app.example.org."' in out


def test_live_cname_to_cluster_name(resolver):
    st = cluster_state([host("app.example.org", 1)], records=[record("go.example.net", "CNAME", "app.example.org")])
    port = resolver(st)
    assert _addresses(_answer(port, "go.example.net")[1]) == ["192.0.2.10"]



def source(st, name):
    return unbound_zones.answer_source(st, name)


def test_source_manual_record_is_local():
    st = state([domain("home.arpa")], [record("nas.home.arpa", "A", "192.168.1.10")])
    assert source(st, "nas.home.arpa") == "local"
    assert source(st, "NAS.home.arpa.") == "local"


def test_source_cluster_name():
    st = cluster_state([host("app.example.org", 1)])
    assert source(st, "app.example.org") == "cluster"
    assert source(st, "node1.example.org") == "cluster"


def test_source_cluster_name_shadowed_by_manual_record_is_local():
    st = cluster_state([host("app.example.org", 1)], records=[record("app.example.org", "A", "192.0.2.50")])
    assert source(st, "app.example.org") == "local"


def test_source_forward():
    st = state([domain("home.arpa")], forwards=[forward("corp.example", "192.168.1.1")])
    assert source(st, "dc1.corp.example") == "forward"
    assert source(st, "corp.example") == "forward"


def test_source_forward_under_wildcard_domain():
    st = state([wdomain("example", "192.0.2.99")], forwards=[forward("corp.example", "192.168.1.1")])
    assert source(st, "dc1.corp.example") == "forward"
    assert source(st, "other.example") == "local"


def test_source_closed_domain_miss_is_local():
    st = state([domain("home.arpa")], [record("nas.home.arpa", "A", "192.168.1.10")])
    assert source(st, "ghost.home.arpa") == "local"


def test_source_record_wildcard_subname_is_local():
    st = state(records=[wrecord("apps.example.org", "A", "192.0.2.98")])
    assert source(st, "x.apps.example.org") == "local"


def test_source_open_domain_is_recursion():
    st = state([domain("iana.org", "open")], [record("test.iana.org", "A", "192.0.2.1")])
    assert source(st, "www.iana.org") == "recursion"
    assert source(st, "test.iana.org") == "local"


def test_source_outside_every_domain_is_recursion():
    st = state([domain("home.arpa")])
    assert source(st, "www.example.com") == "recursion"
    assert source(state(), "www.example.com") == "recursion"


def test_source_realm_forward():
    st = cluster_state(realms=[realm("ad.example.com", "192.0.2.30")], nodes=[])
    assert source(st, "dc1.ad.example.com") == "forward"


def test_source_refused_realm_is_recursion():
    st = cluster_state(realms=[realm("ad.example.com", "192.0.2.30")], nodes=[])
    assert unbound_zones.answer_source(st, "dc1.ad.example.com", [("192.0.2.30", None)]) == "recursion"
    assert unbound_zones.answer_source(st, "dc1.ad.example.com", [("192.0.2.99", None)]) == "forward"


def test_source_forward_wins_over_a_longer_transparent_zone():
    # The record makes a.corp.example a transparent zone, longer than the forward
    st = state(records=[record("a.corp.example", "A", "192.0.2.1")], forwards=[forward("corp.example", "192.168.1.1")])
    assert source(st, "b.a.corp.example") == "forward"
    assert source(st, "a.corp.example") == "local"


def test_source_longer_static_zone_wins_over_forward():
    st = state([domain("lan.corp.example")], forwards=[forward("corp.example", "192.168.1.1")])
    assert source(st, "x.lan.corp.example") == "local"


# Forward over TLS

def _tls_errors(servers, enabled=True, own=()):
    return [(e["field"], e["error"]) for e in unbound_zones.validate_tls_servers(servers, enabled, own)]


def test_tls_servers_valid():
    assert _tls_errors(["9.9.9.9#dns.quad9.net", "1.1.1.1#Cloudflare-DNS.com."]) == []


def test_tls_servers_required_only_when_on():
    assert _tls_errors([]) == [("forward_tls_servers", "forward_tls_servers_required")]
    assert _tls_errors([], enabled=False) == []


def test_tls_servers_refusals():
    servers = [
        "dns.quad9.net#dns.quad9.net",
        "9.9.9.9",
        "9.9.9.9#",
        "2620:fe::fe#dns.quad9.net",
        "127.0.0.53#x.example",
        "0.0.0.0#x.example",
        "9.9.9.9#bad_name.example",
    ]
    assert _tls_errors(servers, enabled=False) == [
        ("forward_tls_servers.0", "invalid_server"),
        ("forward_tls_servers.1", "tls_name_required"),
        ("forward_tls_servers.2", "tls_name_required"),
        ("forward_tls_servers.3", "ipv6_server_refused"),
        ("forward_tls_servers.4", "loopback_server_refused"),
        ("forward_tls_servers.5", "loopback_server_refused"),
        ("forward_tls_servers.6", "invalid_tls_name"),
    ]


def test_tls_servers_port_is_not_a_tls_name():
    # IP#port is the syntax of a domain forward
    assert _tls_errors(["9.9.9.9#853"]) == [("forward_tls_servers.0", "invalid_tls_name")]
    assert _tls_errors(["9.9.9.9#1.2"]) == [("forward_tls_servers.0", "invalid_tls_name")]


def test_tls_servers_own_address():
    own = [("10.0.0.5", None), ("192.168.1.10", 53), ("192.168.1.10", None)]
    assert _tls_errors(["10.0.0.5#a.example", "192.168.1.10#a.example"], own=own) == [
        ("forward_tls_servers.0", "own_address_refused"),
        ("forward_tls_servers.1", "own_address_refused"),
    ]
    # Only port 53 of this address is ours, 853 is another server
    assert _tls_errors(["192.168.1.10#a.example"], own=[("192.168.1.10", 53)]) == []


def test_tls_servers_duplicate_after_normalize():
    assert _tls_errors(["9.9.9.9#dns.quad9.net", " 9.9.9.9#DNS.quad9.net. "]) == [
        ("forward_tls_servers.1", "duplicate_server"),
    ]


def test_tls_servers_error_keeps_the_raw_value():
    [error] = unbound_zones.validate_tls_servers(["9.9.9.9"], True)
    assert error == {"field": "forward_tls_servers.0", "parameter": "0", "value": "9.9.9.9",
                     "error": "tls_name_required"}


def test_tls_servers_not_a_list():
    assert _tls_errors("9.9.9.9#dns.quad9.net") == [("forward_tls_servers", "forward_tls_servers_required")]


def test_normalize_tls_server():
    assert unbound_zones.normalize_tls_server(" 9.9.9.9#DNS.Quad9.net. ") == "9.9.9.9#dns.quad9.net"
    assert unbound_zones.normalize_tls_server("9.9.9.9") == "9.9.9.9"


def test_normalize_keeps_the_tls_servers():
    state = unbound_zones.normalize({"forward_tls_servers": ["9.9.9.9#DNS.quad9.net"]})
    assert state["forward_tls_servers"] == ["9.9.9.9#dns.quad9.net"]
    assert unbound_zones.normalize({})["forward_tls_servers"] == []
    assert unbound_zones.normalize({"forward_tls_servers": "9.9.9.9#x.example"})["forward_tls_servers"] == []


def test_drop_invalid_keeps_the_tls_servers():
    state, _ = unbound_zones.drop_invalid({"forward_tls_servers": ["9.9.9.9#dns.quad9.net"]})
    assert state["forward_tls_servers"] == ["9.9.9.9#dns.quad9.net"]


def test_compile_ignores_the_tls_servers():
    assert unbound_zones.compile({"forward_tls_servers": ["9.9.9.9#dns.quad9.net"]}) == unbound_zones.compile({})


def test_valid_tls_servers_drops_bad_rows():
    servers, errors = unbound_zones.valid_tls_servers(["9.9.9.9#DNS.quad9.net", "9.9.9.9", "1.1.1.1#one.one"])
    assert servers == ["9.9.9.9#dns.quad9.net", "1.1.1.1#one.one"]
    assert [e["field"] for e in errors] == ["forward_tls_servers.1"]
    assert unbound_zones.valid_tls_servers([]) == ([], [])


def test_forward_tls_lines():
    assert unbound_zones.forward_tls_lines(["9.9.9.9#dns.quad9.net", "1.1.1.1#cloudflare-dns.com"]) == [
        "forward-zone:",
        '    name: "."',
        "    forward-tls-upstream: yes",
        "    forward-addr: 9.9.9.9@853#dns.quad9.net",
        "    forward-addr: 1.1.1.1@853#cloudflare-dns.com",
    ]


@pytest.mark.parametrize("server", ['9.9.9.9#a"b.example', "9.9.9.9#a\\b.example",
                                    "9.9.9.9#a.example\nserver:", '9.9.9.9"#a.example'])
def test_forward_tls_lines_refuses_unsafe_characters(server):
    with pytest.raises(ValueError):
        unbound_zones.forward_tls_lines([server])
