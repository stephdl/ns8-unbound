#
# Copyright (C) 2026 Nethesis S.r.l.
# SPDX-License-Identifier: GPL-3.0-or-later
#

import os
import shutil
import subprocess

import pytest

CONF = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "unbound", "unbound.conf")


def _effective_value(tmp_path, option):
    """Return what Unbound reads, skip without it unless the CI requires it."""
    if shutil.which("unbound-checkconf") is None:
        if os.environ.get("UNBOUND_REQUIRED") == "1":
            pytest.fail("unbound-checkconf is missing")
        pytest.skip("unbound-checkconf is missing")
    # The included folders exist only in the container, and the module sets none of these options there
    with open(CONF) as source:
        lines = [line for line in source if not line.startswith("include:")]
    conf = tmp_path / "unbound.conf"
    conf.write_text("".join(lines))
    result = subprocess.run(["unbound-checkconf", "-o", option, str(conf)], capture_output=True, text=True)
    assert result.returncode == 0, result.stderr
    return result.stdout.strip()


# Three values are Unbound defaults: a version bump must not change them unnoticed
@pytest.mark.parametrize("option,value", [
    ("serve-expired", "yes"),
    ("serve-expired-ttl", "86400"),
    ("serve-expired-client-timeout", "1800"),
    ("serve-expired-reply-ttl", "30"),
])
def test_serve_expired(tmp_path, option, value):
    assert _effective_value(tmp_path, option) == value
