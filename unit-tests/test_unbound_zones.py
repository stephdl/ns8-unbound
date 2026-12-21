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


def state(domains=(), records=(), forwards=()):
    return {"domains": list(domains), "records": list(records), "forwards": list(forwards)}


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

FIXTURES = [
    state(),
    HOME,
    state([domain("lan.example", "open")], [record("pc.other.example", "AAAA", "2001:db8::1")]),
    state([], [record("alias.example", "CNAME", "a.example"), record("a.example", "A", "192.0.2.7")]),
    state([domain("home.arpa")], forwards=[forward("ad.home.arpa", "192.168.1.10#5300"),
                                           forward("1.168.192.in-addr.arpa", "192.168.1.10", "192.168.1.11")]),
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
    assert clean == {"domains": [domain("home.arpa")], "records": [record("nas.home.arpa", "A", "192.168.1.10")],
                     "forwards": []}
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
        out = lines(unbound_zones.compile(state([domain("home.arpa", mode)],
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
