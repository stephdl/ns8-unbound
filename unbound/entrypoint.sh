#!/bin/sh

#
# Copyright (C) 2026 Nethesis S.r.l.
# SPDX-License-Identifier: GPL-3.0-or-later
#

anchor=/var/lib/unbound/root.key

mkdir -p /var/lib/unbound
if [ ! -s "${anchor}" ]; then
    cp /usr/share/dnssec-root/trusted-key.key "${anchor}"
fi
chown -R unbound:unbound /var/lib/unbound

# Exit 1 means the anchor was updated. A failure can exit 0 and is printed only with -v.
# Without Internet the stored anchor is used and the start goes on.
output=$(timeout 20 unbound-anchor -v -a "${anchor}" 2>&1)
status=$?
if [ "${status}" -gt 1 ] || printf '%s' "${output}" | grep -qiE 'fail|error'; then
    [ -n "${output}" ] && printf '%s\n' "${output}" >&2
    echo "WARNING: trust anchor refresh failed, Unbound keeps the stored anchor" >&2
fi
chown unbound:unbound "${anchor}"

# A failure leaves an empty dot.conf: Unbound starts without DoT
install-tls || echo "WARNING: install-tls failed, DoT is off until the next start" >&2

exec unbound -d -c /etc/unbound/unbound.conf
