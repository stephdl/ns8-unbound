#
# Copyright (C) 2026 Nethesis S.r.l.
# SPDX-License-Identifier: GPL-3.0-or-later
#

import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "imageroot", "pypkg"))

try:
    import agent  # noqa: F401
except ImportError:
    # The NS8 agent package exists only on a node: a fake with the one function the tests reach
    import types

    def _read_envfile(file_path):
        env = {}
        with open(file_path) as fp:
            for line in fp.read().splitlines():
                if line and not line.startswith("#") and "=" in line:
                    key, value = line.split("=", 1)
                    env[key] = value
        return env

    sys.modules["agent"] = types.SimpleNamespace(read_envfile=_read_envfile)



import pytest


@pytest.fixture(autouse=True)
def no_pod_addresses(monkeypatch):
    # The tests must not read the network of the machine that runs them
    import unbound_net
    monkeypatch.setattr(unbound_net, "pod_addresses", lambda: [])
