#
# Copyright (C) 2026 Nethesis S.r.l.
# SPDX-License-Identifier: GPL-3.0-or-later
#

# Local names I/O: state/dns.json, unbound.d/local.conf and the live apply.

import contextlib
import fcntl
import json
import os
import subprocess
import sys
import time

import unbound_net
import unbound_zones

SERVICE = "unbound-server.service"
CONTAINER = "unbound-server"
# Each probe is bounded, so a hung exec cannot stretch the wait
CONTROL_PROBE_TIMEOUT = 5
# The entrypoint runs unbound-anchor for up to 20 s before Unbound starts
CONTROL_WAIT = 30


def _state_dir():
    return os.environ.get("AGENT_STATE_DIR", ".")


def dns_path():
    return os.path.join(_state_dir(), "dns.json")


def conf_path():
    return os.path.join(_state_dir(), "unbound.d", "local.conf")


def snapshot_path():
    return os.path.join(_state_dir(), "cluster-names.json")


def lock_path():
    return os.path.join(_state_dir(), "local-names.lock")


# The lists of dns.json, each one empty when missing
DNS_KEYS = ("domains", "records", "forwards", "cluster_exclusions", "node_overrides", "forward_tls_servers")


@contextlib.contextmanager
def lock():
    """Serialize the writers of dns.json, cluster-names.json and local.conf."""
    with open(lock_path(), "a") as fp:
        fcntl.flock(fp, fcntl.LOCK_EX)
        try:
            yield
        finally:
            fcntl.flock(fp, fcntl.LOCK_UN)


def read_snapshot():
    """Return the cluster snapshot, empty when cluster-names.json is missing or unreadable."""
    try:
        with open(snapshot_path()) as fp:
            data = json.load(fp)
    except FileNotFoundError:
        return {}
    except ValueError as ex:
        print(f"WARNING: cluster-names.json is malformed, no cluster name is used: {ex!r}", file=sys.stderr)
        return {}
    return data if isinstance(data, dict) else {}


def autofill_enabled():
    """Read the switch from state/environment: a timer or event process may have loaded its
    environment before a set-cluster-names that ran while it waited on the lock."""
    import agent
    try:
        env = agent.read_envfile(os.path.join(_state_dir(), "environment"))
    except FileNotFoundError:
        env = {}
    # A missing value is an instance created before the switch existed
    return env.get("AUTOFILL_ENABLED", "True") == "True"


def own_targets():
    """Return the (address, port) pairs that lead back to this node. LISTEN_IP comes from
    state/environment: os.environ is stale in configure-module after a new listen address."""
    import agent
    try:
        env = agent.read_envfile(os.path.join(_state_dir(), "environment"))
    except FileNotFoundError:
        env = {}
    addresses = unbound_net.pod_addresses()
    if not addresses:
        print("WARNING: the addresses of the default route interface are unknown, "
              "the AD realm forwards are checked against LISTEN_IP only", file=sys.stderr)
    return unbound_net.own_forward_targets(addresses, env.get("LISTEN_IP"))


def read_state():
    """Return the lists of dns.json, empty when the file is missing, plus the cluster
    snapshot and the auto-fill switch."""
    try:
        with open(dns_path()) as fp:
            data = json.load(fp)
    except FileNotFoundError:
        data = {"version": unbound_zones.VERSION}
    version = data.get("version")
    if version != unbound_zones.VERSION:
        # Migrations go in update-module.d
        raise RuntimeError(f"dns.json version {version} is not supported")
    state = {key: data.get(key, []) for key in DNS_KEYS}
    state["cluster"] = read_snapshot()
    state["autofill"] = autofill_enabled()
    return state


def updated_state(changes):
    """Return the stored state with the lists of changes replaced, so each action keeps the lists of the others."""
    state = read_state()
    state.update(changes)
    return state


def _read_text(path):
    try:
        with open(path) as fp:
            return fp.read()
    except FileNotFoundError:
        return None


def _replace_text(path, text):
    tmp = path + ".tmp"
    with open(tmp, "w") as fp:
        fp.write(text)
    os.replace(tmp, path)


def _state_text(state):
    data = {"version": unbound_zones.VERSION}
    data.update({key: state.get(key, []) for key in DNS_KEYS})
    return json.dumps(data, indent=2) + "\n"


def write_state(state):
    _replace_text(dns_path(), _state_text(state))


def _restore_state(old):
    if old is None:
        os.remove(dns_path())
    else:
        _replace_text(dns_path(), old)


def _write_text(path, text):
    # Written in place: a new inode would lose the SELinux label that podman put on the mounted directory
    with open(path, "w") as fp:
        fp.write(text)


def write_conf(state, own=None):
    """Compile state into local.conf. Return the previous text, None if there was none.
    own defaults to own_targets()."""
    path = conf_path()
    os.makedirs(os.path.dirname(path), exist_ok=True)
    old = _read_text(path)
    _write_text(path, unbound_zones.compile(state, own_targets() if own is None else own))
    return old


def _restore_conf(old):
    if old is None:
        os.remove(conf_path())
    else:
        _write_text(conf_path(), old)


def is_server_active():
    proc = subprocess.run(["systemctl", "--user", "is-active", "--quiet", SERVICE])
    return proc.returncode == 0


def _exec(*args, timeout=None):
    try:
        proc = subprocess.run(["podman", "exec", CONTAINER, *args],
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return 124, "", f"timed out after {timeout} s"
    return proc.returncode, proc.stdout.strip(), proc.stderr.strip()


def checkconf(active):
    """Check the whole Unbound config with the new local.conf. Return (exit code, output)."""
    if active:
        code, out, err = _exec("unbound-checkconf")
        return code, "\n".join(text for text in (out, err) if text)
    # Stopped server: check in a one-shot container of the same image, so a bad config is never saved
    image = os.environ.get("UNBOUND_SERVER_IMAGE", "")
    if not image:
        return 1, "UNBOUND_SERVER_IMAGE is not set"
    # The trust anchor lives in the unbound volume, which may not exist yet: give checkconf a copy, as entrypoint.sh does
    script = ("mkdir -p /var/lib/unbound"
              " && cp /usr/share/dnssec-root/trusted-key.key /var/lib/unbound/root.key"
              " && unbound-checkconf")
    # No relabel: a :Z mount would take unbound.d away from a server that starts meanwhile
    proc = subprocess.run(["podman", "run", "--rm", "--pull=never", "--network", "none",
                           "--security-opt", "label=disable", "--entrypoint", "sh",
                           "--volume", os.path.dirname(conf_path()) + ":/etc/unbound/unbound.d:ro",
                           image, "-c", script],
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    return proc.returncode, proc.stdout.strip()


def _control(command):
    code, out, err = _exec("unbound-control", command)
    if err:
        # podman may print warnings on stderr even when the command works
        print(f"unbound-control {command}: {err}", file=sys.stderr)
    lines = out.splitlines()
    if code == 0 and lines and lines[-1].strip() == "ok":
        return True
    print(f"unbound-control {command} failed with code {code}: {out}", file=sys.stderr)
    return False


def running_option(name):
    """Return the value of an option in the running Unbound, None when it cannot be read."""
    code, out, err = _exec("unbound-control", "get_option", name, timeout=CONTROL_PROBE_TIMEOUT)
    if code != 0:
        print(f"unbound-control get_option {name} failed with code {code}: {err or out}", file=sys.stderr)
        return None
    return out


def wait_control_socket(timeout):
    """Wait until Unbound answers on its control socket. Return False when it still does not at timeout."""
    deadline = time.monotonic() + timeout
    while True:
        # A socket file left by a container restarted in place exists before Unbound listens on it
        if _exec("unbound-control", "status", timeout=CONTROL_PROBE_TIMEOUT)[0] == 0:
            return True
        if time.monotonic() >= deadline:
            return False
        time.sleep(1)


def reload():
    """Reload Unbound and keep its cache. Return True on success."""
    if _control("reload_keep_cache"):
        return True
    print("WARNING: reload_keep_cache failed, the reload drops the cache", file=sys.stderr)
    return _control("reload")


def apply(state, own=None):
    """Write local.conf and dns.json, then reload Unbound if it runs. No unit is restarted.
    Return False when the new config is refused or the reload fails, with both files put back."""
    active = is_server_active()
    old_conf = write_conf(state, own)
    # A bad config would make the reload, or the next start, stop Unbound
    code, out = checkconf(active)
    if code != 0:
        print(f"unbound-checkconf refused local.conf: {out}", file=sys.stderr)
        _restore_conf(old_conf)
        return False
    old_state = _read_text(dns_path())
    write_state(state)
    if active and not wait_control_socket(CONTROL_WAIT):
        # The unit is active but Unbound is still starting: it reads the new files when it gets there
        print("WARNING: Unbound does not answer on its control socket, the new files are kept without a reload", file=sys.stderr)
        return True
    if active and not reload():
        # The saved state must match what Unbound runs
        _restore_conf(old_conf)
        _restore_state(old_state)
        return False
    return True


def apply_if_changed(state):
    """Apply state only when its compiled text differs from local.conf, else just save dns.json.
    No unit is restarted. Return False when the apply failed."""
    own = own_targets()
    if unbound_zones.compile(state, own) != _read_text(conf_path()):
        return apply(state, own)
    # An exclusion of a name that is not compiled changes dns.json only
    if _state_text(state) != _read_text(dns_path()):
        write_state(state)
    return True
