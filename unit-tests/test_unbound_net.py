#
# Copyright (C) 2026 Nethesis S.r.l.
# SPDX-License-Identifier: GPL-3.0-or-later
#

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
