#
# Copyright (C) 2026 Nethesis S.r.l.
# SPDX-License-Identifier: GPL-3.0-or-later
#

# Helpers of the lookup, flush-cache, get-statistics actions and the certificate probe of get-health.
# The parsers are pure. The wrappers talk to Unbound through unbound_local._exec.

import re
import socket
import ssl
import subprocess
from datetime import datetime, timezone

import unbound_local
import unbound_zones

DRILL_TIMEOUT = 5
CONTROL_TIMEOUT = 10
CERT_TIMEOUT = 5
EXPIRY_WARNING_DAYS = 14
# DNSSEC bookkeeping records are not shown as answers
HIDDEN_TYPES = ("RRSIG", "NSEC", "NSEC3")


def parse_drill(text):
    """Return rcode, flags, answers and query_time_ms of a drill output. A missing part is None or empty."""
    rcode = None
    match = re.search(r"^;; ->>HEADER<<-.*\brcode: (\w+)", text, re.MULTILINE)
    if match:
        rcode = match.group(1)
    flags = []
    # The line looks like ";; flags: qr rd ra ad; QUERY: 1, ANSWER: 2"
    match = re.search(r"^;; flags:([^;]*);", text, re.MULTILINE)
    if match:
        flags = match.group(1).split()
    query_time = None
    match = re.search(r"^;; Query time: (\d+) msec", text, re.MULTILINE)
    if match:
        query_time = int(match.group(1))
    answers = []
    in_answer = False
    for line in text.splitlines():
        if line.startswith(";; ANSWER SECTION:"):
            in_answer = True
            continue
        if in_answer and (not line.strip() or line.startswith(";;")):
            in_answer = False
            continue
        if not in_answer:
            continue
        # A row looks like "iana.org.	3600	IN	A	192.0.43.8"
        parts = line.split(None, 4)
        if len(parts) < 5 or not parts[1].isdigit() or parts[2] != "IN":
            continue
        if parts[3] in HIDDEN_TYPES:
            continue
        answers.append({"name": parts[0].rstrip(".").lower(), "ttl": int(parts[1]), "type": parts[3], "value": parts[4].strip()})
    return {"rcode": rcode, "flags": flags, "answers": answers, "query_time_ms": query_time}


def parse_stats(text):
    """Return the counters of unbound-control stats_noreset and the cache hit rate, null when unknown."""
    values = {}
    for line in text.splitlines():
        key, sep, value = line.partition("=")
        if sep:
            values[key.strip()] = value.strip()

    def number(key):
        try:
            return int(float(values[key]))
        except (KeyError, ValueError):
            return None

    hits = number("total.num.cachehits")
    misses = number("total.num.cachemiss")
    rate = None
    if hits is not None and misses is not None and hits + misses > 0:
        rate = hits / (hits + misses)
    return {
        "queries": number("total.num.queries"),
        "cache_hits": hits,
        "cache_misses": misses,
        "hit_rate": rate,
        "rate_limited": number("total.num.queries_ip_ratelimited"),
    }


def dnssec_state(flags, rcode, unchecked_rcode):
    """secure with the ad flag. A SERVFAIL that goes away with checking disabled is bogus, one that
    stays is unknown (upstream down, port 53 blocked). Any other answer is insecure.
    unchecked_rcode is the rcode of the query with CD set, None when it was not made or failed."""
    if "ad" in flags:
        return "secure"
    if rcode == "SERVFAIL":
        return "bogus" if unchecked_rcode in ("NOERROR", "NXDOMAIN") else "unknown"
    return "insecure"


def issuer_org(issuer):
    """Return the O value of an openssl issuer line, empty when there is none."""
    match = re.search(r"(?:^|[,/])\s*O\s*=\s*([^,/]+)", issuer)
    return match.group(1).strip() if match else ""


def certificate_verdict(issuer, not_after, verified, now):
    """lets_encrypt is true only for a verified chain and host name from a Let's Encrypt issuer.
    not_after and now are aware datetimes."""
    days_left = (not_after - now).total_seconds() // 86400
    days_left = int(days_left)
    return {
        "lets_encrypt": bool(verified) and issuer_org(issuer) == "Let's Encrypt",
        "days_left": days_left,
        "expires_soon": days_left < EXPIRY_WARNING_DAYS,
    }


def parse_x509(text):
    """Return (issuer, not_after) of `openssl x509 -noout -issuer -enddate`, None for a part not found."""
    issuer = not_after = None
    for line in text.splitlines():
        if line.startswith("issuer="):
            issuer = line[len("issuer="):].strip()
        elif line.startswith("notAfter="):
            stamp = ssl.cert_time_to_seconds(line[len("notAfter="):].strip())
            not_after = datetime.fromtimestamp(stamp, tz=timezone.utc)
    return issuer, not_after


def drill(name, rtype, extra=()):
    """Run drill inside unbound-server against 127.0.0.1. Return (exit code, stdout, stderr)."""
    # Options go before @server, or drill takes them as a name
    return unbound_local._exec("timeout", str(DRILL_TIMEOUT), "drill", "-D", *extra, name, rtype, "@127.0.0.1",
                               timeout=DRILL_TIMEOUT + 5)


def _control_ok(out):
    """flush_zone answers "ok removed N rrsets, N messages and N key entries", not a bare ok."""
    lines = out.splitlines()
    return bool(lines) and lines[-1].strip().split(" ")[0] == "ok"


def flush(name=None):
    """Flush one name, or everything with name None. Return (ok, message)."""
    if name:
        # flush skips TXT and CAA, which the lookup offers
        commands = [["flush", name], ["flush_type", name, "TXT"], ["flush_type", name, "CAA"]]
    else:
        commands = [["flush_zone", "."]]
    for command in commands:
        code, out, err = unbound_local._exec("unbound-control", *command, timeout=CONTROL_TIMEOUT)
        if code != 0 or not _control_ok(out):
            return False, "\n".join(text for text in (out, err) if text)
    return True, ""


def stats():
    """Return (ok, text) of unbound-control stats_noreset."""
    code, out, err = unbound_local._exec("unbound-control", "stats_noreset", timeout=CONTROL_TIMEOUT)
    return code == 0, out if code == 0 else err


def _tls_connect(address, port, sni, verify):
    context = ssl.create_default_context()
    if not verify:
        context.check_hostname = False
        context.verify_mode = ssl.CERT_NONE
    with socket.create_connection((address, port), timeout=CERT_TIMEOUT) as sock:
        with context.wrap_socket(sock, server_hostname=sni) as tls:
            return tls.getpeercert(binary_form=True)


_PEM_CERT = re.compile(r"-----BEGIN CERTIFICATE-----[A-Za-z0-9+/=\s]+?-----END CERTIFICATE-----")


def pem_certificates(text):
    """Return only the PEM certificates of a CA bundle: ssl refuses cadata with a non-ASCII comment."""
    return "\n".join(_PEM_CERT.findall(text))


def probe_tls_upstream(address, name, cadata):
    """Open a TLS connection to a forward over TLS upstream and check its certificate against
    cadata, the PEM bundle Unbound uses. Return ok, unreachable or certificate_invalid."""
    try:
        context = ssl.create_default_context(cadata=cadata)
        with socket.create_connection((address, unbound_zones.TLS_PORT), timeout=CERT_TIMEOUT) as sock:
            with context.wrap_socket(sock, server_hostname=name):
                return "ok"
    except ssl.SSLCertVerificationError:
        return "certificate_invalid"
    except (ssl.SSLError, OSError, ValueError):
        return "unreachable"


def probe_certificate(address, port, sni, now=None):
    """Read the certificate served on address:port with SNI sni. Return issuer, not_after (ISO 8601),
    days_left, lets_encrypt and expires_soon. Raise on a connection or parse failure."""
    now = now or datetime.now(timezone.utc)
    der = _tls_connect(address, port, sni, False)
    pem = ssl.DER_cert_to_PEM_cert(der)
    proc = subprocess.run(["openssl", "x509", "-noout", "-issuer", "-enddate"], input=pem,
                          capture_output=True, text=True, timeout=CERT_TIMEOUT)
    if proc.returncode != 0:
        raise RuntimeError(f"openssl x509 failed: {proc.stderr.strip()}")
    issuer, not_after = parse_x509(proc.stdout)
    if issuer is None or not_after is None:
        raise RuntimeError("openssl x509 gave no issuer or expiry")
    try:
        _tls_connect(address, port, sni, True)
        verified = True
    except (ssl.SSLError, OSError):
        verified = False
    result = certificate_verdict(issuer, not_after, verified, now)
    result["issuer"] = issuer
    result["not_after"] = not_after.strftime("%Y-%m-%dT%H:%M:%SZ")
    return result
