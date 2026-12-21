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


def main_address():
    """Return the source address of the default IPv4 route, None when there is none."""
    try:
        proc = subprocess.run(["ip", "-j", "-4", "route", "get", "192.0.2.1"],
                              stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, check=True)
        return json.loads(proc.stdout)[0].get("prefsrc")
    except (OSError, subprocess.CalledProcessError, ValueError, IndexError, AttributeError):
        return None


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


def port_state(address, port, own):
    """Return free, in_use or in_use_by_module for address:port, on TCP and UDP.
    Only EADDRINUSE means busy, any other bind error is raised."""
    busy = _is_bound(address, port, socket.SOCK_STREAM) or _is_bound(address, port, socket.SOCK_DGRAM)
    if not busy:
        return FREE
    return IN_USE_BY_MODULE if own else IN_USE


def publish_args(address, port):
    """Return the podman --publish arguments of address:port on UDP and TCP."""
    host = f"[{address}]" if ipaddress.ip_address(address).version == 6 else address
    return f"-p {host}:{port}:{port}/udp -p {host}:{port}:{port}/tcp"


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
    return "\n".join(lines) + "\n"


def restored_enabled(saved):
    """Return True when a restored or cloned instance can listen again on its
    saved address: the address is on this node and port 53 is free there."""
    listen_ip = saved.get("LISTEN_IP", "")
    return (saved.get("ENABLED") == "True"
            and listen_ip in [item["address"] for item in node_addresses(4)]
            and port_state(listen_ip, 53, False) == FREE)
