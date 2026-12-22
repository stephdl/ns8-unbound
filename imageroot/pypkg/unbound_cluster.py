#
# Copyright (C) 2026 Nethesis S.r.l.
# SPDX-License-Identifier: GPL-3.0-or-later
#

# Snapshot of the cluster in state/cluster-names.json: the nodes, the host names of the
# Traefik routes and the AD realms. It holds raw facts, unbound_zones resolves the addresses.

import json
import sys
import time

import unbound_local
import unbound_zones

# Hidden tasks: an hourly refresh must not fill the notification drawer
TASK_EXTRA = {"isNotificationHidden": True}


def _warn(message):
    print(f"WARNING: cluster names not refreshed, {message}", file=sys.stderr)


def run_tasks(tasks):
    """Run the tasks in parallel. A result is a task result or an exception."""
    import agent.tasks
    return agent.tasks.runp(tasks, extra=TASK_EXTRA)


def ad_providers(rdb):
    """Return the module ids of the Samba DCs of the cluster."""
    import agent
    providers = agent.list_service_providers(rdb, "ldap", "tcp", {"schema": "ad"})
    # An external AD domain has no module to ask
    return sorted({item["module_id"] for item in providers if item.get("module_id")})


def is_route_of(instance, module_id):
    """Tell if a Traefik route instance belongs to module_id, like module1 or module1-api."""
    return instance == module_id or instance.startswith(module_id + "-") or instance.startswith(module_id + "_")


def _failed(result):
    return isinstance(result, Exception) or result.get("exit_code") != 0


def _describe(task, result):
    if isinstance(result, Exception):
        return f"{task['agent_id']}/{task['action']}: {result!r}"
    return f"{task['agent_id']}/{task['action']} exit code {result.get('exit_code')}: {result.get('error', '')}"


def _run_all(run_task, tasks):
    """Run tasks. Return their outputs, or None after a warning when one fails."""
    if not tasks:
        return []
    results = run_task(tasks)
    for task, result in zip(tasks, results):
        if _failed(result):
            _warn(_describe(task, result))
            return None
    return [result["output"] for result in results]


def _nodes(output):
    nodes = {}
    for item in output["nodes"]:
        node_id = int(item["node_id"])
        nodes[node_id] = {
            "node_id": node_id,
            "ui_name": str(item.get("ui_name") or ""),
            # A node of an NS7 migration has no FQDN nor address
            "fqdn": str(item.get("fqdn") or ""),
            "main_ip": str(item.get("main_ip") or ""),
        }
    return [nodes[node_id] for node_id in sorted(nodes)]


def _keep_last_identity(nodes, previous):
    """Give a node without metrics its FQDN and address of the previous snapshot."""
    last = {}
    if isinstance(previous, dict) and isinstance(previous.get("nodes"), list):
        last = {item.get("node_id"): item for item in previous["nodes"] if isinstance(item, dict)}
    for node in nodes:
        # list-nodes reads both from Prometheus and gives this pair when it has no sample of the node,
        # for example during a reboot: it tells missing metrics, not a node without an address
        if node["main_ip"] != "127.0.0.1" or node["fqdn"]:
            continue
        old = last.get(node["node_id"])
        if old is None:
            continue
        node["fqdn"] = str(old.get("fqdn") or "")
        node["main_ip"] = str(old.get("main_ip") or "")
        print(f"cluster names: no metrics for node {node['node_id']}, its last FQDN and address are kept",
              file=sys.stderr)


def build_snapshot(run_task, rdb, skip_module=None, previous=None, now=None):
    """Return the snapshot of the cluster, None when a call fails or answers an unexpected shape.
    previous is the stored snapshot, now the build start time saved as built."""
    built = time.time() if now is None else now
    try:
        return _build(run_task, rdb, skip_module, previous, built)
    except Exception as ex:
        _warn(repr(ex))
        return None


def _build(run_task, rdb, skip_module, previous, built):
    outputs = _run_all(run_task, [{"agent_id": "cluster", "action": "list-nodes", "data": {}}])
    if outputs is None:
        return None
    nodes = _nodes(outputs[0])
    _keep_last_identity(nodes, previous)

    route_tasks = []
    route_nodes = []
    for node in nodes:
        # A node without a default Traefik serves no host
        instance = rdb.get(f"node/{node['node_id']}/default_instance/traefik")
        if instance:
            route_nodes.append(node["node_id"])
            route_tasks.append({"agent_id": f"module/{instance}", "action": "list-routes",
                                "data": {"expand_list": True}})
    dcs = [module_id for module_id in ad_providers(rdb) if module_id != skip_module]
    samba_tasks = [{"agent_id": f"module/{module_id}", "action": "get-configuration", "data": {}}
                   for module_id in dcs]

    outputs = _run_all(run_task, route_tasks + samba_tasks)
    if outputs is None:
        return None

    hosts = {}
    for node_id, routes in zip(route_nodes, outputs[:len(route_tasks)]):
        for route in routes:
            host = route.get("host")
            if not host:
                continue
            if skip_module and is_route_of(str(route.get("instance", "")), skip_module):
                continue
            hosts.setdefault(unbound_zones.normalize_name(host), set()).add(node_id)

    realms = {}
    for config in outputs[len(route_tasks):]:
        # A member server, or a DC not configured yet
        if config.get("configuration_required") or config.get("credentials_required"):
            continue
        if not config.get("realm") or not config.get("ipaddress"):
            continue
        realms.setdefault(unbound_zones.normalize_name(config["realm"]), set()).add(str(config["ipaddress"]))

    return {
        # Under the lock, a snapshot older than the stored one is dropped
        "built": built,
        "nodes": nodes,
        "hosts": [{"name": name, "node_ids": sorted(hosts[name])} for name in sorted(hosts)],
        "realms": [{"domain": domain, "servers": sorted(realms[domain])} for domain in sorted(realms)],
    }


def read_snapshot():
    return unbound_local.read_snapshot()


def write_snapshot_if_changed(snapshot):
    """Write cluster-names.json when its content changes. Return True when it was written."""
    text = json.dumps(snapshot, indent=2, sort_keys=True) + "\n"
    path = unbound_local.snapshot_path()
    if unbound_local._read_text(path) == text:
        return False
    unbound_local._replace_text(path, text)
    return True


def build(skip_module=None, run_task=None, rdb=None):
    """Build the snapshot of the cluster without the lock: the calls may take minutes.
    Return None after a warning when it fails."""
    if rdb is None:
        import agent
        rdb = agent.redis_connect()
    return build_snapshot(run_task or run_tasks, rdb, skip_module, previous=read_snapshot())


def _built(snapshot):
    try:
        return float(snapshot.get("built", 0))
    except (AttributeError, TypeError, ValueError):
        return 0.0


def is_current(snapshot):
    """Tell if snapshot was built and is not older than the stored one. Hold the lock."""
    if snapshot is None:
        return False
    if _built(snapshot) < _built(read_snapshot()):
        # Refreshes run in parallel: one that started later already stored its view
        print("cluster names: a later build is stored, this older one is dropped", file=sys.stderr)
        return False
    return True


def store(snapshot):
    """Write the snapshot when it was built and is not older than the stored one.
    Hold unbound_local.lock(). Return True when it was written."""
    return is_current(snapshot) and write_snapshot_if_changed(snapshot)


def apply_settings(changes, autofill=None, snapshot=None, after=None):
    """Apply new cluster settings of dns.json with snapshot, then store snapshot only when the
    apply succeeded. after runs under the lock once the apply succeeded. Return False on failure."""
    with unbound_local.lock():
        # Fails on a dns.json of an unknown version, instead of overwriting it
        state = unbound_zones.normalize(unbound_local.updated_state(changes))
        if autofill is not None:
            state["autofill"] = autofill
        if not is_current(snapshot):
            snapshot = None
        if snapshot is not None:
            state["cluster"] = snapshot
        # A reload that keeps the cache, no restart
        if not unbound_local.apply_if_changed(state):
            return False
        if snapshot is not None:
            write_snapshot_if_changed(snapshot)
        if after is not None:
            after()
    return True


def refresh(skip_module=None, run_task=None, rdb=None):
    """Build the snapshot, then under the lock store it and apply the local names when the
    compiled result changed. Return False when the snapshot or the apply failed."""
    snapshot = build(skip_module, run_task, rdb)
    with unbound_local.lock():
        store(snapshot)
        # Also on a failed build: an override or a dns.json change may still have to be applied
        applied = unbound_local.apply_if_changed(unbound_local.read_state())
    return snapshot is not None and applied


def refresh_settled(settle, skip_module=None, run_task=None, rdb=None, sleep=time.sleep):
    """Refresh now, then again after settle seconds. Return the result of the second one.
    Traefik publishes hosts-changed before it loads the route file, so list-routes may miss
    the new route on the first refresh."""
    refresh(skip_module, run_task, rdb)
    sleep(settle)
    return refresh(skip_module, run_task, rdb)

