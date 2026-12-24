*** Settings ***
Library    SSHLibrary

*** Variables ***
# install tests the image on a clean node, update upgrades the last release to it
${SCENARIO}    install
${module_id}    ${EMPTY}
${port53_baseline}    ${EMPTY}
${ip}    ${EMPTY}
${ip_family}    ipv4
${clone_id}    ${EMPTY}
# DoT test name: the CI VM has no public name, so Traefik serves a self-signed certificate for it
${DOT_HOST}    dot.unbound.test
${dot_cert}    ${EMPTY}
${dot_traefik}    ${EMPTY}
# The networks a default configuration lets query port 53. The firewall takes only the family of the address.
@{PRIVATE_NETWORKS}    10.0.0.0/8    172.16.0.0/12    192.168.0.0/16    100.64.0.0/10    fc00::/7    fe80::/10
# A query for iana.org A with the RD and AD bits: a validating resolver sets AD in a signed answer
${AD_QUERY}    b"\\x12\\x34\\x01\\x20\\x00\\x01"+b"\\x00"*6+b"\\x04iana\\x03org\\x00\\x00\\x01\\x00\\x01"
# A DoH query for nlnetlabs.nl A, a name the health check does not ask, so the query log shows only this one
${DOH_QUERY}    b"\\x56\\x78\\x01\\x20\\x00\\x01"+b"\\x00"*6+b"\\x09nlnetlabs\\x02nl\\x00\\x00\\x01\\x00\\x01"
${UNAVAILABLE_IP}    192.0.2.1
# A closed and an open domain, a record with PTR on both families, one with PTR off
${LOCAL_NAMES}    {"domains":[{"name":"home.arpa","mode":"closed"},{"name":"iana.org","mode":"open"}],
...    "records":[{"name":"nas.home.arpa","type":"A","value":"192.168.1.10","ptr":true},
...    {"name":"nas.home.arpa","type":"AAAA","value":"fd00::10","ptr":true},
...    {"name":"printer.home.arpa","type":"A","value":"10.0.0.5","ptr":false},
...    {"name":"test.iana.org","type":"A","value":"192.0.2.10","ptr":false}]}
${LOCAL_NAMES_EDITED}    {"domains":[{"name":"home.arpa","mode":"closed"},{"name":"iana.org","mode":"open"}],
...    "records":[{"name":"nas.home.arpa","type":"A","value":"192.168.1.10","ptr":true},
...    {"name":"nas.home.arpa","type":"AAAA","value":"fd00::10","ptr":true},
...    {"name":"printer.home.arpa","type":"A","value":"10.0.0.6","ptr":false},
...    {"name":"test.iana.org","type":"A","value":"192.0.2.10","ptr":false}]}
# A wildcard domain with its exceptions: a static name, a record wildcard with both families,
# a record under it, and a CNAME to a local name
${WILDCARD_NAMES}    {"domains":[{"name":"home.arpa","mode":"wildcard","address":"192.168.1.20"}],
...    "records":[{"name":"nas.home.arpa","type":"A","value":"192.168.1.30","ptr":false},
...    {"name":"apps.home.arpa","type":"A","value":"192.168.1.40","ptr":false,"subdomains":true},
...    {"name":"apps.home.arpa","type":"AAAA","value":"fd00::40","ptr":false,"subdomains":true},
...    {"name":"git.apps.home.arpa","type":"A","value":"192.168.1.41","ptr":false},
...    {"name":"www.home.arpa","type":"CNAME","value":"nas.home.arpa","ptr":false}]}
# A fake upstream DNS server, off loopback so set-forwards accepts it, on a port that is not 53
${UPSTREAM_IP}    198.51.100.53
${FORWARDS}    {"forwards":[{"domain":"corp.example","servers":["198.51.100.53#5300"]},
...    {"domain":"1.168.192.in-addr.arpa","servers":["198.51.100.53#5300"]}]}
${WILDCARD_FORWARDS}    {"forwards":[{"domain":"corp.example","servers":["198.51.100.53#5300"]},
...    {"domain":"1.168.192.in-addr.arpa","servers":["198.51.100.53#5300"]},
...    {"domain":"ad.home.arpa","servers":["198.51.100.53#5300"]}]}
# Its zones. The ctl ones are forwarded by hand, each without one of the lines the module writes.
${UPSTREAM_CONF}    SEPARATOR=\n
...    server:
...    interface: 198.51.100.53@5300
...    do-ip6: no
...    username: ""
...    chroot: ""
...    directory: "/tmp"
...    pidfile: "/tmp/robot-upstream.pid"
...    use-syslog: no
...    logfile: ""
...    access-control: 0.0.0.0/0 allow
...    module-config: "iterator"
...    local-zone: "corp.example." static
...    local-data: "pub.corp.example. 300 IN A 198.51.100.10"
...    local-data: "dc1.corp.example. 300 IN A 192.168.1.30"
...    local-data: "short.corp.example. 5 IN A 198.51.100.21"
...    local-data: "second.corp.example. 5 IN A 198.51.100.22"
...    local-zone: "1.168.192.in-addr.arpa." static
...    local-data: "30.1.168.192.in-addr.arpa. 300 IN PTR dc1.corp.example."
...    local-zone: "ctl1.example." static
...    local-data: "pub.ctl1.example. 300 IN A 198.51.100.10"
...    local-zone: "ctl2.example." static
...    local-data: "dc.ctl2.example. 300 IN A 192.168.1.20"
...    local-zone: "2.168.192.in-addr.arpa." static
...    local-data: "10.2.168.192.in-addr.arpa. 300 IN PTR dc.ctl2.example."
...    local-zone: "ad.home.arpa." static
...    local-data: "dc1.ad.home.arpa. 300 IN A 192.168.1.10"
...    ${EMPTY}
# Cluster names: an override, so the checks do not depend on the metrics module, and a test route
${OVERRIDE_IP}    192.0.2.77
${ROUTE_HOST}    robot-autofill.example.org
${ROUTE_INSTANCE}    robotautofill1
${CONTROLS_CONF}    SEPARATOR=\n
...    server:
...    private-domain: "ctl1.example."
...    local-zone: "ctl1.example." transparent
...    domain-insecure: "ctl2.example."
...    local-zone: "ctl2.example." transparent
...    domain-insecure: "2.168.192.in-addr.arpa."
...    private-domain: "2.168.192.in-addr.arpa."
...    forward-zone:
...    name: "ctl1.example."
...    forward-addr: 198.51.100.53@5300
...    forward-zone:
...    name: "ctl2.example."
...    forward-addr: 198.51.100.53@5300
...    forward-zone:
...    name: "2.168.192.in-addr.arpa."
...    forward-addr: 198.51.100.53@5300
...    ${EMPTY}

*** Keywords ***

Last released image
    # The highest x.y.z tag of the repository. A release run tests such a tag, and it must not update to itself.
    ${repository}  ${tested} =    Evaluate    $IMAGE_URL.rsplit(':', 1)
    ${tag} =    Execute Command
    ...    podman search --list-tags --limit 1000 --format '{{.Tag}}' ${repository} | grep -E '^[0-9]+\\.[0-9]+\\.[0-9]+$' | grep -vxF -e '${tested}' | sort -V | tail -n 1
    Should Not Be Empty    ${tag.strip()}    msg=no release of ${repository} to update from
    RETURN    ${repository}:${tag.strip()}

Update the module to the tested image
    # force pulls and runs the update again even when the instance already has this tag
    ${output}  ${error}  ${rc} =    Execute Command
    ...    api-cli run update-module --data '{"force":true,"module_url":"${IMAGE_URL}","instances":["${module_id}"]}'
    ...    return_rc=True  return_stderr=True
    Should Be Equal As Integers    ${rc}  0    msg=${output}${error}

Run the restart hook
    # The core only logs a failed update hook, so its exit code shows only when it runs alone
    ${rc} =    Execute Command
    ...    runagent -m ${module_id} /home/${module_id}/.config/update-module.d/20restart
    ...    return_rc=True  return_stdout=False
    RETURN    ${rc}

Choose the node address
    ${config} =    Read configuration
    ${addresses} =    Evaluate    [a['address'] for a in $config['addresses']]
    Should Not Be Empty    ${addresses}
    # The address the runner reaches, so the client side cases can query it
    ${chosen} =    Evaluate    $NODE_ADDR if $NODE_ADDR in $addresses else $addresses[0]
    Set Global Variable    ${ip}    ${chosen}

Unbound server is active
    ${rc} =    Execute Command    runagent -m ${module_id} systemctl --user is-active --quiet unbound-server.service
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Services are active
    [Arguments]    ${instance}=${module_id}
    ${rc} =    Execute Command
    ...    runagent -m ${instance} systemctl --user is-active --quiet unbound.service unbound-server.service
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Services are not active
    [Arguments]    ${instance}=${module_id}
    FOR    ${unit}    IN    unbound.service    unbound-server.service
        ${rc} =    Execute Command
        ...    runagent -m ${instance} systemctl --user is-active --quiet ${unit}
        ...    return_rc=True  return_stdout=False
        Should Not Be Equal As Integers    ${rc}  0    msg=${unit} of ${instance} is active
    END

Services are not enabled
    FOR    ${unit}    IN    unbound.service    unbound-server.service
        ${rc} =    Execute Command
        ...    runagent -m ${module_id} systemctl --user is-enabled --quiet ${unit}
        ...    return_rc=True  return_stdout=False
        Should Not Be Equal As Integers    ${rc}  0    msg=${unit} is enabled
    END

Port 53 sockets
    # Only the protocol and local address columns: the other ones change between runs
    ${output} =    Execute Command    ss -Hlntu | awk '$5 ~ /:53$/ {print $1, $5}' | sort -u
    RETURN    ${output.strip()}

Port 53 is listening on the address
    ${sockets} =    Port 53 sockets
    ${lines} =    Evaluate    $sockets.splitlines()
    Should Contain    ${lines}    tcp ${ip}:53
    Should Contain    ${lines}    udp ${ip}:53

Port 53 is free on the address
    ${sockets} =    Port 53 sockets
    ${lines} =    Evaluate    $sockets.splitlines()
    Should Not Contain    ${lines}    tcp ${ip}:53
    Should Not Contain    ${lines}    udp ${ip}:53

Read configuration
    [Arguments]    ${instance}=${module_id}
    ${output}  ${rc} =    Execute Command    api-cli run module/${instance}/get-configuration --data '{}'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    ${config} =    Evaluate    json.loads($output)    modules=json
    RETURN    ${config}

Port 53 state of the address
    [Arguments]    ${instance}=${module_id}
    ${config} =    Read configuration    ${instance}
    ${states} =    Evaluate    [a['port_53'] for a in filter(lambda a, ip=$ip: a['address'] == ip, $config['addresses'])]
    Length Should Be    ${states}    1
    RETURN    ${states}[0]

Configure module
    [Arguments]    ${enabled}    ${listen_ip}    ${any_network}=false
    # Validation errors may come on either stream
    ${output}  ${error}  ${rc} =    Execute Command
    ...    api-cli run module/${module_id}/configure-module --data '{"enabled":${enabled},"listen_ip":"${listen_ip}","dns_any_network":${any_network}}'
    ...    return_rc=True  return_stderr=True
    RETURN    ${output}${error}    ${rc}

Enable on the address
    [Arguments]    ${any_network}=false
    ${output}  ${rc} =    Configure module    true    ${ip}    ${any_network}
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    Wait Until Keyword Succeeds    60s    2s    Services are active

Start a listener on the address
    # Root may bind 53. The redirects let the SSH command return at once.
    ${pid} =    Execute Command
    ...    nohup python3 -c 'import socket,time; t=socket.socket(); t.bind(("${ip}",53)); t.listen(); u=socket.socket(socket.AF_INET,socket.SOCK_DGRAM); u.bind(("${ip}",53)); time.sleep(600)' >/dev/null 2>&1 & echo $!
    Wait Until Keyword Succeeds    30s    2s    Port 53 is listening on the address
    RETURN    ${pid.strip()}

Stop the listener
    [Arguments]    ${pid}
    Execute Command    kill ${pid}
    Wait Until Keyword Succeeds    30s    2s    Port 53 is free on the address

Pod port bindings
    ${output}  ${rc} =    Execute Command    runagent -m ${module_id} podman pod inspect unbound
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    ${pod} =    Evaluate    json.loads($output)    modules=json
    # podman 4 returns an object, podman 5 a list of one
    ${pod} =    Evaluate    $pod[0] if isinstance($pod, list) else $pod
    RETURN    ${pod}[InfraConfig][PortBindings]

Unbound option
    [Arguments]    ${option}
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman exec unbound-server unbound-checkconf -o ${option}
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    RETURN    ${output.strip()}

DNS rich rules of the address
    ${output}  ${rc} =    Execute Command    firewall-cmd --list-rich-rules
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    ${rules} =    Evaluate
    ...    sorted(filter(lambda l, d='destination address="' + $ip + '"': 'port="53"' in l and d in l, map(str.strip, $output.splitlines())))
    RETURN    ${rules}

Port 53 is limited to private networks
    ${expected} =    Evaluate
    ...    sorted(itertools.starmap('rule family="{0}" source address="{1}" destination address="{2}" port port="53" protocol="{3}" accept'.format, itertools.product([$ip_family], filter(lambda n, v6=$ip_family == 'ipv6': (':' in n) == v6, $PRIVATE_NETWORKS), [$ip], ('tcp', 'udp'))))
    ...    modules=itertools
    ${rules} =    DNS rich rules of the address
    Should Be Equal    ${rules}    ${expected}
    ${output}  ${rc} =    Execute Command    runagent -m ${module_id} cat unbound.d/network.conf
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    ${networks} =    Evaluate
    ...    sorted(l.split()[1] for l in $output.splitlines() if l.strip().startswith('access-control:') and l.split()[2] == 'allow')
    # 169.254.1.2 is the source of the queries sent from the node itself, as pasta rewrites it
    Should Be Equal    ${networks}    ${{ sorted($PRIVATE_NETWORKS + ['169.254.1.2/32']) }}
    ${ratelimit} =    Unbound option    ip-ratelimit
    Should Be Equal    ${ratelimit}    0

Port 53 is open to any network
    ${expected} =    Evaluate
    ...    sorted(itertools.starmap('rule family="{0}" destination address="{1}" port port="53" protocol="{2}" accept'.format, itertools.product([$ip_family], [$ip], ('tcp', 'udp'))))
    ...    modules=itertools
    ${rules} =    DNS rich rules of the address
    Should Be Equal    ${rules}    ${expected}
    ${output}  ${rc} =    Execute Command    runagent -m ${module_id} cat unbound.d/network.conf
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Not Contain    ${output}    169.254.1.2
    ${ratelimit} =    Unbound option    ip-ratelimit
    Should Be Equal    ${ratelimit}    1000

Unbound answers with the AD flag
    # Sent by the Robot process, so the query comes from outside the node
    ${query} =    Evaluate    ${AD_QUERY}
    ${s} =    Evaluate    socket.socket(socket.AF_INET, socket.SOCK_DGRAM)    modules=socket
    TRY
        Evaluate    $s.settimeout(10)
        Evaluate    $s.sendto($query, ($ip, 53))
        ${answer} =    Evaluate    $s.recvfrom(4096)[0]
    FINALLY
        Evaluate    $s.close()
    END
    Should Be Equal As Integers    ${{ $answer[3] & 0x0f }}    0    msg=rcode is not NOERROR
    Should Be True    $answer[3] & 0x20    msg=the answer has no AD flag

Read health
    [Arguments]    ${instance}=${module_id}
    # The action output must match the schema the module ships, checked with the agent Python
    ${output}  ${error}  ${rc} =    Execute Command
    ...    api-cli run module/${instance}/get-health --data '{}' | /usr/local/agent/pyenv/bin/python3 -c 'import json,sys,jsonschema; d=json.load(sys.stdin); jsonschema.validate(d, json.load(open("/home/${instance}/.config/actions/get-health/validate-output.json"))); print(json.dumps(d))'
    ...    return_rc=True  return_stderr=True
    Should Be Equal As Integers    ${rc}  0    msg=${error}
    ${health} =    Evaluate    json.loads($output)    modules=json
    RETURN    ${health}

Health is fully checked
    ${health} =    Read health
    Should Be True    $health['unbound_server'] and $health['unbound_server']['running']    msg=unbound-server is not running
    Should Be Equal    ${health}[dns][dnssec]    ok
    Should Be Equal    ${health}[dns][outgoing_53]    ok
    Should Not Be Equal    ${health}[dns][trust_anchor_updated]    ${NONE}
    Should Be Equal    ${health}[listen_ip]    ${ip}

Health reports a DNSSEC failure
    ${health} =    Read health
    Should Be Equal    ${health}[dns][dnssec]    failure
    # The probe of outgoing 53 does not depend on the trust anchor
    Should Be Equal    ${health}[dns][outgoing_53]    ok

Break the trust anchor
    # A root DS with a wrong digest: Unbound cannot validate the root DNSKEY, so every signed name fails
    ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman exec --user 0 unbound-server sh -c 'cp -p /var/lib/unbound/root.key /var/lib/unbound/root.key.robot && echo ". IN DS 20326 8 2 0000000000000000000000000000000000000000000000000000000000000000" > /var/lib/unbound/root.key && unbound-control reload'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Restore the trust anchor
    # cp onto the file keeps its owner, and a missing copy leaves root.key alone
    Execute Command
    ...    runagent -m ${module_id} podman exec --user 0 unbound-server sh -c 'cp -p /var/lib/unbound/root.key.robot /var/lib/unbound/root.key && rm -f /var/lib/unbound/root.key.robot && unbound-control reload'

Health has a certificate
    ${health} =    Read health
    Should Not Be Equal    ${health}[certificate]    ${NONE}
    Should Be Equal    ${health}[certificate][error]    ${NONE}
    RETURN    ${health}[certificate]

Outgoing 53 is
    [Arguments]    ${expected}
    ${health} =    Read health
    Should Be Equal    ${health}[dns][outgoing_53]    ${expected}

Block outgoing 53 of the module user
    [Arguments]    ${ports}=53
    ${uid} =    Execute Command    id -u ${module_id}
    Execute Command    nft add table inet unbound_test
    Execute Command    nft add chain inet unbound_test out '{ type filter hook output priority 0; policy accept; }'
    ${rc} =    Execute Command
    ...    nft add rule inet unbound_test out meta skuid ${uid.strip()} meta l4proto { udp, tcp } th dport '{ ${ports} }' drop
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Unblock outgoing 53
    Execute Command    nft delete table inet unbound_test

Unbound logged the query of
    [Arguments]    ${client}
    ${output} =    Execute Command    runagent -m ${module_id} podman logs --since 5m unbound-server 2>&1
    Should Contain    ${output}    ${client} iana.org. A IN

Node local client gets an answer
    # Sent from the node itself, so the source is a node address, not the Robot process one
    ${query} =    Evaluate    ${AD_QUERY}
    ${hex} =    Evaluate    $query.hex()
    ${script} =    Set Variable
    ...    import socket; s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(10); s.sendto(bytes.fromhex("${hex}"), ("${ip}", 53)); print(s.recvfrom(4096)[0][3] & 15)
    ${output}  ${rc} =    Execute Command    python3 -c '${script}'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Be Equal As Integers    ${output}    0    msg=rcode ${output}, 0 is NOERROR and 5 is REFUSED

Remove the query log
    Execute Command    runagent -m ${module_id} rm -f unbound.d/zz-test.conf
    Execute Command    runagent -m ${module_id} systemctl --user restart unbound-server.service
    Wait Until Keyword Succeeds    60s    2s    Unbound server is active

Use the node local backup repository
    # A repository URL must be unique: reuse the node's one if it exists
    ${node} =    Execute Command    runagent -m ${module_id} printenv NODE_ID
    Set Suite Variable    ${module_node}    ${node.strip()}
    ${vpn} =    Execute Command    redis-cli hget node/${module_node}/vpn ip_address
    ${url} =    Set Variable    webdav:http://${vpn.strip()}:4694
    ${output} =    Execute Command    api-cli run cluster/list-backup-repositories --data '{}'
    ${repos} =    Evaluate    json.loads($output)    modules=json
    ${found} =    Evaluate    [r["id"] for r in $repos["repositories"] if r["url"] == "${url}"]
    IF    ${found}
        Set Suite Variable    ${repository}    ${found}[0]
        Set Suite Variable    ${repository_created}    ${FALSE}
    ELSE
        ${output} =    Execute Command
        ...    api-cli run cluster/add-backup-repository --data '{"provider":"cluster","name":"unbound-test","url":"${url}","password":"","parameters":{}}'
        ${out} =    Evaluate    json.loads($output)    modules=json
        Set Suite Variable    ${repository}    ${out}[id]
        Set Suite Variable    ${repository_created}    ${TRUE}
    END

Back up the module
    ${uuid} =    Execute Command    runagent -m ${module_id} printenv MODULE_UUID
    Set Suite Variable    ${module_uuid}    ${uuid.strip()}
    # run-backup skips a disabled backup, so enable it on a far schedule
    ${output}  ${rc} =    Execute Command
    ...    api-cli run cluster/add-backup --data '{"name":"unbound-test","instances":["${module_id}"],"repository":"${repository}","schedule":"*-12-31 03:17:00","retention":1,"enabled":true}'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    ${backup_id} =    Set Variable    ${output.strip()}
    ${rc} =    Execute Command    api-cli run cluster/run-backup --data '{"id":${backup_id}}'
    ...    return_rc=True  return_stdout=False
    # The snapshots stay in the repository, only the schedule goes
    Execute Command    api-cli run cluster/remove-backup --data '{"id":${backup_id}}'
    Should Be Equal As Integers    ${rc}  0
    ${output} =    Execute Command
    ...    api-cli run cluster/read-backup-snapshots --data '{"repository":"${repository}","path":"unbound/${module_uuid}"}'
    ${snapshots} =    Evaluate    json.loads($output)    modules=json
    Should Not Be Empty    ${snapshots}
    RETURN    ${snapshots}[-1][id]

Restore the module
    [Arguments]    ${snapshot}    ${replace}
    ${output}  ${rc} =    Execute Command
    ...    api-cli run cluster/restore-module --data '{"repository":"${repository}","path":"unbound/${module_uuid}","snapshot":"${snapshot}","node":${module_node},"replace":${replace}}'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    ${out} =    Evaluate    json.loads($output)    modules=json
    Set Global Variable    ${module_id}    ${out}[module_id]

Remove the backup repository if created
    IF    ${repository_created}
        Execute Command    api-cli run cluster/remove-backup-repository --data '{"id":"${repository}"}'
    END

Set local names
    [Arguments]    ${data}
    ${output}  ${error}  ${rc} =    Execute Command
    ...    api-cli run module/${module_id}/set-local-names --data '${data}'
    ...    return_rc=True  return_stderr=True
    RETURN    ${output}    ${error}    ${rc}

Save local names
    [Arguments]    ${data}
    ${output}  ${error}  ${rc} =    Set local names    ${data}
    Should Be Equal As Integers    ${rc}  0    msg=${output}${error}

Local names are refused with
    [Arguments]    ${data}    ${field}    ${error}
    ${output}  ${stderr}  ${rc} =    Set local names    ${data}
    # The agent exits 3 on validation-failed, with the error list on stdout
    Should Be Equal As Integers    ${rc}  3    msg=${output}${stderr}
    ${errors} =    Evaluate    json.loads($output)    modules=json
    ${found} =    Evaluate    list(filter(lambda e, f=$field, x=$error: e['field'] == f and e['error'] == x, $errors))
    Should Not Be Empty    ${found}    msg=no ${field} ${error} in ${output}

Read local names
    [Arguments]    ${instance}=${module_id}
    ${output}  ${rc} =    Execute Command    api-cli run module/${instance}/get-local-names --data '{}'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    ${names} =    Evaluate    json.loads($output)    modules=json
    RETURN    ${names}

Local names are
    [Arguments]    ${data}
    ${names} =    Read local names
    ${expected} =    Evaluate    json.loads($data)    modules=json
    # The order of the rows is not part of the contract
    ${key} =    Evaluate    lambda rows: sorted(rows, key=lambda r: json.dumps(r, sort_keys=True))    modules=json
    # The action returns the defaults of the wildcard keys, a row written without them gets them here
    ${fill_domains} =    Evaluate    lambda rows: [dict({'address6': ''} if r['mode'] == 'wildcard' else {}, **r) for r in rows]
    ${fill_records} =    Evaluate    lambda rows: [dict({'subdomains': False}, **r) for r in rows]
    Should Be Equal    ${{ $key($names['domains']) }}    ${{ $key($fill_domains($expected['domains'])) }}
    Should Be Equal    ${{ $key($names['records']) }}    ${{ $key($fill_records($expected['records'])) }}

Local query
    [Arguments]    ${query}    ${command}=drill
    # Inside the container, so the answer does not depend on the firewall or the runner network.
    # The query comes before the server: musl getopt stops at @127.0.0.1 and would drop -x.
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman exec unbound-server ${command} ${query} @127.0.0.1
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    ${rcode} =    Evaluate    re.search(r'rcode: (\\w+)', $output).group(1)    modules=re
    ${section} =    Evaluate    $output.split(';; ANSWER SECTION:')[1].split(';;')[0]
    ${answers} =    Evaluate    [(l.split()[3], ' '.join(l.split()[4:])) for l in $section.splitlines() if l.strip()]
    RETURN    ${rcode}    ${answers}

Query answers
    [Arguments]    ${query}    ${type}    ${value}
    ${rcode}  ${answers} =    Local query    ${query}
    Should Be Equal    ${rcode}    NOERROR
    Should Contain    ${answers}    ${{ ($type, $value) }}

Query answers in time
    [Arguments]    ${query}    ${type}    ${value}
    # An expired answer waits 1.8 s for a fresh one, drill alone would wait much longer
    ${rcode}  ${answers} =    Local query    ${query}    timeout 3 drill
    Should Be Equal    ${rcode}    NOERROR
    Should Contain    ${answers}    ${{ ($type, $value) }}

Query does not give
    [Arguments]    ${query}
    # With the server down the answer is SERVFAIL, or none in time
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman exec unbound-server timeout 3 drill ${query} @127.0.0.1
    ...    return_rc=True
    # 124 and 143 are the codes of a timeout, any other failure is a broken test
    Should Contain    ${{ [0, 124, 143] }}    ${rc}    msg=${output}
    IF    ${rc} == 0    Should Contain    ${output}    rcode: SERVFAIL

Query gives NXDOMAIN
    [Arguments]    ${query}
    ${rcode}  ${answers} =    Local query    ${query}
    Should Be Equal    ${rcode}    NXDOMAIN

Query answers from the Internet
    [Arguments]    ${query}    ${type}
    ${rcode}  ${answers} =    Local query    ${query}
    Should Be Equal    ${rcode}    NOERROR
    ${found} =    Evaluate    list(filter(lambda a, t=$type: a[0] == t, $answers))
    Should Not Be Empty    ${found}    msg=no ${type} in ${answers}

Unbound cache counts
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman exec unbound-server unbound-control stats_noreset
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    ${stats} =    Evaluate    dict(l.split('=', 1) for l in $output.splitlines() if '=' in l)
    RETURN    ${{ int($stats['msg.cache.count']) }}    ${{ int($stats['rrset.cache.count']) }}

Unbound cache holds
    [Arguments]    ${name}
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman exec unbound-server unbound-control dump_cache
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    ${found} =    Evaluate    list(filter(lambda l, n=$name + '.': l.startswith(n), $output.splitlines()))
    Should Not Be Empty    ${found}    msg=${name} is not in the cache

Run action
    [Arguments]    ${action}    ${data}={}
    # The output must match the schema the module ships, checked with the agent Python
    ${output}  ${error}  ${rc} =    Execute Command
    ...    api-cli run module/${module_id}/${action} --data '${data}' | /usr/local/agent/pyenv/bin/python3 -c 'import json,sys,jsonschema; d=json.load(sys.stdin); jsonschema.validate(d, json.load(open("/home/${module_id}/.config/actions/${action}/validate-output.json"))); print(json.dumps(d))'
    ...    return_rc=True  return_stderr=True
    Should Be Equal As Integers    ${rc}  0    msg=${error}
    ${result} =    Evaluate    json.loads($output)    modules=json
    RETURN    ${result}

Action is refused with
    [Arguments]    ${action}    ${data}    ${field}    ${error}
    ${output}  ${stderr}  ${rc} =    Execute Command
    ...    api-cli run module/${module_id}/${action} --data '${data}'
    ...    return_rc=True  return_stderr=True
    # The agent exits 3 on validation-failed, with the error list on stdout
    Should Be Equal As Integers    ${rc}  3    msg=${output}${stderr}
    ${errors} =    Evaluate    json.loads($output)    modules=json
    ${found} =    Evaluate    list(filter(lambda e, f=$field, x=$error: e['field'] == f and e['error'] == x, $errors))
    Should Not Be Empty    ${found}    msg=no ${field} ${error} in ${output}

Lookup
    [Arguments]    ${name}    ${type}
    ${result} =    Run action    lookup    {"name":"${name}","type":"${type}"}
    RETURN    ${result}

Lookup tells
    [Arguments]    ${name}    ${type}    ${source}    ${dnssec}
    ${result} =    Lookup    ${name}    ${type}
    Should Be Equal    ${result}[source]    ${source}
    Should Be Equal    ${result}[dnssec]    ${dnssec}
    Should Be True    isinstance($result['query_time_ms'], int)    msg=${result}
    RETURN    ${result}

Lookup answers
    [Arguments]    ${name}    ${type}    ${source}    ${dnssec}    ${value}
    ${result} =    Lookup tells    ${name}    ${type}    ${source}    ${dnssec}
    Should Be Equal    ${result}[rcode]    NOERROR
    ${values} =    Evaluate    list(map(lambda a: a['value'], $result['answers']))
    Should Contain    ${values}    ${value}

Unbound stat
    [Arguments]    ${key}
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman exec unbound-server unbound-control stats_noreset
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    ${stats} =    Evaluate    dict(l.split('=', 1) for l in $output.splitlines() if '=' in l)
    RETURN    ${{ int($stats[$key]) }}

Unbound cache lacks
    [Arguments]    ${name}
    # Only the A rows: a flush keeps the DNSSEC key rows of the name
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman exec unbound-server unbound-control dump_cache
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    ${found} =    Evaluate    list(filter(lambda l, n=$name + '.': l.split()[:1] == [n] and l.split()[3:4] == ['A'] or l.startswith('msg ' + n + ' IN A '), $output.splitlines()))
    Should Be Empty    ${found}    msg=${name} is still in the cache

Unbound server instance
    ${started} =    Execute Command
    ...    runagent -m ${module_id} podman inspect -f '{{.State.StartedAt}}' unbound-server
    ${invocation} =    Execute Command
    ...    runagent -m ${module_id} systemctl --user show -p InvocationID unbound-server.service
    RETURN    ${started.strip()} ${invocation.strip()}

Unbound server image
    ${image}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman inspect -f '{{.ImageName}}' unbound-server
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    RETURN    ${image.strip()}

Set forwards
    [Arguments]    ${data}
    ${output}  ${error}  ${rc} =    Execute Command
    ...    api-cli run module/${module_id}/set-forwards --data '${data}'
    ...    return_rc=True  return_stderr=True
    RETURN    ${output}    ${error}    ${rc}

Save forwards
    [Arguments]    ${data}
    ${output}  ${error}  ${rc} =    Set forwards    ${data}
    Should Be Equal As Integers    ${rc}  0    msg=${output}${error}

Forwards are refused with
    [Arguments]    ${data}    ${field}    ${error}
    ${output}  ${stderr}  ${rc} =    Set forwards    ${data}
    Should Be Equal As Integers    ${rc}  3    msg=${output}${stderr}
    ${errors} =    Evaluate    json.loads($output)    modules=json
    ${found} =    Evaluate    list(filter(lambda e, f=$field, x=$error: e['field'] == f and e['error'] == x, $errors))
    Should Not Be Empty    ${found}    msg=no ${field} ${error} in ${output}

Forwards are
    [Arguments]    ${data}    ${instance}=${module_id}
    # The action output must match the schema the module ships
    ${output}  ${error}  ${rc} =    Execute Command
    ...    api-cli run module/${instance}/get-forwards --data '{}' | /usr/local/agent/pyenv/bin/python3 -c 'import json,sys,jsonschema; d=json.load(sys.stdin); jsonschema.validate(d, json.load(open("/home/${instance}/.config/actions/get-forwards/validate-output.json"))); print(json.dumps(d))'
    ...    return_rc=True  return_stderr=True
    Should Be Equal As Integers    ${rc}  0    msg=${error}
    ${forwards} =    Evaluate    json.loads($output)['forwards']    modules=json
    ${expected} =    Evaluate    json.loads($data)['forwards']    modules=json
    ${key} =    Evaluate    lambda rows: sorted(rows, key=lambda r: r['domain'])
    Should Be Equal    ${{ $key($forwards) }}    ${{ $key($expected) }}

Write a module file
    [Arguments]    ${path}    ${text}
    # Base64 keeps the quotes and newlines of the text out of the shell
    ${encoded} =    Evaluate    base64.b64encode($text.encode()).decode()    modules=base64
    ${rc} =    Execute Command    runagent -m ${module_id} sh -c 'echo ${encoded} | base64 -d > ${path}'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Reload Unbound
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman exec unbound-server unbound-control reload
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0    msg=${output}

Fake upstream answers
    # From the unbound-server container, the same path as a forwarded query
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman exec unbound-server drill -p 5300 pub.corp.example @${UPSTREAM_IP}
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    Should Contain    ${output}    198.51.100.10

Start the fake upstream
    # An Unbound of the module image, on a dummy address of the node
    ${rc} =    Execute Command
    ...    ip link add robotdns type dummy && ip addr add ${UPSTREAM_IP}/32 dev robotdns && ip link set robotdns up
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    Write a module file    robot-upstream.conf    ${UPSTREAM_CONF}
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} sh -c 'podman run -d --replace --name robot-upstream --pull=never --network host --entrypoint /usr/sbin/unbound -v "$PWD/robot-upstream.conf:/etc/robot-upstream.conf:Z" "$UNBOUND_SERVER_IMAGE" -d -c /etc/robot-upstream.conf'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    Wait Until Keyword Succeeds    30s    2s    Fake upstream answers
    Write a module file    unbound.d/zz-robot.conf    ${CONTROLS_CONF}
    Reload Unbound

Remove the fake upstream
    Execute Command    runagent -m ${module_id} podman rm -f robot-upstream
    Execute Command    runagent -m ${module_id} rm -f robot-upstream.conf unbound.d/zz-robot.conf
    Execute Command    runagent -m ${module_id} podman exec unbound-server unbound-control reload
    Execute Command    ip link del robotdns

Query gives the rcode
    [Arguments]    ${query}    ${expected}
    ${rcode}  ${answers} =    Local query    ${query}
    Should Be Equal    ${rcode}    ${expected}

Query gives an empty answer
    [Arguments]    ${query}
    ${rcode}  ${answers} =    Local query    ${query}
    Should Be Equal    ${rcode}    NOERROR
    Should Be Empty    ${answers}

Restore local names and forwards
    Save local names    ${LOCAL_NAMES}
    Save forwards    ${FORWARDS}
    Remove the fake upstream

Query has no address
    [Arguments]    ${query}
    ${rcode}  ${answers} =    Local query    ${query}
    ${found} =    Evaluate    list(filter(lambda a: a[0] == 'A', $answers))
    Should Be Empty    ${found}    msg=${rcode} ${answers}

Node of the module
    ${node} =    Execute Command    runagent -m ${module_id} printenv NODE_ID
    RETURN    ${node.strip()}

Default Traefik
    ${node} =    Node of the module
    ${traefik} =    Execute Command    redis-cli get node/${node}/default_instance/traefik
    Should Not Be Empty    ${traefik.strip()}
    RETURN    ${traefik.strip()}

Read cluster names
    # The action output must match the schema the module ships
    ${output}  ${error}  ${rc} =    Execute Command
    ...    api-cli run module/${module_id}/get-cluster-names --data '{}' | /usr/local/agent/pyenv/bin/python3 -c 'import json,sys,jsonschema; d=json.load(sys.stdin); jsonschema.validate(d, json.load(open("/home/${module_id}/.config/actions/get-cluster-names/validate-output.json"))); print(json.dumps(d))'
    ...    return_rc=True  return_stderr=True
    Should Be Equal As Integers    ${rc}  0    msg=${error}
    ${names} =    Evaluate    json.loads($output)    modules=json
    RETURN    ${names}

Set cluster names
    [Arguments]    ${data}
    ${output}  ${error}  ${rc} =    Execute Command
    ...    api-cli run module/${module_id}/set-cluster-names --data '${data}'
    ...    return_rc=True  return_stderr=True
    RETURN    ${output}    ${error}    ${rc}

Save cluster names
    [Arguments]    ${exclusions}=[]    ${autofill}=true
    ${node} =    Node of the module
    ${output}  ${error}  ${rc} =    Set cluster names
    ...    {"exclusions":${exclusions},"node_overrides":[{"node_id":${node},"address":"${OVERRIDE_IP}"}],"autofill_enabled":${autofill}}
    Should Be Equal As Integers    ${rc}  0    msg=${output}${error}

Refresh cluster names
    [Arguments]    @{args}
    # Inside one string, @{args} would be the list text: join the words by hand
    ${line} =    Evaluate    ' '.join(['refresh-cluster-names'] + list($args))
    ${output}  ${error}  ${rc} =    Execute Command    runagent -m ${module_id} ${line}
    ...    return_rc=True  return_stderr=True
    # The script never fails, a warning tells a refresh that kept the last names
    Should Be Equal As Integers    ${rc}  0    msg=${error}
    RETURN    ${error}

Local conf
    ${conf}  ${rc} =    Execute Command    runagent -m ${module_id} cat unbound.d/local.conf
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    RETURN    ${conf}

Local conf has the name
    [Arguments]    ${name}    ${address}=${OVERRIDE_IP}
    ${conf} =    Local conf
    Should Contain    ${conf}    "${name}. 300 IN A ${address}"

Local conf lacks the name
    [Arguments]    ${name}    ${address}=${OVERRIDE_IP}
    ${conf} =    Local conf
    Should Not Contain    ${conf}    "${name}. 300 IN A ${address}"

Journal shows a refresh since
    [Arguments]    ${since}
    ${count} =    Execute Command    journalctl --since @${since} --no-pager | grep -c 'cluster names refreshed'
    Should Be True    int($count) > 0    msg=no refresh in the journal since ${since}

Journal shows a completed handler since
    [Arguments]    ${since}    ${event}
    ${count} =    Execute Command
    ...    journalctl --since @${since} --no-pager | grep 'agent@${module_id}' | grep -c 'Handler of ${event} exited with status "completed"'
    Should Be True    int($count) > 0    msg=no completed handler of ${event} since ${since}

Journal of the module shows since
    [Arguments]    ${since}    ${text}
    ${count} =    Execute Command
    ...    journalctl --since @${since} --no-pager | grep 'agent@${module_id}' | grep -c '${text}'
    Should Be True    int($count) > 0    msg=no "${text}" in the journal of ${module_id} since ${since}

Journal of the module lacks since
    [Arguments]    ${since}    ${text}
    ${count} =    Execute Command
    ...    journalctl --since @${since} --no-pager | grep 'agent@${module_id}' | grep -c '${text}'
    Should Be Equal As Integers    ${count}    0    msg="${text}" in the journal of ${module_id} since ${since}

Wait for the running refreshes to end
    # An earlier event may still be refreshing, its lines must stay before the returned time
    Wait Until Keyword Succeeds    60s    2s    No refresh is running
    Sleep    1s
    ${since} =    Execute Command    date +%s
    RETURN    ${since.strip()}

No refresh is running
    ${output}  ${rc} =    Execute Command    pgrep -u ${module_id} -f refresh-cluster-names    return_rc=True
    Should Be Equal As Integers    ${rc}    1    msg=refresh-cluster-names still runs: ${output}

Publish a LDAP service change
    [Arguments]    ${source}
    ${node} =    Node of the module
    ${output}  ${rc} =    Execute Command
    ...    redis-cli publish module/${source}/event/service-ldap-changed '{"domain":"robot.test","node":${node},"key":"module/${source}/srv/tcp/ldap"}'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}    0    msg=${output}

Node main address
    ${names} =    Read cluster names
    ${node} =    Node of the module
    ${node_row} =    Evaluate    [n for n in filter(lambda n, i=int($node): n['node_id'] == i, $names['nodes'])]
    Length Should Be    ${node_row}    1
    RETURN    ${node_row}[0]

Add the test route
    ${traefik} =    Default Traefik
    ${output}  ${rc} =    Execute Command
    ...    api-cli run module/${traefik}/set-route --data '{"instance":"${ROUTE_INSTANCE}","url":"http://127.0.0.1:9","host":"${ROUTE_HOST}","lets_encrypt":false,"http2https":false}'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0    msg=${output}

Delete the test route
    ${traefik} =    Default Traefik
    Execute Command    api-cli run module/${traefik}/delete-route --data '{"instance":"${ROUTE_INSTANCE}"}'

Node FQDN
    ${names} =    Read cluster names
    ${node} =    Node of the module
    ${fqdn} =    Evaluate    [n['fqdn'] for n in filter(lambda n, i=int($node): n['node_id'] == i, $names['nodes'])]
    Length Should Be    ${fqdn}    1
    RETURN    ${fqdn}[0]

Grant list actions on the cluster back
    Execute Command    api-cli run cluster/grant-actions --data '[{"action":"list-*","to":"reader","on":"cluster"}]'
    Refresh cluster names

Prometheus units
    [Arguments]    ${metrics}
    ${units} =    Execute Command
    ...    runagent -m ${metrics} systemctl --user list-units --plain --no-legend --type=service 'prometheus*' | awk '{print $1}'
    RETURN    ${units.split()}

Start Prometheus again
    [Arguments]    ${metrics}    @{units}
    IF    $metrics
        Execute Command    runagent -m ${metrics} systemctl --user start @{units}
        Save cluster names
        Wait Until Keyword Succeeds    120s    10s    Node address is known
    END

Node address is known
    Refresh cluster names
    ${names} =    Read cluster names
    ${node} =    Node of the module
    ${known} =    Evaluate    [n['known'] for n in filter(lambda n, i=int($node): n['node_id'] == i, $names['nodes'])]
    Should Be Equal    ${known}    ${{ [True] }}

Configure DoT
    [Arguments]    ${fields}    ${any_network}=false
    # Validation errors may come on either stream
    ${output}  ${error}  ${rc} =    Execute Command
    ...    api-cli run module/${module_id}/configure-module --data '{"enabled":true,"listen_ip":"${ip}","dns_any_network":${any_network},${fields}}'
    ...    return_rc=True  return_stderr=True
    RETURN    ${output}${error}    ${rc}

DoT is refused with
    [Arguments]    ${fields}    ${error}
    ${output}  ${rc} =    Configure DoT    ${fields}
    Should Not Be Equal As Integers    ${rc}  0
    Should Contain    ${output}    ${error}

Module environment value
    [Arguments]    ${name}
    ${value} =    Execute Command    runagent -m ${module_id} printenv ${name}
    RETURN    ${value.strip()}

DoT is saved as
    [Arguments]    ${dot_enabled}    ${lets_encrypt}
    ${value} =    Module environment value    DOT_ENABLED
    Should Be Equal    ${value}    ${dot_enabled}
    ${value} =    Module environment value    TRAEFIK_LETS_ENCRYPT
    Should Be Equal    ${value}    ${lets_encrypt}

Set the DoT environment
    [Arguments]    ${doh_enabled}=False
    # Let's Encrypt is bypassed: the saved values stand for a granted request, and the
    # certificate comes from the upload. configure-module asks Traefik only when they change.
    ${rc} =    Execute Command
    ...    runagent -m ${module_id} python3 -c 'import agent; agent.mset_env({"TRAEFIK_HOST": "${DOT_HOST}", "TRAEFIK_LETS_ENCRYPT": "True", "DOT_ENABLED": "True", "DOH_ENABLED": "${doh_enabled}"})'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Port 853 state of the address
    ${config} =    Read configuration
    ${states} =    Evaluate    [a['port_853'] for a in filter(lambda a, ip=$ip: a['address'] == ip, $config['addresses'])]
    Length Should Be    ${states}    1
    RETURN    ${states}[0]

Port 853 sockets
    ${output} =    Execute Command    ss -Hlnt | awk '$4 ~ /:853$/ {print $4}' | sort -u
    RETURN    ${output.strip()}

Port 853 is listening on the address
    ${sockets} =    Port 853 sockets
    Should Contain    ${sockets.splitlines()}    ${ip}:853

Port 853 is free on the address
    ${sockets} =    Port 853 sockets
    Should Not Contain    ${sockets.splitlines()}    ${ip}:853

Start a 853 listener on the address
    # TCP only, like DoT
    ${pid} =    Execute Command
    ...    nohup python3 -c 'import socket,time; t=socket.socket(); t.bind(("${ip}",853)); t.listen(); time.sleep(600)' >/dev/null 2>&1 & echo $!
    Wait Until Keyword Succeeds    30s    2s    Port 853 is listening on the address
    RETURN    ${pid.strip()}

Stop the 853 listener
    [Arguments]    ${pid}
    Execute Command    kill ${pid}
    Wait Until Keyword Succeeds    30s    2s    Port 853 is free on the address

Allow self-signed uploads to Traefik
    ${traefik} =    Default Traefik
    ${rc} =    Execute Command
    ...    runagent -m ${traefik} python3 -c 'import agent; agent.set_env("UPLOAD_CERTIFICATE_VERIFY_TYPE", "selfsign")'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    Set Global Variable    ${dot_traefik}    ${traefik}

Upload a test certificate
    # A new key each time, so each upload has a new serial and fires certificate-changed
    ${dir} =    Execute Command    mktemp -d
    ${dir} =    Set Variable    ${dir.strip()}
    ${output}  ${rc} =    Execute Command
    ...    openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj /CN=${DOT_HOST} -addext subjectAltName=DNS:${DOT_HOST} -keyout ${dir}/server.key -out ${dir}/server.pem 2>&1
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    ${pem} =    Execute Command    cat ${dir}/server.pem
    ${serial} =    Execute Command    openssl x509 -noout -serial -in ${dir}/server.pem
    ${data} =    Execute Command
    ...    printf '{"certFile":"%s","keyFile":"%s"}' "$(base64 -w0 ${dir}/server.pem)" "$(base64 -w0 ${dir}/server.key)"
    Execute Command    rm -rf ${dir}
    ${output}  ${rc} =    Execute Command    api-cli run module/${dot_traefik}/upload-certificate --data '${data}'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    Set Global Variable    ${dot_cert}    ${pem}
    RETURN    ${serial.strip()}

Remove the test certificate
    IF    $dot_traefik
        Execute Command
        ...    api-cli run module/${dot_traefik}/delete-certificate --data '{"type":"custom","path":"custom_certificates/${DOT_HOST}.crt"}'
        Execute Command    runagent -m ${dot_traefik} python3 -c 'import agent; agent.unset_env("UPLOAD_CERTIFICATE_VERIFY_TYPE")'
    END

Served DoT serial
    # Options before the address: the command line is read by the node shell
    ${output} =    Execute Command
    ...    openssl s_client -connect ${ip}:853 -servername ${DOT_HOST} </dev/null 2>/dev/null | openssl x509 -noout -serial
    RETURN    ${output.strip()}

DoT serves the serial
    [Arguments]    ${serial}
    ${served} =    Served DoT serial
    Should Be Equal    ${served}    ${serial}

DoT answers with the AD flag
    # Sent by the Robot process over TLS, the test certificate is the only trusted CA
    ${query} =    Evaluate    ${AD_QUERY}
    ${ctx} =    Evaluate    ssl.create_default_context(cadata=$dot_cert)    modules=ssl
    ${tls} =    Evaluate
    ...    $ctx.wrap_socket(socket.create_connection(($ip, 853), timeout=10), server_hostname=$DOT_HOST)
    ...    modules=socket
    TRY
        Evaluate    $tls.sendall(len($query).to_bytes(2, 'big') + $query)
        ${answer} =    Evaluate    $tls.recv(65535)[2:]
    FINALLY
        Evaluate    $tls.close()
    END
    Should Be Equal As Integers    ${{ $answer[3] & 0x0f }}    0    msg=rcode is not NOERROR
    Should Be True    $answer[3] & 0x20    msg=the answer has no AD flag

DoT rich rules of the address
    ${output}  ${rc} =    Execute Command    firewall-cmd --list-rich-rules
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    ${rules} =    Evaluate
    ...    sorted(filter(lambda l, d='destination address="' + $ip + '"': 'port="853"' in l and d in l, map(str.strip, $output.splitlines())))
    RETURN    ${rules}

Port 853 is limited to private networks
    ${expected} =    Evaluate
    ...    sorted(itertools.starmap('rule family="{0}" source address="{1}" destination address="{2}" port port="853" protocol="tcp" accept'.format, itertools.product([$ip_family], filter(lambda n, v6=$ip_family == 'ipv6': (':' in n) == v6, $PRIVATE_NETWORKS), [$ip])))
    ...    modules=itertools
    ${rules} =    DoT rich rules of the address
    Should Be Equal    ${rules}    ${expected}

Port 853 is open to any network
    ${expected} =    Create List    rule family="${ip_family}" destination address="${ip}" port port="853" protocol="tcp" accept
    ${rules} =    DoT rich rules of the address
    Should Be Equal    ${rules}    ${expected}

DoH route
    [Arguments]    ${traefik}=${EMPTY}
    # Default Traefik reads the node from the module: pass it once the module is removed
    IF    not $traefik
        ${traefik} =    Default Traefik
    END
    ${output}  ${rc} =    Execute Command    api-cli run module/${traefik}/get-route --data '{"instance":"${module_id}"}'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    ${route} =    Evaluate    json.loads($output)    modules=json
    RETURN    ${route}

DoH request
    [Arguments]    ${method}    ${address}=127.0.0.1
    # Sent on the node to Traefik on address, the test certificate is the only trusted CA
    ${query} =    Evaluate    ${DOH_QUERY}
    ${dns} =    Evaluate    base64.urlsafe_b64encode($query).rstrip(b'=').decode()    modules=base64
    ${body} =    Evaluate    base64.b64encode($query).decode()    modules=base64
    ${dir} =    Execute Command    mktemp -d
    ${dir} =    Set Variable    ${dir.strip()}
    Execute Command    printf '%s\\n' '${dot_cert}' > ${dir}/ca.pem
    IF    $method == 'POST'
        Execute Command    echo ${body} | base64 -d > ${dir}/query
        ${status} =    Execute Command
        ...    curl -sS --max-time 10 --resolve ${DOT_HOST}:443:${address} --cacert ${dir}/ca.pem -o ${dir}/answer -w '\%{http_code} \%{content_type}' -H 'content-type: application/dns-message' --data-binary @${dir}/query https://${DOT_HOST}/dns-query
    ELSE
        ${status} =    Execute Command
        ...    curl -sS --max-time 10 --resolve ${DOT_HOST}:443:${address} --cacert ${dir}/ca.pem -o ${dir}/answer -w '\%{http_code} \%{content_type}' 'https://${DOT_HOST}/dns-query?dns=${dns}'
    END
    ${answer} =    Execute Command    base64 -w0 ${dir}/answer
    Execute Command    rm -rf ${dir}
    ${answer} =    Evaluate    base64.b64decode($answer)    modules=base64
    RETURN    ${status.strip()}    ${answer}

DoH answers
    [Arguments]    ${method}    ${address}=127.0.0.1
    ${status}  ${answer} =    DoH request    ${method}    ${address}
    Should Be Equal    ${status}    200 application/dns-message
    Should Be Equal As Integers    ${{ $answer[3] & 0x0f }}    0    msg=rcode is not NOERROR
    Should Be True    int.from_bytes($answer[6:8], 'big') > 0    msg=the answer has no record

DoH is refused by Traefik
    ${status}  ${answer} =    DoH request    GET
    Should Start With    ${status}    403

DoH is not served
    ${status}  ${answer} =    DoH request    GET
    Should Not Start With    ${status}    200

Pod source addresses
    # The addresses of the default route interface, which pasta copies into the pod
    ${output} =    Execute Command
    ...    runagent -m ${module_id} python3 -c 'import unbound_net; print(" ".join(unbound_net.pod_addresses()))'
    ${sources} =    Evaluate    $output.split()
    Should Not Be Empty    ${sources}
    RETURN    ${sources}

Unbound logged the DoH query from
    [Arguments]    ${sources}
    ${logged} =    Execute Command
    ...    runagent -m ${module_id} podman logs --since 5m unbound-server 2>&1 | grep 'nlnetlabs.nl. A IN'
    Log    Unbound saw the DoH query as: ${logged}    console=True
    ${seen} =    Evaluate    re.findall(r'info: (\\S+) nlnetlabs\\.nl\\. A IN', $logged)    modules=re
    Should Not Be Empty    ${seen}
    Should Be True    all(map(lambda a, s=$sources: a in s, $seen))    msg=${seen} is not in ${sources}

DoH is saved as
    [Arguments]    ${doh_enabled}
    ${value} =    Module environment value    DOH_ENABLED
    Should Be Equal    ${value}    ${doh_enabled}

Connection is refused
    [Arguments]    ${address}    ${port}
    # From the node, with any source address the node owns
    ${rc} =    Execute Command
    ...    timeout 5 python3 -c 'import socket,sys; socket.create_connection((sys.argv[1], int(sys.argv[2])), timeout=3)' ${address} ${port}
    ...    return_rc=True  return_stdout=False  return_stderr=False
    Should Not Be Equal As Integers    ${rc}  0    msg=${address}:${port} accepts connections on the node
    # From the Robot process, outside the node
    Run Keyword And Expect Error    *
    ...    Evaluate    socket.create_connection(($address, int($port)), timeout=3).close()    modules=socket

Set module environment
    [Arguments]    ${key}    ${value}
    ${rc} =    Execute Command
    ...    runagent -m ${module_id} python3 -c 'import agent; agent.set_env("${key}", "${value}")'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Module environment
    [Arguments]    ${key}
    ${value} =    Execute Command    runagent -m ${module_id} printenv ${key}
    RETURN    ${value.strip()}

Advanced settings data
    [Arguments]    ${fields}
    # The current values of the pod settings, so the save changes only the advanced switches
    ${config} =    Read configuration
    ${any_network} =    Evaluate    'true' if $config['dns_any_network'] else 'false'
    RETURN    {"enabled":true,"listen_ip":"${ip}","dns_any_network":${any_network},${fields}}

Save advanced settings
    [Arguments]    ${fields}
    ${data} =    Advanced settings data    ${fields}
    ${output}  ${error}  ${rc} =    Execute Command
    ...    api-cli run module/${module_id}/configure-module --data '${data}'
    ...    return_rc=True  return_stderr=True
    Should Be Equal As Integers    ${rc}  0    msg=${output}${error}

Advanced settings are refused with
    [Arguments]    ${fields}    ${field}    ${error}
    ${data} =    Advanced settings data    ${fields}
    Action is refused with    configure-module    ${data}    ${field}    ${error}

Query a unique name
    [Arguments]    ${prefix}
    # The answer does not matter, only the query line in the log
    ${epoch} =    Evaluate    int(time.time())    modules=time
    ${name} =    Set Variable    ${prefix}-${epoch}.example.org
    Execute Command    runagent -m ${module_id} podman exec unbound-server drill ${name} @127.0.0.1
    RETURN    ${name}

Journal count since
    [Arguments]    ${since}    ${text}
    ${count} =    Execute Command    journalctl --since @${since} --no-pager | grep -c '${text}'
    RETURN    ${{ int($count or 0) }}

Journal shows the query since
    [Arguments]    ${since}    ${name}
    ${count} =    Journal count since    ${since}    ${name}. A IN
    Should Be True    ${count} > 0    msg=no query of ${name} in the journal since ${since}

Running Unbound option
    [Arguments]    ${option}
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman exec unbound-server unbound-control get_option ${option}
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    RETURN    ${output.strip()}
