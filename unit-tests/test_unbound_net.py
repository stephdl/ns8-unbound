#
# Copyright (C) 2026 Nethesis S.r.l.
# SPDX-License-Identifier: GPL-3.0-or-later
#

import os
import shutil
import subprocess

import pytest

import unbound_net
import unbound_zones

# The node of the criterion 5 test: eth0 holds the default route and a secondary address
ROUTE = [{"dst": "192.0.2.1", "gateway": "64.227.112.1", "dev": "eth0", "prefsrc": "64.227.126.83"}]
LINKS = [
    {"ifname": "lo", "addr_info": [{"family": "inet", "local": "127.0.0.1"}]},
    {"ifname": "eth0", "addr_info": [{"family": "inet", "local": "64.227.126.83"},
                                     {"family": "inet", "local": "10.19.0.9"}]},
    {"ifname": "eth1", "addr_info": [{"family": "inet", "local": "10.135.0.3"}]},
]


def test_default_interface_addresses():
    assert unbound_net.default_interface_addresses(ROUTE, LINKS) == ["64.227.126.83", "10.19.0.9"]


def test_default_interface_addresses_without_route():
    assert unbound_net.default_interface_addresses([], LINKS) == []
    assert unbound_net.default_interface_addresses([{"dst": "192.0.2.1"}], LINKS) == []


def test_own_forward_targets():
    pod = unbound_net.default_interface_addresses(ROUTE, LINKS)
    assert unbound_net.own_forward_targets(pod, "10.135.0.3") == [
        ("64.227.126.83", None), ("10.19.0.9", None), ("10.135.0.3", 53)]
    assert unbound_net.own_forward_targets(pod, "") == [("64.227.126.83", None), ("10.19.0.9", None)]


def test_forward_to_pod_addresses_refused():
    own = unbound_net.own_forward_targets(unbound_net.default_interface_addresses(ROUTE, LINKS), "10.135.0.3")

    def check(server):
        return [e["error"] for e in unbound_zones.validate_forwards(
            [{"domain": "ad.example.org", "servers": [server]}], [], own)]

    for server in ["64.227.126.83", "64.227.126.83#5300", "10.19.0.9", "10.19.0.9#53", "10.19.0.9#5300",
                   "10.135.0.3", "10.135.0.3#53"]:
        assert check(server) == ["own_address_refused"], server
    # Another interface reaches the target, outside the listen port
    assert check("10.135.0.3#5300") == []


def test_doh_setting_kept_when_missing():
    assert unbound_net.doh_setting({}, {"DOH_ENABLED": "True"}) is True
    assert unbound_net.doh_setting({"lets_encrypt": True}, {"DOH_ENABLED": "True"}) is True
    assert unbound_net.doh_setting({}, {"DOH_ENABLED": "False"}) is False
    # An install made before DoH existed
    assert unbound_net.doh_setting({}, {}) is False


def test_doh_setting_explicit():
    assert unbound_net.doh_setting({"doh_enabled": True}, {}) is True
    assert unbound_net.doh_setting({"doh_enabled": False}, {"DOH_ENABLED": "True"}) is False
    # The field wins, so 05validate can refuse it
    assert unbound_net.doh_setting({"lets_encrypt": False, "doh_enabled": True}, {}) is True


def test_doh_setting_lets_encrypt_off_turns_doh_off():
    assert unbound_net.doh_setting({"lets_encrypt": False}, {"DOH_ENABLED": "True"}) is False


def test_doh_conf_off():
    conf = unbound_net.doh_conf(False)
    assert "server:" not in conf
    assert "interface" not in conf


def test_doh_conf_on():
    lines = [line.strip() for line in unbound_net.doh_conf(True).splitlines()]
    assert lines[1:] == [
        "server:",
        "interface: 0.0.0.0@5380",
        "interface-action: 0.0.0.0@5380 allow",
        "https-port: 5380",
        "http-notls-downstream: yes",
        'http-endpoint: "/dns-query"',
    ]
    assert not any(line.startswith("access-control") for line in lines)


def test_host_used_by_other_route():
    routes = [
        {"instance": "unbound1", "host": "dns.example.org", "path": "/dns-query"},
        {"instance": "nextcloud1", "host": "Cloud.Example.org"},
        {"instance": "api-path", "path": "/foo"},
    ]
    # The own DoH route does not count
    assert not unbound_net.host_used_by_other_route(routes, "dns.example.org", "unbound1")
    assert unbound_net.host_used_by_other_route(routes, "dns.example.org", "unbound2")
    assert unbound_net.host_used_by_other_route(routes, "cloud.example.org", "unbound1")
    assert not unbound_net.host_used_by_other_route(routes, "free.example.org", "unbound1")
    assert not unbound_net.host_used_by_other_route([], "dns.example.org", "unbound1")


def test_network_conf_private_allows_node_local():
    lines = unbound_net.network_conf(False).splitlines()
    allowed = [line.split()[1] for line in lines if line.strip().startswith("access-control:")]
    assert allowed.count("169.254.1.2/32") == 1
    assert [a for a in allowed if a not in unbound_net.PRIVATE_SOURCES] == ["169.254.1.2/32"]
    assert "    access-control: 169.254.1.2/32 allow" in lines


def test_network_conf_any_network_unchanged():
    conf = unbound_net.network_conf(True)
    assert "access-control: 0.0.0.0/0 allow" in conf
    assert "access-control: ::/0 allow" in conf
    assert "ip-ratelimit: 1000" in conf
    assert "169.254.1.2" not in conf


def test_private_sources_without_pasta_address():
    assert unbound_net.PASTA_HOST_SOURCE == "169.254.1.2"
    assert not any(source.startswith("169.254.") for source in unbound_net.PRIVATE_SOURCES)


def test_advanced_conf():
    header = "# Written by configure-module, do not edit\nserver:\n"
    assert unbound_net.advanced_conf(False, False) == header + "    log-queries: no\n    do-ip6: no\n"
    assert unbound_net.advanced_conf(True, False) == header + "    log-queries: yes\n    do-ip6: no\n"
    assert unbound_net.advanced_conf(False, True) == header + "    log-queries: no\n    do-ip6: yes\n"
    assert unbound_net.advanced_conf(True, True) == header + "    log-queries: yes\n    do-ip6: yes\n"


GLOBAL_ADDR = [{"ifname": "eth0", "addr_info": [{"family": "inet6", "local": "2001:db8::10", "scope": "global"}]}]
LINK_LOCAL_ADDR = [{"ifname": "eth0", "addr_info": [{"family": "inet6", "local": "fe80::1:2", "scope": "link"}]}]
DEFAULT_ROUTE = [{"dst": "default", "gateway": "fe80::1", "dev": "eth0"}]


def test_host_ipv6_ready():
    assert unbound_net.host_ipv6_ready(GLOBAL_ADDR, DEFAULT_ROUTE)
    assert not unbound_net.host_ipv6_ready(LINK_LOCAL_ADDR, [])
    assert not unbound_net.host_ipv6_ready(LINK_LOCAL_ADDR, DEFAULT_ROUTE)
    assert not unbound_net.host_ipv6_ready([], DEFAULT_ROUTE)
    assert not unbound_net.host_ipv6_ready(GLOBAL_ADDR, [])
    # An unreachable default on lo is no way out
    assert not unbound_net.host_ipv6_ready(GLOBAL_ADDR, [{"type": "unreachable", "dst": "default", "dev": "lo"}])


# Captured in a pasta container on a host without global IPv6: link-local only, default route via fe80::1
PASTA_IF_INET6 = """00000000000000000000000000000001 01 80 10 80       lo
fe80000000000000c8cc27fffe3aeacf 02 40 20 c2    ens18
"""
PASTA_ROUTE = """fe800000000000000000000000000000 40 00000000000000000000000000000000 00 00000000000000000000000000000000 00000100 00000001 00000000 00000001    ens18
00000000000000000000000000000000 00 00000000000000000000000000000000 00 fe800000000000000000000000000001 00000400 00000001 00000000 00000007    ens18
00000000000000000000000000000001 80 00000000000000000000000000000000 00 00000000000000000000000000000000 00000000 00000002 00000000 80200001       lo
ff000000000000000000000000000000 08 00000000000000000000000000000000 00 00000000000000000000000000000000 00000100 00000001 00000000 00000001    ens18
00000000000000000000000000000000 00 00000000000000000000000000000000 00 00000000000000000000000000000000 ffffffff 00000001 00000000 00200200       lo
"""
GLOBAL_IF_INET6 = PASTA_IF_INET6 + "20010db8000000000000000000000010 02 40 00 00    ens18\n"


def test_pod_ipv6_ready():
    assert not unbound_net.pod_ipv6_ready(PASTA_IF_INET6, PASTA_ROUTE)
    assert unbound_net.pod_ipv6_ready(GLOBAL_IF_INET6, PASTA_ROUTE)
    # Only the unreachable default on lo
    assert not unbound_net.pod_ipv6_ready(GLOBAL_IF_INET6, PASTA_ROUTE.splitlines()[4])
    assert not unbound_net.pod_ipv6_ready("", "")


BASE_ENV = {key: "x" for key in unbound_net.POD_KEYS}


def test_pod_keys_changed():
    assert not unbound_net.pod_keys_changed(BASE_ENV, dict(BASE_ENV))
    for key in ("LOG_QUERIES", "IPV6_RECURSION"):
        assert not unbound_net.pod_keys_changed({**BASE_ENV, key: "False"}, {**BASE_ENV, key: "True"}), key
    for key in ["ENABLED", "LISTEN_IP", "DNS_ANY_NETWORK", "TRAEFIK_HOST", "TRAEFIK_LETS_ENCRYPT",
                "DOT_ENABLED", "DOH_ENABLED", "AUTOFILL_ENABLED"]:
        assert unbound_net.pod_keys_changed(BASE_ENV, {**BASE_ENV, key: "y"}), key



def test_reload_is_enough():
    assert unbound_net.reload_is_enough(BASE_ENV, BASE_ENV, True, False, False)
    # Nothing changed in advanced.conf: a save restarts as before
    assert not unbound_net.reload_is_enough(BASE_ENV, BASE_ENV, False, False, False)
    assert not unbound_net.reload_is_enough(BASE_ENV, {**BASE_ENV, "LISTEN_IP": "y"}, True, False, False)
    # do-ip6 on with a pod that has IPv6 reloads, a pod started before the node got IPv6 restarts
    assert unbound_net.reload_is_enough(BASE_ENV, BASE_ENV, True, True, True)
    assert not unbound_net.reload_is_enough(BASE_ENV, BASE_ENV, True, True, False)

# Live tests: unbound-checkconf reads advanced.conf through the include of unbound.conf

def _checkconf_or_skip():
    if shutil.which("unbound-checkconf"):
        return
    if os.environ.get("UNBOUND_REQUIRED") == "1":
        pytest.fail("unbound-checkconf is missing")
    pytest.skip("unbound-checkconf is missing")


def _checkconf_option(tmp_path, option, files):
    confdir = tmp_path / "unbound.d"
    confdir.mkdir()
    for name, text in files.items():
        (confdir / name).write_text(text)
    path = tmp_path / "unbound.conf"
    path.write_text(f"""server:
    interface: 127.0.0.1@53
    do-ip6: no
    username: ""
    chroot: ""
    directory: "{tmp_path}"
    use-syslog: no
    logfile: ""
    module-config: "iterator"
include: "{confdir}/*.conf"
""")
    proc = subprocess.run(["unbound-checkconf", "-o", option, str(path)], stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, text=True)
    assert proc.returncode == 0, proc.stdout
    return proc.stdout.strip()


def test_checkconf_test_include_wins_over_advanced_conf(tmp_path):
    _checkconf_or_skip()
    files = {
        "advanced.conf": unbound_net.advanced_conf(False, False),
        "zz-test.conf": "server:\n\tlog-queries: yes\n",
    }
    assert _checkconf_option(tmp_path, "log-queries", files) == "yes"


def test_checkconf_advanced_conf_sets_do_ip6(tmp_path):
    _checkconf_or_skip()
    files = {"advanced.conf": unbound_net.advanced_conf(True, True)}
    assert _checkconf_option(tmp_path, "do-ip6", files) == "yes"


def test_advanced_conf_with_tls_servers():
    text = unbound_net.advanced_conf(False, False, ["9.9.9.9#dns.quad9.net"])
    assert text == ("# Written by configure-module, do not edit\nserver:\n"
                    "    log-queries: no\n    do-ip6: no\n"
                    'forward-zone:\n    name: "."\n    forward-tls-upstream: yes\n'
                    "    forward-addr: 9.9.9.9@853#dns.quad9.net\n")
    assert unbound_net.advanced_conf(False, False, []) == unbound_net.advanced_conf(False, False)


def test_reload_is_enough_needs_the_bundle_for_tls():
    servers = ["9.9.9.9#dns.quad9.net"]
    bundle = unbound_net.TLS_CERT_BUNDLE
    assert unbound_net.reload_is_enough(BASE_ENV, BASE_ENV, True, False, False, servers, bundle)
    # An image from before this change started without the bundle: a reload would fail every handshake
    assert not unbound_net.reload_is_enough(BASE_ENV, BASE_ENV, True, False, False, servers, "")
    assert not unbound_net.reload_is_enough(BASE_ENV, BASE_ENV, True, False, False, servers, None)
    # Turning the mode off needs no bundle
    assert unbound_net.reload_is_enough(BASE_ENV, BASE_ENV, True, False, False, [], "")
    assert unbound_net.reload_is_enough({**BASE_ENV, "FORWARD_TLS": "False"},
                                        {**BASE_ENV, "FORWARD_TLS": "True"}, True, False, False, servers, bundle)


def test_tls_own_targets(monkeypatch):
    monkeypatch.setattr(unbound_net, "pod_addresses", lambda: ["10.0.0.5"])
    assert unbound_net.tls_own_targets("192.168.1.10") == [
        ("10.0.0.5", None), ("192.168.1.10", 53), ("192.168.1.10", None)]
    assert unbound_net.tls_own_targets("") == [("10.0.0.5", None)]


def test_checkconf_advanced_conf_with_tls_servers(tmp_path):
    _checkconf_or_skip()
    files = {
        "advanced.conf": unbound_net.advanced_conf(False, False, ["9.9.9.9#dns.quad9.net"]),
        # A later file opens its own clause, so it does not land in the forward zone
        "network.conf": unbound_net.network_conf(False),
    }
    assert _checkconf_option(tmp_path, "do-ip6", files) == "no"
