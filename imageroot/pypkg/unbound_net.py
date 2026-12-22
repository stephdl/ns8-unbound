#
# Copyright (C) 2026 Nethesis S.r.l.
# SPDX-License-Identifier: GPL-3.0-or-later
#

# Shared network logic of the module. Every function takes the address as a
# parameter and works for both IPv4 and IPv6.

import errno
import ipaddress
import json
import socket
import subprocess

PRIVATE_SOURCES = [
    "10.0.0.0/8",
    "172.16.0.0/12",
    "192.168.0.0/16",
    "100.64.0.0/10",
    "fc00::/7",
    "fe80::/10",
]

# Podman 5.3+ gives pasta this --map-guest-addr, and queries from the node itself arrive from it
PASTA_HOST_SOURCE = "169.254.1.2"

# Unbound serves DoH without TLS here, Traefik holds the certificate
DOH_PORT = 5380
DOH_PATH = "/dns-query"

FREE = "free"
IN_USE = "in_use"
IN_USE_BY_MODULE = "in_use_by_module"


def node_addresses(version=None):
    """Return the global scope addresses of the node as [{address, interface}].
    With version 4 or 6, return only the addresses of that family."""
    proc = subprocess.run(["ip", "-j", "addr", "show", "scope", "global"],
                          stdout=subprocess.PIPE, text=True, check=True)
    addresses = []
    for link in json.loads(proc.stdout or "[]"):
        for info in link.get("addr_info", []):
            address = info.get("local")
            if not address:
                continue
            if version and ipaddress.ip_address(address).version != version:
                continue
            addresses.append({"address": address, "interface": link.get("ifname", "")})
    return addresses


def default_interface_addresses(route, links):
    """Return the IPv4 addresses of the interface that carries the default route.
    route and links are the parsed output of ip -j -4 route get and ip -j -4 addr show."""
    device = route[0].get("dev") if route else None
    return [info["local"] for link in links if device and link.get("ifname") == device
            for info in link.get("addr_info", []) if info.get("local")]


def own_forward_targets(pod_addresses, listen_ip):
    """Return the (address, port) pairs a forward must not use, a port None meaning every port.
    Pasta copies every address of the default route interface into the pod, so a query to one of
    them never leaves it. LISTEN_IP:53 comes back in through the published port."""
    own = [(address, None) for address in pod_addresses]
    if listen_ip:
        own.append((listen_ip, 53))
    return own


def pod_addresses():
    """Return the IPv4 addresses that pasta copies into the pod, empty when they cannot be read."""
    try:
        route = subprocess.run(["ip", "-j", "-4", "route", "get", "192.0.2.1"],
                               stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, check=True)
        links = subprocess.run(["ip", "-j", "-4", "addr", "show"],
                               stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, check=True)
        return default_interface_addresses(json.loads(route.stdout), json.loads(links.stdout))
    except (OSError, subprocess.CalledProcessError, ValueError, AttributeError, TypeError, KeyError):
        return []


def family_of(address):
    return socket.AF_INET6 if ipaddress.ip_address(address).version == 6 else socket.AF_INET


def _is_bound(address, port, sock_type):
    with socket.socket(family_of(address), sock_type) as sock:
        if sock_type == socket.SOCK_STREAM:
            # A TIME_WAIT socket must not read as busy. A listener still fails the bind.
            sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        try:
            sock.bind((address, port))
        except OSError as ex:
            if ex.errno == errno.EADDRINUSE:
                return True
            raise
    return False


def is_module_service_active():
    proc = subprocess.run(["systemctl", "--user", "is-active", "--quiet", "unbound.service"])
    return proc.returncode == 0


def owned_by_module(address, env):
    """True when the module is enabled on this address and its pod runs."""
    return (env.get("ENABLED") == "True"
            and env.get("LISTEN_IP") == address
            and is_module_service_active())


def owned_by_module_dot(address, env):
    """True when the module serves DoT on this address and its pod runs."""
    return env.get("DOT_ENABLED") == "True" and owned_by_module(address, env)


def port_state(address, port, own, tcp_only=False):
    """Return free, in_use or in_use_by_module for address:port, on TCP and UDP or on TCP only.
    Only EADDRINUSE means busy, any other bind error is raised."""
    busy = _is_bound(address, port, socket.SOCK_STREAM)
    if not busy and not tcp_only:
        busy = _is_bound(address, port, socket.SOCK_DGRAM)
    if not busy:
        return FREE
    return IN_USE_BY_MODULE if own else IN_USE


def publish_args(address, port, tcp_only=False):
    """Return the podman --publish arguments of address:port on UDP and TCP, or on TCP only."""
    host = f"[{address}]" if ipaddress.ip_address(address).version == 6 else address
    tcp = f"-p {host}:{port}:{port}/tcp"
    return tcp if tcp_only else f"-p {host}:{port}:{port}/udp {tcp}"


def tls_settings(request, env):
    """Return (host, lets_encrypt, dot_enabled) of a configure-module request.
    A missing field keeps the saved value. Let's Encrypt turned off without
    dot_enabled turns DoT off."""
    host = request.get("host", env.get("TRAEFIK_HOST", ""))
    lets_encrypt = request.get("lets_encrypt", env.get("TRAEFIK_LETS_ENCRYPT") == "True")
    if "dot_enabled" in request:
        dot_enabled = request["dot_enabled"]
    elif request.get("lets_encrypt") is False:
        dot_enabled = False
    else:
        dot_enabled = env.get("DOT_ENABLED") == "True"
    return host, lets_encrypt, dot_enabled


def doh_setting(request, env):
    """Return doh_enabled of a configure-module request, with the rule of
    dot_enabled in tls_settings."""
    if "doh_enabled" in request:
        return request["doh_enabled"]
    if request.get("lets_encrypt") is False:
        return False
    return env.get("DOH_ENABLED") == "True"


def host_used_by_other_route(routes, host, module_id):
    """Return True when a Traefik route of list-routes with expand_list,
    other than the one of module_id, serves host."""
    return any(route.get("instance") != module_id and (route.get("host") or "").lower() == host.lower()
               for route in routes)


def doh_conf(enabled):
    """Return the text of unbound.d/doh.conf, without settings while DoH is off."""
    lines = ["# Written by configure-module, do not edit"]
    if enabled:
        # Pasta delivers the 127.0.0.1 publish to the pod eth0 address, from a node
        # address, so a loopback bind gets nothing. The pod publishes this port on
        # the node loopback only, so the interface allows every client, and port 53
        # keeps the access-control of network.conf.
        lines += [
            "server:",
            f"    interface: 0.0.0.0@{DOH_PORT}",
            f"    interface-action: 0.0.0.0@{DOH_PORT} allow",
            f"    https-port: {DOH_PORT}",
            "    http-notls-downstream: yes",
            f'    http-endpoint: "{DOH_PATH}"',
        ]
    return "\n".join(lines) + "\n"


def network_conf(any_network):
    """Return the text of unbound.d/network.conf."""
    lines = ["# Written by configure-module, do not edit", "server:"]
    if any_network:
        lines += [
            "    access-control: 0.0.0.0/0 allow",
            "    access-control: ::/0 allow",
            "    ip-ratelimit: 1000",
        ]
    else:
        lines += [f"    access-control: {source} allow" for source in PRIVATE_SOURCES]
        lines.append(f"    access-control: {PASTA_HOST_SOURCE}/32 allow")
    return "\n".join(lines) + "\n"


def restored_enabled(saved):
    """Return True when a restored or cloned instance can listen again on its
    saved address: the address is on this node and port 53 is free there."""
    listen_ip = saved.get("LISTEN_IP", "")
    return (saved.get("ENABLED") == "True"
            and listen_ip in [item["address"] for item in node_addresses(4)]
            and port_state(listen_ip, 53, False) == FREE)
