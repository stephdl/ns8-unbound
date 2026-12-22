#
# Copyright (C) 2026 Nethesis S.r.l.
# SPDX-License-Identifier: GPL-3.0-or-later
#

from datetime import datetime, timedelta, timezone

import unbound_tools

SECURE = """;; ->>HEADER<<- opcode: QUERY, rcode: NOERROR, id: 4242
;; flags: qr rd ra ad ; QUERY: 1, ANSWER: 2, AUTHORITY: 0, ADDITIONAL: 0
;; QUESTION SECTION:
;; iana.org.\tIN\tA

;; ANSWER SECTION:
iana.org.\t3600\tIN\tA\t192.0.43.8
iana.org.\t3600\tIN\tRRSIG\tA 13 2 3600 20270101000000 20261201000000 1234 iana.org. abcd==

;; AUTHORITY SECTION:

;; ADDITIONAL SECTION:

;; Query time: 12 msec
;; SERVER: 127.0.0.1
;; WHEN: Tue Dec 22 10:00:00 2026
;; MSG SIZE  rcvd: 200
"""

SERVFAIL = """;; ->>HEADER<<- opcode: QUERY, rcode: SERVFAIL, id: 1
;; flags: qr rd ra ; QUERY: 1, ANSWER: 0, AUTHORITY: 0, ADDITIONAL: 0
;; QUESTION SECTION:
;; dnssec-failed.org.\tIN\tA

;; ANSWER SECTION:

;; Query time: 41 msec
"""

NXDOMAIN = """;; ->>HEADER<<- opcode: QUERY, rcode: NXDOMAIN, id: 2
;; flags: qr rd ra ; QUERY: 1, ANSWER: 0, AUTHORITY: 1, ADDITIONAL: 0
;; QUESTION SECTION:
;; nope.example.org.\tIN\tA

;; ANSWER SECTION:

;; AUTHORITY SECTION:
example.org.\t300\tIN\tSOA\tns.example.org. host.example.org. 1 2 3 4 5

;; Query time: 0 msec
"""

NO_ANSWER = """;; ->>HEADER<<- opcode: QUERY, rcode: NOERROR, id: 3
;; flags: qr rd ra ; QUERY: 1, ANSWER: 0, AUTHORITY: 0, ADDITIONAL: 0
;; QUESTION SECTION:
;; nas.home.arpa.\tIN\tAAAA

;; Query time: 1 msec
"""


def test_parse_drill_secure():
    parsed = unbound_tools.parse_drill(SECURE)
    assert parsed["rcode"] == "NOERROR"
    assert "ad" in parsed["flags"]
    assert parsed["query_time_ms"] == 12
    # The RRSIG row is hidden
    assert parsed["answers"] == [{"name": "iana.org", "ttl": 3600, "type": "A", "value": "192.0.43.8"}]


def test_parse_drill_servfail():
    parsed = unbound_tools.parse_drill(SERVFAIL)
    assert parsed["rcode"] == "SERVFAIL"
    assert "ad" not in parsed["flags"]
    assert parsed["answers"] == []
    assert parsed["query_time_ms"] == 41


def test_parse_drill_nxdomain_leaves_the_authority_section_out():
    parsed = unbound_tools.parse_drill(NXDOMAIN)
    assert parsed["rcode"] == "NXDOMAIN"
    assert parsed["answers"] == []
    assert parsed["query_time_ms"] == 0


def test_parse_drill_empty_answer_and_garbage():
    parsed = unbound_tools.parse_drill(NO_ANSWER)
    assert parsed["rcode"] == "NOERROR" and parsed["answers"] == []
    parsed = unbound_tools.parse_drill("")
    assert parsed == {"rcode": None, "flags": [], "answers": [], "query_time_ms": None}


def test_parse_drill_keeps_a_txt_value_whole():
    text = SECURE.replace("iana.org.\t3600\tIN\tA\t192.0.43.8", 'iana.org.\t60\tIN\tTXT\t"v=spf1 -all" "more"')
    assert unbound_tools.parse_drill(text)["answers"][0]["value"] == '"v=spf1 -all" "more"'


STATS = """thread0.num.queries=10
total.num.queries=100
total.num.queries_ip_ratelimited=3
total.num.cachehits=60
total.num.cachemiss=40
total.num.prefetch=0
"""


def test_parse_stats_hit_rate():
    assert unbound_tools.parse_stats(STATS) == {
        "queries": 100, "cache_hits": 60, "cache_misses": 40, "hit_rate": 0.6, "rate_limited": 3}


def test_parse_stats_zero_division_and_missing_keys():
    zero = "total.num.queries=0\ntotal.num.cachehits=0\ntotal.num.cachemiss=0\ntotal.num.queries_ip_ratelimited=0\n"
    parsed = unbound_tools.parse_stats(zero)
    assert parsed["hit_rate"] is None and parsed["queries"] == 0
    parsed = unbound_tools.parse_stats("")
    assert parsed == {"queries": None, "cache_hits": None, "cache_misses": None, "hit_rate": None, "rate_limited": None}


NOW = datetime(2026, 12, 22, 12, 0, 0, tzinfo=timezone.utc)
LE_ISSUER = "C = US, O = Let's Encrypt, CN = R11"


def test_verdict_lets_encrypt_valid():
    verdict = unbound_tools.certificate_verdict(LE_ISSUER, NOW + timedelta(days=60), True, NOW)
    assert verdict == {"lets_encrypt": True, "days_left": 60, "expires_soon": False}


def test_verdict_old_style_issuer_line():
    assert unbound_tools.certificate_verdict("/C=US/O=Let's Encrypt/CN=R3", NOW + timedelta(days=30), True, NOW)["lets_encrypt"]


def test_verdict_self_signed_and_traefik_default():
    for issuer in ("CN = dot.unbound.test", "CN = TRAEFIK DEFAULT CERT", "O = Traefik, CN = TRAEFIK DEFAULT CERT"):
        verdict = unbound_tools.certificate_verdict(issuer, NOW + timedelta(days=60), False, NOW)
        assert verdict["lets_encrypt"] is False, issuer


def test_verdict_lets_encrypt_issuer_without_a_verified_chain_is_refused():
    # A missing intermediate, or a wrong host name
    assert unbound_tools.certificate_verdict(LE_ISSUER, NOW + timedelta(days=60), False, NOW)["lets_encrypt"] is False


def test_verdict_other_issuer_with_a_verified_chain_is_not_lets_encrypt():
    assert unbound_tools.certificate_verdict("O = Example CA, CN = X", NOW + timedelta(days=60), True, NOW)["lets_encrypt"] is False


def test_verdict_expiry_limit_is_14_days():
    near = unbound_tools.certificate_verdict(LE_ISSUER, NOW + timedelta(days=13, hours=12), True, NOW)
    assert near["days_left"] == 13 and near["expires_soon"] is True
    far = unbound_tools.certificate_verdict(LE_ISSUER, NOW + timedelta(days=14, hours=1), True, NOW)
    assert far["days_left"] == 14 and far["expires_soon"] is False
    expired = unbound_tools.certificate_verdict(LE_ISSUER, NOW - timedelta(hours=1), True, NOW)
    assert expired["days_left"] == -1 and expired["expires_soon"] is True


def test_parse_x509():
    issuer, not_after = unbound_tools.parse_x509(
        "issuer=C = US, O = Let's Encrypt, CN = R11\nnotAfter=Feb  1 10:00:00 2027 GMT\n")
    assert issuer == LE_ISSUER
    assert not_after == datetime(2027, 2, 1, 10, 0, 0, tzinfo=timezone.utc)
    assert unbound_tools.parse_x509("") == (None, None)


def test_dnssec_state():
    assert unbound_tools.dnssec_state(["qr", "ad"], "NOERROR", None) == "secure"
    # dnssec-failed.org: SERVFAIL that goes away with CD set
    assert unbound_tools.dnssec_state(["qr", "rd", "ra"], "SERVFAIL", "NOERROR") == "bogus"
    assert unbound_tools.dnssec_state(["qr", "rd", "ra"], "SERVFAIL", "NXDOMAIN") == "bogus"
    # Upstream down or port 53 blocked: SERVFAIL stays, or the second query failed
    assert unbound_tools.dnssec_state(["qr", "rd", "ra"], "SERVFAIL", "SERVFAIL") == "unknown"
    assert unbound_tools.dnssec_state(["qr", "rd", "ra"], "SERVFAIL", None) == "unknown"
    assert unbound_tools.dnssec_state(["qr", "rd", "ra"], "NOERROR", None) == "insecure"
    assert unbound_tools.dnssec_state(["qr", "rd", "ra"], "NXDOMAIN", None) == "insecure"


def test_control_ok_accepts_a_reply_starting_with_ok():
    assert unbound_tools._control_ok("ok")
    assert unbound_tools._control_ok("ok removed 4 rrsets, 2 messages and 1 key entries")
    assert not unbound_tools._control_ok("error: bad name")
    assert not unbound_tools._control_ok("")


def test_flush_runs_the_type_flushes_of_a_name(monkeypatch):
    calls = []

    def fake_exec(*args, timeout=None):
        calls.append(args[1:])
        return 0, "ok", ""

    monkeypatch.setattr(unbound_tools.unbound_local, "_exec", fake_exec)
    assert unbound_tools.flush("example.com") == (True, "")
    assert calls == [("flush", "example.com"), ("flush_type", "example.com", "TXT"),
                     ("flush_type", "example.com", "CAA")]
    calls.clear()
    monkeypatch.setattr(unbound_tools.unbound_local, "_exec", lambda *a, timeout=None: (0, "ok removed 1 rrsets, 0 messages and 0 key entries", ""))
    assert unbound_tools.flush() == (True, "")


def test_flush_fails_on_a_refusal(monkeypatch):
    monkeypatch.setattr(unbound_tools.unbound_local, "_exec", lambda *a, timeout=None: (1, "", "error"))
    assert unbound_tools.flush("example.com") == (False, "error")


class _FakeSocket:
    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False


class _FakeContext:
    def __init__(self, error=None):
        self.error = error
        self.sni = None

    def wrap_socket(self, sock, server_hostname):
        self.sni = server_hostname
        if self.error:
            raise self.error
        return _FakeSocket()


def _probe(monkeypatch, connect_error=None, wrap_error=None):
    import socket
    import ssl
    calls = {}
    context = _FakeContext(wrap_error)

    def create_connection(address, timeout):
        calls["address"] = address
        if connect_error:
            raise connect_error
        return _FakeSocket()

    def create_default_context(cadata=None):
        calls["cadata"] = cadata
        return context

    monkeypatch.setattr(socket, "create_connection", create_connection)
    monkeypatch.setattr(ssl, "create_default_context", create_default_context)
    status = unbound_tools.probe_tls_upstream("9.9.9.9", "dns.quad9.net", "PEM")
    return status, calls, context


def test_probe_tls_upstream_ok(monkeypatch):
    status, calls, context = _probe(monkeypatch)
    assert status == "ok"
    assert calls == {"address": ("9.9.9.9", 853), "cadata": "PEM"}
    assert context.sni == "dns.quad9.net"


def test_probe_tls_upstream_certificate_invalid(monkeypatch):
    import ssl
    status, _, _ = _probe(monkeypatch, wrap_error=ssl.SSLCertVerificationError("hostname mismatch"))
    assert status == "certificate_invalid"


def test_probe_tls_upstream_unreachable(monkeypatch):
    import ssl
    assert _probe(monkeypatch, connect_error=TimeoutError("timed out"))[0] == "unreachable"
    assert _probe(monkeypatch, connect_error=ConnectionRefusedError())[0] == "unreachable"
    assert _probe(monkeypatch, wrap_error=ssl.SSLError("handshake failure"))[0] == "unreachable"


def test_pem_certificates_drops_the_comments():
    pem = "-----BEGIN CERTIFICATE-----\nMIIB\nAQ==\n-----END CERTIFICATE-----"
    text = f"# Certificat racine, Autorité\n{pem}\n\n# Zweite\n{pem}\n"
    assert unbound_tools.pem_certificates(text) == f"{pem}\n{pem}"
    assert unbound_tools.pem_certificates("garbage") == ""
