#
# Copyright (C) 2026 Nethesis S.r.l.
# SPDX-License-Identifier: GPL-3.0-or-later
#

import json

import pytest

import unbound_cluster
import unbound_local
import unbound_net
import unbound_zones


def ok(output):
    return {"exit_code": 0, "output": output, "error": ""}


def failed():
    return {"exit_code": 1, "output": None, "error": "boom"}


NODES = ok({"nodes": [
    {"node_id": 2, "ui_name": "worker", "fqdn": "node2.example.org", "main_ip": "192.0.2.20", "role": "worker"},
    {"node_id": 1, "ui_name": "", "fqdn": "node1.example.org", "main_ip": "192.0.2.10", "role": "leader"},
    {"node_id": 3, "role": "ns7migration"},
]})


class FakeRedis:
    def __init__(self, keys):
        self.keys = keys

    def get(self, key):
        return self.keys.get(key)


TRAEFIKS = FakeRedis({"node/1/default_instance/traefik": "traefik1", "node/2/default_instance/traefik": "traefik2"})


def route(instance, host=None):
    item = {"instance": instance, "path": "/"}
    if host is not None:
        item["host"] = host
    return item


def fake_runner(results, calls=None):
    def run(tasks):
        if calls is not None:
            calls.append([(task["agent_id"], task["action"], task["data"]) for task in tasks])
        out = []
        for task in tasks:
            result = results[(task["agent_id"], task["action"])]
            out.append(result)
        return out
    return run


def results(changes=None):
    base = {
        ("cluster", "list-nodes"): NODES,
        ("module/traefik1", "list-routes"): ok([route("nextcloud1", "Cloud.example.org"), route("api1"),
                                                route("app1-api", "app.example.org"), route("app1", "app.example.org")]),
        ("module/traefik2", "list-routes"): ok([route("app2", "app.example.org"), route("mail1", "")]),
        ("module/samba1", "get-configuration"): ok({"configuration_required": False, "credentials_required": False,
                                                    "realm": "ad.example.com", "ipaddress": "192.0.2.31"}),
        ("module/samba2", "get-configuration"): ok({"configuration_required": False, "credentials_required": False,
                                                    "realm": "AD.example.com", "ipaddress": "192.0.2.30"}),
        ("module/samba3", "get-configuration"): ok({"configuration_required": False, "credentials_required": True,
                                                    "realm": "member.example.com", "ipaddress": "192.0.2.32"}),
        ("module/samba4", "get-configuration"): ok({"configuration_required": True, "credentials_required": False,
                                                    "realm": None, "ipaddress": None}),
    }
    base.update(changes or {})
    return base


@pytest.fixture(autouse=True)
def providers(monkeypatch):
    dcs = ["samba1", "samba2", "samba3", "samba4"]
    monkeypatch.setattr(unbound_cluster, "ad_providers", lambda rdb: list(dcs))
    return dcs


@pytest.fixture
def statedir(tmp_path, monkeypatch):
    monkeypatch.setenv("AGENT_STATE_DIR", str(tmp_path))
    monkeypatch.delenv("AUTOFILL_ENABLED", raising=False)
    return tmp_path


def test_build_snapshot():
    calls = []
    snapshot = unbound_cluster.build_snapshot(fake_runner(results(), calls), TRAEFIKS, now=1700000000.5)
    assert snapshot == {
        "built": 1700000000.5,
        "nodes": [
            {"node_id": 1, "ui_name": "", "fqdn": "node1.example.org", "main_ip": "192.0.2.10"},
            {"node_id": 2, "ui_name": "worker", "fqdn": "node2.example.org", "main_ip": "192.0.2.20"},
            {"node_id": 3, "ui_name": "", "fqdn": "", "main_ip": ""},
        ],
        "hosts": [{"name": "app.example.org", "node_ids": [1, 2]}, {"name": "cloud.example.org", "node_ids": [1]}],
        "realms": [{"domain": "ad.example.com", "servers": ["192.0.2.30", "192.0.2.31"]}],
    }
    assert calls[0] == [("cluster", "list-nodes", {})]
    # Node 3 has no default Traefik: no call, no failure
    assert calls[1][:2] == [("module/traefik1", "list-routes", {"expand_list": True}),
                            ("module/traefik2", "list-routes", {"expand_list": True})]


@pytest.mark.parametrize("key", [("cluster", "list-nodes"), ("module/traefik2", "list-routes"),
                                 ("module/samba1", "get-configuration")])
def test_a_failed_call_gives_no_snapshot(key):
    assert unbound_cluster.build_snapshot(fake_runner(results({key: failed()})), TRAEFIKS) is None
    assert unbound_cluster.build_snapshot(fake_runner(results({key: RuntimeError("down")})), TRAEFIKS) is None


def test_an_unexpected_shape_gives_no_snapshot():
    for nodes in (ok({}), ok({"nodes": [{"fqdn": "x"}]}), ok(None)):
        assert unbound_cluster.build_snapshot(fake_runner(results({("cluster", "list-nodes"): nodes})), TRAEFIKS) is None


def test_skip_module_drops_its_routes_and_dc():
    snapshot = unbound_cluster.build_snapshot(fake_runner(results()), TRAEFIKS, skip_module="app1")
    assert snapshot["hosts"][0] == {"name": "app.example.org", "node_ids": [2]}
    snapshot = unbound_cluster.build_snapshot(fake_runner(results()), TRAEFIKS, skip_module="samba1")
    assert snapshot["realms"] == [{"domain": "ad.example.com", "servers": ["192.0.2.30"]}]


def test_is_route_of():
    assert unbound_cluster.is_route_of("app1", "app1")
    assert unbound_cluster.is_route_of("app1-api", "app1")
    assert not unbound_cluster.is_route_of("app10", "app1")


def test_a_removed_node_is_absent():
    nodes = ok({"nodes": [{"node_id": 1, "ui_name": "", "fqdn": "node1.example.org", "main_ip": "192.0.2.10"}]})
    snapshot = unbound_cluster.build_snapshot(fake_runner(results({("cluster", "list-nodes"): nodes})), TRAEFIKS)
    assert [item["node_id"] for item in snapshot["nodes"]] == [1]
    assert snapshot["hosts"][0] == {"name": "app.example.org", "node_ids": [1]}


def test_no_dc_gives_no_realm(providers):
    providers.clear()
    assert unbound_cluster.build_snapshot(fake_runner(results()), TRAEFIKS)["realms"] == []


def _refresh(monkeypatch, runner, applies):
    monkeypatch.setattr(unbound_local, "apply", lambda state, own=None: applies.append(state) or True)
    return unbound_cluster.refresh(run_task=runner, rdb=TRAEFIKS)


def test_refresh_keeps_the_file_when_the_build_fails(statedir, monkeypatch):
    path = statedir / "cluster-names.json"
    path.write_text('{"nodes": [], "old": true}')
    before = path.read_bytes()
    applies = []
    assert not _refresh(monkeypatch, fake_runner(results({("module/traefik1", "list-routes"): failed()})), applies)
    assert path.read_bytes() == before


def test_refresh_applies_only_a_change(statedir, monkeypatch):
    applies = []
    assert _refresh(monkeypatch, fake_runner(results()), applies)
    assert len(applies) == 1
    # The fake apply wrote nothing: write local.conf as a real apply would
    unbound_local.write_conf(applies[0])
    text = (statedir / "cluster-names.json").read_text()
    assert json.loads(text)["hosts"]
    assert _refresh(monkeypatch, fake_runner(results()), applies)
    assert len(applies) == 1
    # A new route changes the compiled names
    changed = results({("module/traefik2", "list-routes"): ok([route("new1", "new.example.org")])})
    assert _refresh(monkeypatch, fake_runner(changed), applies)
    assert len(applies) == 2
    assert "new.example.org" in unbound_zones.compile(applies[1])


def test_own_targets_reads_listen_ip_from_the_environment_file(statedir, monkeypatch, capsys):
    (statedir / "environment").write_text("LISTEN_IP=192.0.2.9\n")
    monkeypatch.setenv("LISTEN_IP", "192.0.2.77")
    monkeypatch.setattr(unbound_net, "pod_addresses", lambda: ["192.0.2.5"])
    assert unbound_local.own_targets() == [("192.0.2.5", None), ("192.0.2.9", 53)]
    assert "WARNING" not in capsys.readouterr().err


def test_own_targets_warns_when_the_pod_addresses_are_unknown(statedir, capsys):
    (statedir / "environment").write_text("LISTEN_IP=192.0.2.9\n")
    assert unbound_local.own_targets() == [("192.0.2.9", 53)]
    assert "WARNING" in capsys.readouterr().err


def test_own_targets_without_an_environment_file(statedir):
    assert unbound_local.own_targets() == []


def test_apply_if_changed_gives_one_own_list_to_both_compiles(statedir, monkeypatch):
    own = [("192.0.2.5", None)]
    compiles, applies = [], []
    monkeypatch.setattr(unbound_local, "own_targets", lambda: own)
    real = unbound_zones.compile
    monkeypatch.setattr(unbound_zones, "compile", lambda state, o=(): compiles.append(o) or real(state, o))
    monkeypatch.setattr(unbound_local, "apply", lambda state, o=None: applies.append(o) or True)
    assert unbound_local.apply_if_changed(unbound_zones.normalize(unbound_local.read_state()))
    assert compiles == [own]
    assert applies == [own]


def test_apply_if_changed_saves_dns_json_without_a_reload(statedir, monkeypatch):
    applies = []
    monkeypatch.setattr(unbound_local, "apply", lambda state, own=None: applies.append(state) or True)
    st = unbound_zones.normalize(unbound_local.read_state())
    unbound_local.write_conf(st)
    st["cluster_exclusions"] = ["absent.example.org"]
    assert unbound_local.apply_if_changed(st)
    assert applies == []
    assert unbound_local.read_state()["cluster_exclusions"] == ["absent.example.org"]


def test_read_state_defaults(statedir, monkeypatch):
    (statedir / "dns.json").write_text(json.dumps({"version": 1, "domains": [], "records": [], "forwards": []}))
    st = unbound_local.read_state()
    assert st["cluster_exclusions"] == [] and st["node_overrides"] == []
    assert st["cluster"] == {} and st["autofill"] is True
    # The file wins over a stale process environment
    monkeypatch.setenv("AUTOFILL_ENABLED", "True")
    (statedir / "environment").write_text("ENABLED=True\nAUTOFILL_ENABLED=False\n")
    assert unbound_local.read_state()["autofill"] is False
    (statedir / "environment").write_text("AUTOFILL_ENABLED=True\n")
    monkeypatch.setenv("AUTOFILL_ENABLED", "False")
    assert unbound_local.read_state()["autofill"] is True
    (statedir / "cluster-names.json").write_text("{bad")
    assert unbound_local.read_state()["cluster"] == {}


def test_write_state_round_trips_the_lists(statedir):
    st = unbound_zones.normalize({
        "domains": [{"name": "home.arpa", "mode": "closed"}],
        "records": [{"name": "nas.home.arpa", "type": "A", "value": "192.0.2.5", "ptr": False}],
        "forwards": [{"domain": "corp.example", "servers": ["192.0.2.6"]}],
        "cluster_exclusions": ["app.example.org"],
        "node_overrides": [{"node_id": 1, "address": "192.0.2.77"}],
        "forward_tls_servers": ["9.9.9.9#dns.quad9.net"],
        "cluster": {"nodes": []},
    })
    unbound_local.write_state(st)
    data = json.loads((statedir / "dns.json").read_text())
    # The snapshot and the switch are not stored in dns.json
    assert sorted(data) == ["cluster_exclusions", "domains", "forward_tls_servers", "forwards", "node_overrides",
                            "records", "version"]
    back = unbound_local.read_state()
    for key in unbound_local.DNS_KEYS:
        assert back[key] == st[key]


def test_other_saves_keep_the_cluster_settings(statedir):
    unbound_local.write_state(unbound_zones.normalize({
        "cluster_exclusions": ["app.example.org"],
        "node_overrides": [{"node_id": 1, "address": "192.0.2.77"}],
    }))
    # The paths of set-forwards and set-local-names
    for changes in ({"forwards": [{"domain": "corp.example", "servers": ["192.0.2.6"]}]},
                    {"domains": [], "records": []}):
        st = unbound_zones.normalize(unbound_local.updated_state(changes))
        unbound_local.write_state(st)
        back = unbound_local.read_state()
        assert back["cluster_exclusions"] == ["app.example.org"]
        assert back["node_overrides"] == [{"node_id": 1, "address": "192.0.2.77"}]


def test_lock_creates_its_file(statedir):
    with unbound_local.lock():
        assert (statedir / "local-names.lock").exists()


def nodes_output(*main_ips):
    return ok({"nodes": [{"node_id": i + 1, "ui_name": "", "fqdn": "" if ip == "127.0.0.1" else f"node{i + 1}.example.org",
                          "main_ip": ip} for i, ip in enumerate(main_ips)]})


def test_one_unknown_node_among_known_ones_stays_unknown():
    changed = results({("cluster", "list-nodes"): nodes_output("192.0.2.10", "127.0.0.1")})
    snapshot = unbound_cluster.build_snapshot(fake_runner(changed), TRAEFIKS)
    assert [node["main_ip"] for node in snapshot["nodes"]] == ["192.0.2.10", "127.0.0.1"]
    rows = unbound_zones.cluster_rows({"cluster": snapshot})
    assert {row["node_id"] for row in rows} == {1}


PREVIOUS = {"built": 1.0, "nodes": [
    {"node_id": 1, "ui_name": "", "fqdn": "node1.example.org", "main_ip": "192.0.2.10"},
    {"node_id": 2, "ui_name": "", "fqdn": "node2.example.org", "main_ip": "192.0.2.20"},
], "hosts": [], "realms": []}


def test_one_node_without_metrics_keeps_its_last_entry():
    output = ok({"nodes": [
        {"node_id": 1, "ui_name": "", "fqdn": "node1.example.org", "main_ip": "192.0.2.11"},
        # No sample in Prometheus
        {"node_id": 2, "ui_name": "worker", "fqdn": "", "main_ip": "127.0.0.1"},
        # Same signature, never seen before
        {"node_id": 4, "ui_name": "", "fqdn": "", "main_ip": "127.0.0.1"},
        # An FQDN with 127.0.0.1 is a real answer of the metrics
        {"node_id": 5, "ui_name": "", "fqdn": "node5.example.org", "main_ip": "127.0.0.1"},
    ]})
    previous = dict(PREVIOUS, nodes=PREVIOUS["nodes"] + [
        {"node_id": 5, "ui_name": "", "fqdn": "node5.example.org", "main_ip": "192.0.2.50"},
        {"node_id": 6, "ui_name": "", "fqdn": "node6.example.org", "main_ip": "192.0.2.60"}])
    snapshot = unbound_cluster.build_snapshot(fake_runner(results({("cluster", "list-nodes"): output})), TRAEFIKS,
                                              previous=previous)
    assert snapshot["nodes"] == [
        {"node_id": 1, "ui_name": "", "fqdn": "node1.example.org", "main_ip": "192.0.2.11"},
        {"node_id": 2, "ui_name": "worker", "fqdn": "node2.example.org", "main_ip": "192.0.2.20"},
        {"node_id": 4, "ui_name": "", "fqdn": "", "main_ip": "127.0.0.1"},
        {"node_id": 5, "ui_name": "", "fqdn": "node5.example.org", "main_ip": "127.0.0.1"},
    ]
    # The fresh routes of node 2 keep its address; node 6 left the cluster
    rows = unbound_zones.cluster_rows({"cluster": snapshot})
    assert ("app.example.org", "192.0.2.20") in {(row["name"], row["address"]) for row in rows}
    assert not [row for row in rows if row["node_id"] in (4, 5, 6)]


def test_metrics_down_with_one_override_keeps_every_node(statedir, monkeypatch):
    (statedir / "cluster-names.json").write_text(json.dumps(PREVIOUS))
    unbound_local.write_state(unbound_zones.normalize({"node_overrides": [{"node_id": 1, "address": "192.0.2.77"}]}))
    down = ok({"nodes": [{"node_id": 1, "ui_name": "", "fqdn": "", "main_ip": "127.0.0.1"},
                         {"node_id": 2, "ui_name": "", "fqdn": "", "main_ip": "127.0.0.1"}]})
    applies = []
    assert _refresh(monkeypatch, fake_runner(results({("cluster", "list-nodes"): down})), applies)
    stored = json.loads((statedir / "cluster-names.json").read_text())
    assert [(n["fqdn"], n["main_ip"]) for n in stored["nodes"]] == [("node1.example.org", "192.0.2.10"),
                                                                    ("node2.example.org", "192.0.2.20")]
    text = unbound_zones.compile(applies[-1])
    assert '"node1.example.org. 300 IN A 192.0.2.77"' in text
    assert '"node2.example.org. 300 IN A 192.0.2.20"' in text
    assert '"app.example.org. 300 IN A 192.0.2.20"' in text


def test_an_older_build_stored_last_is_dropped(statedir):
    older = dict(PREVIOUS, built=10.0, hosts=[{"name": "gone.example.org", "node_ids": [1]}])
    newer = dict(PREVIOUS, built=20.0)
    with unbound_local.lock():
        assert unbound_cluster.store(newer)
        assert not unbound_cluster.store(older)
    assert json.loads((statedir / "cluster-names.json").read_text()) == newer
    # A snapshot of the same build time, or one stored before the build time existed, is replaced
    (statedir / "cluster-names.json").write_text(json.dumps(PREVIOUS))
    with unbound_local.lock():
        assert unbound_cluster.store(dict(PREVIOUS, built=1.0, hosts=[{"name": "a.example.org", "node_ids": [1]}]))
    (statedir / "cluster-names.json").write_text('{"nodes": []}')
    with unbound_local.lock():
        assert unbound_cluster.store(older)


def test_refresh_drops_an_older_build(statedir, monkeypatch):
    (statedir / "cluster-names.json").write_text(json.dumps(dict(PREVIOUS, built=4102444800.0)))
    before = (statedir / "cluster-names.json").read_bytes()
    assert _refresh(monkeypatch, fake_runner(results()), [])
    assert (statedir / "cluster-names.json").read_bytes() == before


def test_set_cluster_names_stores_the_snapshot_only_after_the_apply(statedir, monkeypatch):
    path = statedir / "cluster-names.json"
    path.write_text(json.dumps(PREVIOUS))
    before = path.read_bytes()
    new = dict(PREVIOUS, built=2.0, hosts=[{"name": "new.example.org", "node_ids": [1]}])
    changes = {"cluster_exclusions": ["x.example.org"], "node_overrides": [{"node_id": 1, "address": "192.0.2.77"}]}
    calls = []
    monkeypatch.setattr(unbound_local, "apply", lambda state, own=None: calls.append(state) and False)
    assert not unbound_cluster.apply_settings(changes, snapshot=new, after=lambda: calls.append("after"))
    assert path.read_bytes() == before
    assert len(calls) == 1 and "new.example.org" in unbound_zones.compile(calls[0])
    assert unbound_local.read_state()["node_overrides"] == []
    # A good apply stores both
    monkeypatch.setattr(unbound_local, "apply", lambda state, own=None: unbound_local.write_state(state) or True)
    assert unbound_cluster.apply_settings(changes, autofill=False, snapshot=new, after=lambda: calls.append("after"))
    assert json.loads(path.read_text()) == new
    assert calls[-1] == "after"
    assert unbound_local.read_state()["node_overrides"] == [{"node_id": 1, "address": "192.0.2.77"}]
    # An older snapshot is not used, the stored one is compiled
    monkeypatch.setattr(unbound_local, "apply", lambda state, own=None: calls.append(state) or True)
    assert unbound_cluster.apply_settings({"cluster_exclusions": [], "node_overrides": []}, snapshot=PREVIOUS)
    assert json.loads(path.read_text()) == new
    assert "new.example.org" in unbound_zones.compile(calls[-1])


def test_refresh_builds_without_the_lock(statedir, monkeypatch):
    import fcntl
    free = []
    runner = fake_runner(results())

    def probe(tasks):
        with open(unbound_local.lock_path(), "a") as fp:
            try:
                fcntl.flock(fp, fcntl.LOCK_EX | fcntl.LOCK_NB)
                fcntl.flock(fp, fcntl.LOCK_UN)
                free.append(True)
            except BlockingIOError:
                free.append(False)
        return runner(tasks)

    assert _refresh(monkeypatch, probe, [])
    assert free and all(free)



def test_refresh_settled_catches_a_route_traefik_loads_late(statedir, monkeypatch):
    # The first list-routes runs before Traefik lists the new route, as on hosts-changed
    early = results({("module/traefik2", "list-routes"): ok([])})
    late = results({("module/traefik2", "list-routes"): ok([route("new1", "new.example.org")])})
    runners = [fake_runner(early), fake_runner(late)]
    calls = []

    def runner(tasks):
        # list-nodes, then the routes: two calls per refresh
        calls.append(tasks)
        return runners[0 if len(calls) <= 2 else 1](tasks)

    applies = []
    monkeypatch.setattr(unbound_local, "apply", lambda state, own=None: applies.append(state) or True)
    sleeps = []
    assert unbound_cluster.refresh_settled(10, run_task=runner, rdb=TRAEFIKS, sleep=sleeps.append)
    assert sleeps == [10]
    assert len(calls) == 4
    assert "new.example.org" not in unbound_zones.compile(applies[0])
    assert "new.example.org" in unbound_zones.compile(applies[-1])
