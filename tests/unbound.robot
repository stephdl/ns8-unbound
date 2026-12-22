*** Settings ***
Library    SSHLibrary
Suite Teardown    Run Keywords    Remove the fake upstream    AND    Remove the test certificate

*** Variables ***
${ADMIN_USER}    admin
${ADMIN_PASSWORD}    Nethesis,1234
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
Login to cluster-admin
    New Page    https://${NODE_ADDR}/cluster-admin/
    Fill Text    text="Username"    ${ADMIN_USER}
    Click    button >> text="Continue"
    Fill Text    text="Password"    ${ADMIN_PASSWORD}
    Click    button >> text="Log in"
    Wait For Elements State    css=#main-content    visible    timeout=10s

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
    ${uid} =    Execute Command    id -u ${module_id}
    Execute Command    nft add table inet unbound_test
    Execute Command    nft add chain inet unbound_test out '{ type filter hook output priority 0; policy accept; }'
    ${rc} =    Execute Command
    ...    nft add rule inet unbound_test out meta skuid ${uid.strip()} meta l4proto { udp, tcp } th dport 53 drop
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
    [Arguments]    ${query}
    # Inside the container, so the answer does not depend on the firewall or the runner network.
    # The query comes before the server: musl getopt stops at @127.0.0.1 and would drop -x.
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman exec unbound-server drill ${query} @127.0.0.1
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
    Set Suite Variable    ${dot_traefik}    ${traefik}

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
    Set Suite Variable    ${dot_cert}    ${pem}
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

*** Test Cases ***
Check if unbound is installed correctly
    ${baseline} =    Port 53 sockets
    Set Global Variable    ${port53_baseline}    ${baseline}
    ${output}  ${rc} =    Execute Command    add-module ${IMAGE_URL} 1
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    &{output} =    Evaluate    ${output}
    Set Global Variable    ${module_id}    ${output.module_id}

Module image limits the node to one instance
    # The core checks max-per-node only in the Software Center, so the test reads the label
    ${label} =    Execute Command
    ...    podman image inspect --format '{{index .Labels "org.nethserver.max-per-node"}}' ${IMAGE_URL}
    Should Be Equal As Strings    ${label.strip()}    1

No service starts at install
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} systemctl --user is-active unbound.service
    ...    return_rc=True
    Should Not Be Equal As Strings    ${output.strip()}    active
    ${now} =    Port 53 sockets
    Should Be Equal    ${now}    ${port53_baseline}

Check if the module has the cluster grants
    ${label} =    Execute Command
    ...    podman image inspect --format '{{index .Labels "org.nethserver.authorizations"}}' ${IMAGE_URL}
    ${grants} =    Evaluate    $label.split()
    # One Traefik grant: the core keeps a single role per agent, so a reader grant on any Traefik
    # next to fulladm on the node one would replace it in no fixed order. fulladm holds list-routes.
    FOR    ${grant}    IN    cluster:reader    traefik@any:fulladm    samba@any:reader
        Should Contain    ${grants}    ${grant}
    END
    Should Not Contain    ${grants}    traefik@any:reader
    ${traefik} =    Default Traefik
    ${role} =    Execute Command    redis-cli hget roles/module/${module_id} cluster
    Should Be Equal    ${role.strip()}    reader
    ${role} =    Execute Command    redis-cli hget roles/module/${module_id} module/${traefik}
    Should Be Equal    ${role.strip()}    fulladm

Check if auto-fill is on after install
    ${config} =    Read configuration
    Should Be Equal    ${config}[autofill_enabled]    ${TRUE}
    ${value} =    Execute Command    runagent -m ${module_id} printenv AUTOFILL_ENABLED
    Should Be Equal    ${value.strip()}    True
    ${rc} =    Execute Command    runagent -m ${module_id} systemctl --user is-enabled --quiet cluster-names.timer
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Check if get-cluster-names lists the node
    Refresh cluster names
    ${names} =    Read cluster names
    ${node} =    Node of the module
    ${ids} =    Evaluate    [n['node_id'] for n in $names['nodes']]
    Should Contain    ${ids}    ${{ int($node) }}
    Should Be Equal    ${names}[autofill_enabled]    ${TRUE}

Check if get-health reports a disabled module
    ${health} =    Read health
    Should Be Equal    ${health}[enabled]    ${FALSE}
    Should Be Equal    ${health}[unbound_server]    ${NONE}
    Should Be Equal    ${health}[dns][dnssec]    ${NONE}
    Should Be Equal    ${health}[dns][outgoing_53]    ${NONE}

Take screenshots
    [Tags]    ui
    Import Library    Browser
    New Browser    chromium    headless=True
    New Context    ignoreHTTPSErrors=True
    Login to cluster-admin
    Go To    https://${NODE_ADDR}/cluster-admin/#/apps/${module_id}
    Wait For Elements State    iframe >>> h2 >> text="Status"    visible    timeout=10s
    Sleep    5s
    Take Screenshot    filename=${OUTPUT DIR}/browser/screenshot/1._Status.png
    Go To    https://${NODE_ADDR}/cluster-admin/#/apps/${module_id}?page=settings
    Wait For Elements State    iframe >>> h2 >> text="Settings"    visible    timeout=10s
    Sleep    5s
    Take Screenshot    filename=${OUTPUT DIR}/browser/screenshot/2._Settings.png
    Go To    https://${NODE_ADDR}/cluster-admin/#/apps/${module_id}?page=about
    Wait For Elements State    iframe >>> h2 >> text="About"    visible    timeout=10s
    Wait For Elements State    iframe >>> text=Unbound 1.    visible    timeout=10s
    Take Screenshot    filename=${OUTPUT DIR}/browser/screenshot/3._About.png
    Go To    https://${NODE_ADDR}/cluster-admin/#/apps/${module_id}?page=local-names
    Wait For Elements State    iframe >>> h2 >> text="Local names"    visible    timeout=10s
    # Cluster names may fill the Records tab, so its empty state is not waited for
    Wait For Elements State    iframe >>> text="Cluster nodes"    visible    timeout=10s
    Sleep    5s
    Take Screenshot    filename=${OUTPUT DIR}/browser/screenshot/4._Local_names.png
    Go To    https://${NODE_ADDR}/cluster-admin/#/apps/${module_id}?page=forwarding
    Wait For Elements State    iframe >>> h2 >> text="Forwarding"    visible    timeout=10s
    Wait For Elements State    iframe >>> text="No forward yet"    visible    timeout=10s
    Take Screenshot    filename=${OUTPUT DIR}/browser/screenshot/5._Forwarding.png
    Go To    https://${NODE_ADDR}/cluster-admin/#/apps/${module_id}?page=local-names&view=cluster
    Wait For Elements State    iframe >>> h2 >> text="Local names"    visible    timeout=10s
    Wait For Elements State    iframe >>> text="Fill names from the cluster"    visible    timeout=10s
    Sleep    5s
    Take Screenshot    filename=${OUTPUT DIR}/browser/screenshot/6._Cluster_nodes.png
    Go To    https://${NODE_ADDR}/cluster-admin/#/apps/${module_id}?page=tools
    Wait For Elements State    iframe >>> h2 >> text="Tools"    visible    timeout=10s
    Wait For Elements State    iframe >>> text="Flush the cache"    visible    timeout=10s
    Take Screenshot    filename=${OUTPUT DIR}/browser/screenshot/7._Tools.png
    Close Browser

Check if get-configuration lists the node addresses
    ${config} =    Read configuration
    Should Be Equal    ${config}[enabled]    ${FALSE}
    ${addresses} =    Evaluate    [a['address'] for a in $config['addresses']]
    Should Not Be Empty    ${addresses}
    # The address the runner reaches, so the client side cases can query it
    ${chosen} =    Evaluate    $NODE_ADDR if $NODE_ADDR in $addresses else $addresses[0]
    Set Global Variable    ${ip}    ${chosen}
    ${state} =    Port 53 state of the address
    Should Be Equal    ${state}    free

Check if a busy address is refused
    ${pid} =    Start a listener on the address
    ${state} =    Port 53 state of the address
    Should Be Equal    ${state}    in_use
    ${output}  ${rc} =    Configure module    true    ${ip}
    Should Not Be Equal As Integers    ${rc}  0
    Should Contain    ${output}    port_53_in_use
    ${config} =    Read configuration
    Should Be Equal    ${config}[enabled]    ${FALSE}
    [Teardown]    Stop the listener    ${pid}

Check if set-local-names refuses invalid input
    Local names are refused with
    ...    {"domains":[],"records":[{"name":"nas.lan.local","type":"A","value":"192.168.1.10","ptr":true}]}
    ...    records.0.name    local_domain_refused
    Local names are refused with
    ...    {"domains":[{"name":"lan.local","mode":"closed"}],"records":[]}
    ...    domains.0.name    local_domain_refused
    Local names are refused with
    ...    {"domains":[],"records":[{"name":"nas.home.arpa","type":"A","value":"192.168.1.10","ptr":true},{"name":"printer.home.arpa","type":"A","value":"192.168.1.300","ptr":true}]}
    ...    records.1.value    invalid_ipv4
    Local names are refused with
    ...    {"domains":[],"records":[{"name":"files.home.arpa","type":"A","value":"192.168.1.20","ptr":true},{"name":"files.home.arpa","type":"CNAME","value":"www.example.com","ptr":false}]}
    ...    records.1.name    cname_not_alone

Check if set-local-names refuses invalid wildcards
    Local names are refused with
    ...    {"domains":[],"records":[{"name":"a.home.arpa","type":"CNAME","value":"b.example","ptr":false,"subdomains":true}]}
    ...    records.0.subdomains    subdomains_on_cname
    Local names are refused with
    ...    {"domains":[],"records":[{"name":"apps.home.arpa","type":"A","value":"192.168.1.40","ptr":false,"subdomains":true},{"name":"apps.home.arpa","type":"A","value":"192.168.1.41","ptr":false,"subdomains":true}]}
    ...    records.1.name    duplicate_wildcard
    Local names are refused with
    ...    {"domains":[{"name":"home.arpa","mode":"wildcard","address":"192.168.1.300"}],"records":[]}
    ...    domains.0.address    invalid_ipv4

Check if local names are saved while disabled
    ${config} =    Read configuration
    Should Be Equal    ${config}[enabled]    ${FALSE}
    Save local names    ${LOCAL_NAMES}
    Local names are    ${LOCAL_NAMES}
    ${output}  ${rc} =    Execute Command    runagent -m ${module_id} cat dns.json
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    ${state} =    Evaluate    json.loads($output)    modules=json
    Should Be Equal As Integers    ${state}[version]    1
    ${rc} =    Execute Command    runagent -m ${module_id} test -s unbound.d/local.conf
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Check if set-forwards refuses invalid input
    Forwards are refused with
    ...    {"forwards":[{"domain":"corp.example","servers":["fd00::1"]}]}
    ...    forwards.0.servers    ipv6_server_refused
    Forwards are refused with
    ...    {"forwards":[{"domain":"corp.example","servers":["127.0.0.1"]}]}
    ...    forwards.0.servers    loopback_server_refused
    Forwards are refused with
    ...    {"forwards":[{"domain":"corp.example","servers":["198.51.100.53#70000"]}]}
    ...    forwards.0.servers    invalid_port
    Forwards are refused with
    ...    {"forwards":[{"domain":"corp.example","servers":["dns.example"]}]}
    ...    forwards.0.servers    invalid_server
    Forwards are refused with
    ...    {"forwards":[{"domain":"corp.example","servers":["198.51.100.53"]},{"domain":"Corp.Example.","servers":["198.51.100.54"]}]}
    ...    forwards.1.domain    duplicate_forward
    # home.arpa is a local domain since the previous test
    Forwards are refused with
    ...    {"forwards":[{"domain":"home.arpa","servers":["198.51.100.53"]}]}
    ...    forwards.0.domain    forward_is_local_domain
    Forwards are refused with
    ...    {"forwards":[{"domain":"lan.local","servers":["198.51.100.53"]}]}
    ...    forwards.0.domain    local_domain_refused

Check if lookup refuses invalid names
    Action is refused with    lookup    {"name":"bad_name!","type":"A"}    name    invalid_name
    Action is refused with    lookup    {"name":"printer.local","type":"A"}    name    local_domain_refused
    Action is refused with    flush-cache    {"name":"bad_name!"}    name    invalid_name
    Action is refused with    flush-cache    {"name":"printer.local"}    name    local_domain_refused
    # The module is disabled here, so a valid name finds no server
    Action is refused with    lookup    {"name":"www.iana.org","type":"A"}    name    server_not_running
    Action is refused with    flush-cache    {"all":true}    all    server_not_running
    # The schema refuses a type outside its list
    ${output}  ${stderr}  ${rc} =    Execute Command
    ...    api-cli run module/${module_id}/lookup --data '{"name":"www.iana.org","type":"ANY"}'
    ...    return_rc=True  return_stderr=True
    Should Not Be Equal As Integers    ${rc}  0

Check if forwards are saved while disabled
    ${config} =    Read configuration
    Should Be Equal    ${config}[enabled]    ${FALSE}
    Save forwards    ${FORWARDS}
    Forwards are    ${FORWARDS}
    # set-forwards keeps the local names
    Local names are    ${LOCAL_NAMES}
    ${output}  ${rc} =    Execute Command    runagent -m ${module_id} cat unbound.d/local.conf
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Contain    ${output}    forward-addr: 198.51.100.53@5300

Check if unbound can be configured
    Enable on the address

Check if a free address is accepted
    ${config} =    Read configuration
    Should Be Equal    ${config}[enabled]    ${TRUE}
    Should Be Equal    ${config}[listen_ip]    ${ip}
    Wait Until Keyword Succeeds    30s    2s    Port 53 is listening on the address
    ${ports} =    Pod port bindings
    Should Be Equal    ${{ sorted($ports) }}    ${{ ['53/tcp', '53/udp'] }}
    ${bindings} =    Evaluate    sorted((b['HostIp'], b['HostPort']) for v in $ports.values() for b in v)
    Should Be Equal    ${bindings}    ${{ [($ip, '53'), ($ip, '53')] }}
    ${state} =    Port 53 state of the address
    Should Be Equal    ${state}    in_use_by_module

Check if get-health reports a healthy resolver
    Wait Until Keyword Succeeds    90s    5s    Health is fully checked
    # DoT and DoH are off, so there is no certificate to read
    ${health} =    Read health
    Should Be Equal    ${health}[certificate]    ${NONE}

Check if get-health reports blocked outgoing 53
    Block outgoing 53 of the module user
    # Four probes of 3 s each per root server pair, so the verdict takes about 12 s
    Wait Until Keyword Succeeds    60s    5s    Outgoing 53 is    blocked
    [Teardown]    Run Keywords    Unblock outgoing 53
    ...    AND    Wait Until Keyword Succeeds    90s    5s    Outgoing 53 is    ok

Check if get-health reports a DNSSEC failure with a broken trust anchor
    Break the trust anchor
    # The answers of the signed names are cached for a while, the reload dropped them
    Wait Until Keyword Succeeds    90s    5s    Health reports a DNSSEC failure
    [Teardown]    Run Keywords    Restore the trust anchor
    ...    AND    Wait Until Keyword Succeeds    120s    5s    Health is fully checked

Unbound server keeps root.key across a restart
    Wait Until Keyword Succeeds    60s    2s    Unbound server is active
    ${rc} =    Execute Command    runagent -m ${module_id} podman exec unbound-server test -s /var/lib/unbound/root.key
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    # The entrypoint recreates root.key when it is missing, so only the marker proves the volume persists
    ${rc} =    Execute Command    runagent -m ${module_id} podman exec unbound-server touch /var/lib/unbound/persist-marker
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    ${rc} =    Execute Command    runagent -m ${module_id} systemctl --user restart unbound-server.service
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    Wait Until Keyword Succeeds    60s    2s    Unbound server is active
    ${rc} =    Execute Command    runagent -m ${module_id} podman exec unbound-server test -e /var/lib/unbound/persist-marker
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    ${rc} =    Execute Command    runagent -m ${module_id} podman exec unbound-server test -s /var/lib/unbound/root.key
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Check if a save again keeps the module running
    Enable on the address
    Wait Until Keyword Succeeds    30s    2s    Port 53 is listening on the address
    ${state} =    Port 53 state of the address
    Should Be Equal    ${state}    in_use_by_module

Check if a closed domain answers its records
    # The names were saved while disabled, so this also proves the start reads them
    Wait Until Keyword Succeeds    30s    2s    Query answers    nas.home.arpa A    A    192.168.1.10
    Query answers    nas.home.arpa AAAA    AAAA    fd00::10
    Query gives NXDOMAIN    zz.home.arpa A

Check if lookup tells a local record
    Wait Until Keyword Succeeds    30s    2s    Lookup answers    nas.home.arpa    A    local    insecure    192.168.1.10
    Lookup answers    NAS.home.arpa.    AAAA    local    insecure    fd00::10
    # A name of a closed domain with no record
    ${result} =    Lookup tells    zz.home.arpa    A    local    insecure
    Should Be Equal    ${result}[rcode]    NXDOMAIN

Check if an open domain falls through to the Internet
    Query answers    test.iana.org A    A    192.0.2.10
    Wait Until Keyword Succeeds    60s    5s    Query answers from the Internet    www.iana.org A    A

Check if lookup tells recursion and DNSSEC states
    ${result} =    Wait Until Keyword Succeeds    60s    5s    Lookup tells    www.iana.org    A    recursion    secure
    Should Be Equal    ${result}[rcode]    NOERROR
    Should Not Be Empty    ${result}[answers]
    ${result} =    Wait Until Keyword Succeeds    60s    5s    Lookup tells    dnssec-failed.org    A    recursion    bogus
    Should Be Equal    ${result}[rcode]    SERVFAIL
    Should Be Empty    ${result}[answers]

Check if a PTR answers for a private record address
    Query answers    -x 192.168.1.10    PTR    nas.home.arpa.
    Query answers    -x fd00::10    PTR    nas.home.arpa.
    # PTR off: the default empty zone of 10.in-addr.arpa answers
    Query gives NXDOMAIN    -x 10.0.0.5

Check if an edit keeps the cache
    FOR    ${name}    IN    iana.org    nlnetlabs.nl    example.com
        Wait Until Keyword Succeeds    60s    5s    Query answers from the Internet    ${name} A    A
    END
    ${msg_before}  ${rrset_before} =    Unbound cache counts
    ${instance_before} =    Unbound server instance
    Save local names    ${LOCAL_NAMES_EDITED}
    Wait Until Keyword Succeeds    30s    2s    Query answers    printer.home.arpa A    A    10.0.0.6
    ${msg_after}  ${rrset_after} =    Unbound cache counts
    Should Be True    ${msg_after} > 0 and ${msg_after} >= ${msg_before}    msg=msg.cache.count ${msg_before} then ${msg_after}
    Should Be True    ${rrset_after} > 0 and ${rrset_after} >= ${rrset_before}    msg=rrset.cache.count ${rrset_before} then ${rrset_after}
    Unbound cache holds    iana.org
    ${instance_after} =    Unbound server instance
    Should Be Equal    ${instance_after}    ${instance_before}    msg=unbound-server was restarted

Check if flush of one name keeps the others
    FOR    ${name}    IN    example.com    nlnetlabs.nl
        Wait Until Keyword Succeeds    60s    5s    Query answers from the Internet    ${name} A    A
    END
    Unbound cache holds    example.com
    Unbound cache holds    nlnetlabs.nl
    ${result} =    Run action    flush-cache    {"name":"Example.COM."}
    Should Be Equal    ${result}[flushed]    example.com
    Unbound cache lacks    example.com
    Unbound cache holds    nlnetlabs.nl

Check if flush all empties the cache without a restart
    ${queries_before} =    Unbound stat    total.num.queries
    ${instance_before} =    Unbound server instance
    ${result} =    Run action    flush-cache    {"all":true}
    Should Be Equal    ${result}[flushed]    all
    Unbound cache lacks    example.com
    Unbound cache lacks    nlnetlabs.nl
    ${instance_after} =    Unbound server instance
    Should Be Equal    ${instance_after}    ${instance_before}    msg=unbound-server was restarted
    # The statistics are not reset, a reload would do it
    ${queries_after} =    Unbound stat    total.num.queries
    Should Be True    ${queries_after} >= ${queries_before}    msg=total.num.queries ${queries_before} then ${queries_after}

Check if get-statistics counts queries
    ${stats} =    Run action    get-statistics
    Should Be Equal    ${stats}[running]    ${TRUE}
    Should Be True    $stats['queries'] > 0    msg=${stats}
    Should Be True    $stats['hit_rate'] is not None and 0 <= $stats['hit_rate'] <= 1    msg=${stats}
    Should Be True    $stats['rate_limited'] >= 0    msg=${stats}
    # A reload resets the counters
    Reload Unbound
    ${after} =    Run action    get-statistics
    Should Be True    $after['queries'] < $stats['queries']    msg=${stats} then ${after}

Check if a forwarded private domain answers despite DNSSEC
    [Setup]    Start the fake upstream
    Wait Until Keyword Succeeds    30s    2s    Query answers    pub.corp.example A    A    198.51.100.10
    # Without domain-insecure the validator finds that example. does not exist
    Query gives the rcode    pub.ctl1.example A    SERVFAIL

Check if lookup tells a forward
    Wait Until Keyword Succeeds    30s    2s    Lookup answers    dc1.corp.example    A    forward    insecure    192.168.1.30

Check if a forwarded domain keeps its private answers
    Query answers    dc1.corp.example A    A    192.168.1.30
    # Without private-domain the private address is dropped
    Query has no address    dc.ctl2.example A

Check if a forwarded RFC 1918 reverse zone is not hidden
    # .30, because LOCAL_NAMES gives 192.168.1.10 a local PTR
    Query answers    -x 192.168.1.30    PTR    dc1.corp.example.
    # Without the transparent zone the default empty zone answers
    Query gives NXDOMAIN    -x 192.168.2.10

Check if set-local-names keeps the forwards
    Save local names    ${LOCAL_NAMES}
    Forwards are    ${FORWARDS}
    Wait Until Keyword Succeeds    30s    2s    Query answers    dc1.corp.example A    A    192.168.1.30
    Local names are refused with
    ...    {"domains":[{"name":"corp.example","mode":"closed"}],"records":[]}
    ...    domains.0.name    domain_is_forwarded
    [Teardown]    Remove the fake upstream

Check if a wildcard domain answers the table
    # No forwards here: the upstream is gone, and a forward of the 192.168.1 reverse zone would answer SERVFAIL
    Save forwards    {"forwards":[]}
    Save local names    ${WILDCARD_NAMES}
    Local names are    ${WILDCARD_NAMES}
    Wait Until Keyword Succeeds    30s    2s    Query answers    home.arpa A    A    192.168.1.20
    Query answers    anything.home.arpa A    A    192.168.1.20
    Query answers    a.b.c.home.arpa A    A    192.168.1.20
    Query answers    nas.home.arpa A    A    192.168.1.30
    Query gives NXDOMAIN    x.nas.home.arpa A
    Query gives an empty answer    x.home.arpa AAAA
    Query gives NXDOMAIN    -x 192.168.1.20

Check if a record wildcard answers IPv6 and its exceptions
    Query answers    x.apps.home.arpa A    A    192.168.1.40
    Query answers    x.apps.home.arpa AAAA    AAAA    fd00::40
    Query answers    apps.home.arpa AAAA    AAAA    fd00::40
    Query answers    git.apps.home.arpa A    A    192.168.1.41
    Query answers    www.home.arpa A    A    192.168.1.30
    Query gives NXDOMAIN    -x 192.168.1.40

Check if a forwarded sub-domain of a wildcard domain answers from the forward target
    [Setup]    Start the fake upstream
    Save forwards    ${WILDCARD_FORWARDS}
    Wait Until Keyword Succeeds    30s    2s    Query answers    dc1.ad.home.arpa A    A    192.168.1.10
    Query gives NXDOMAIN    nope.ad.home.arpa A
    Query answers    other.home.arpa A    A    192.168.1.20
    [Teardown]    Restore local names and forwards

Check if an override sets the address of the cluster names
    Save cluster names
    ${names} =    Read cluster names
    ${node} =    Node of the module
    ${override} =    Evaluate    [n['address'] for n in filter(lambda n, i=int($node): n['node_id'] == i, $names['nodes'])]
    Should Be Equal    ${override}    ${{ [$OVERRIDE_IP] }}
    ${fqdn} =    Node FQDN
    # Without the metrics module the node has no FQDN
    IF    $fqdn
        Wait Until Keyword Succeeds    30s    2s    Query answers    ${fqdn} A    A    ${OVERRIDE_IP}
    END
    ${output}  ${error}  ${rc} =    Set cluster names
    ...    {"exclusions":[],"node_overrides":[{"node_id":${node},"address":"127.0.0.1"}]}
    Should Be Equal As Integers    ${rc}  3    msg=${output}${error}
    ${errors} =    Evaluate    json.loads($output)    modules=json
    ${found} =    Evaluate    list(filter(lambda e: e['field'] == 'node_overrides.0.address' and e['error'] == 'loopback_address_refused', $errors))
    Should Not Be Empty    ${found}    msg=${output}

Check if a Traefik route adds its name without a restart
    ${msg_before}  ${rrset_before} =    Unbound cache counts
    ${instance_before} =    Unbound server instance
    Add the test route
    # The hosts-changed event refreshes the names, no action of the module is called
    Wait Until Keyword Succeeds    60s    2s    Query answers    ${ROUTE_HOST} A    A    ${OVERRIDE_IP}
    ${instance_after} =    Unbound server instance
    Should Be Equal    ${instance_after}    ${instance_before}    msg=unbound-server was restarted
    ${msg_after}  ${rrset_after} =    Unbound cache counts
    Should Be True    ${msg_after} >= ${msg_before}    msg=msg.cache.count ${msg_before} then ${msg_after}
    Should Be True    ${rrset_after} >= ${rrset_before}    msg=rrset.cache.count ${rrset_before} then ${rrset_after}

Check if lookup tells a cluster name
    Wait Until Keyword Succeeds    30s    2s    Lookup answers    ${ROUTE_HOST}    A    cluster    insecure    ${OVERRIDE_IP}

Check if module-removed leaves out the routes of the removed module
    # A real module-removed of the route instance would make Traefik delete the route too,
    # so the skip is checked with the script, while the route still exists in Traefik
    Local conf has the name    ${ROUTE_HOST}
    Refresh cluster names    --skip-module    ${ROUTE_INSTANCE}
    Local conf lacks the name    ${ROUTE_HOST}
    Refresh cluster names
    Local conf has the name    ${ROUTE_HOST}
    # The event runs the handler: a module with no route leaves the names as they are
    ${node} =    Node of the module
    ${since} =    Execute Command    date +%s
    Execute Command    redis-cli publish cluster/event/module-removed '{"module":"robotgone1","node":${node}}'
    Wait Until Keyword Succeeds    60s    2s    Journal shows a completed handler since    ${since.strip()}    cluster/event/module-removed
    # The handler read the module field and passed it to the script
    Journal of the module shows since    ${since.strip()}    the routes of module robotgone1 are left out
    Local conf has the name    ${ROUTE_HOST}
    [Teardown]    Run Keywords    Refresh cluster names    AND    Local conf has the name    ${ROUTE_HOST}

Check if fqdn-changed refreshes the names
    ${node} =    Node of the module
    ${since} =    Execute Command    date +%s
    Execute Command    redis-cli publish node/${node}/event/fqdn-changed '{"node":${node}}'
    Wait Until Keyword Succeeds    60s    2s    Journal shows a refresh since    ${since.strip()}

Check if a manual record and an exclusion win over a cluster name
    ${data} =    Evaluate    json.dumps(dict(json.loads($LOCAL_NAMES), records=json.loads($LOCAL_NAMES)['records'] + [{'name': $ROUTE_HOST, 'type': 'A', 'value': '192.0.2.88', 'ptr': False}]))    modules=json
    Save local names    ${data}
    Wait Until Keyword Succeeds    30s    2s    Query answers    ${ROUTE_HOST} A    A    192.0.2.88
    Local conf lacks the name    ${ROUTE_HOST}
    Save local names    ${LOCAL_NAMES}
    Wait Until Keyword Succeeds    30s    2s    Query answers    ${ROUTE_HOST} A    A    ${OVERRIDE_IP}
    Save cluster names    ["${ROUTE_HOST}"]
    Local conf lacks the name    ${ROUTE_HOST}
    ${names} =    Read cluster names
    ${excluded} =    Evaluate    [n['excluded'] for n in filter(lambda n, h=$ROUTE_HOST: n['name'] == h, $names['names'])]
    Should Be Equal    ${excluded}    ${{ [True] }}
    [Teardown]    Run Keywords    Save local names    ${LOCAL_NAMES}    AND    Save cluster names

Check if auto-fill off removes the cluster names
    ${instance_before} =    Unbound server instance
    Save cluster names    autofill=false
    Local conf lacks the name    ${ROUTE_HOST}
    ${config} =    Read configuration
    Should Be Equal    ${config}[autofill_enabled]    ${FALSE}
    Save cluster names
    Local conf has the name    ${ROUTE_HOST}
    ${instance_after} =    Unbound server instance
    Should Be Equal    ${instance_after}    ${instance_before}    msg=unbound-server was restarted
    [Teardown]    Save cluster names

Check if a failed list-nodes keeps cluster-names.json
    # Same data, other bytes: a refresh that succeeds writes the file again
    ${text} =    Execute Command    runagent -m ${module_id} cat cluster-names.json
    ${compact} =    Evaluate    json.dumps(json.loads($text))    modules=json
    Write a module file    cluster-names.json    ${compact}
    ${before} =    Execute Command    runagent -m ${module_id} sha256sum cluster-names.json
    ${output}  ${rc} =    Execute Command
    ...    api-cli run cluster/revoke-actions --data '[{"action":"list-*","to":"reader","on":"cluster"}]'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    ${error} =    Refresh cluster names
    Should Contain    ${error}    WARNING
    ${after} =    Execute Command    runagent -m ${module_id} sha256sum cluster-names.json
    Should Be Equal    ${after}    ${before}
    [Teardown]    Grant list actions on the cluster back

Check if a node without metrics keeps its last address
    # Set first, the teardown reads them even after a skip
    @{units} =    Create List
    ${metrics} =    Execute Command    redis-cli get cluster/default_instance/metrics
    ${metrics} =    Set Variable    ${metrics.strip()}
    Skip If    not $metrics    No metrics instance: list-nodes cannot report 127.0.0.1 on purpose
    ${before} =    Node main address
    Skip If    not $before['known']    The metrics have no address of the node yet
    ${units} =    Prometheus units    ${metrics}
    Skip If    not $units    No Prometheus unit in ${metrics}
    Execute Command    runagent -m ${metrics} systemctl --user stop @{units}
    # list-nodes now gives 127.0.0.1 and no FQDN: the last FQDN and address of the node are kept
    Refresh cluster names
    ${after} =    Node main address
    Should Be Equal    ${after}[known]    ${TRUE}
    Should Be Equal    ${after}[main_ip]    ${before}[main_ip]
    Should Be Equal    ${after}[fqdn]    ${before}[fqdn]
    ${output}  ${error}  ${rc} =    Set cluster names    {"exclusions":[],"node_overrides":[]}
    Should Be Equal As Integers    ${rc}  0    msg=${output}${error}
    Local conf has the name    ${ROUTE_HOST}    ${before}[main_ip]
    [Teardown]    Start Prometheus again    ${metrics}    @{units}

Check if get-forwards has no automatic forward without Samba
    ${output}  ${error}  ${rc} =    Execute Command
    ...    api-cli run module/${module_id}/get-forwards --data '{}' | /usr/local/agent/pyenv/bin/python3 -c 'import json,sys,jsonschema; d=json.load(sys.stdin); jsonschema.validate(d, json.load(open("/home/${module_id}/.config/actions/get-forwards/validate-output.json"))); print(json.dumps(d))'
    ...    return_rc=True  return_stderr=True
    Should Be Equal As Integers    ${rc}  0    msg=${error}
    ${forwards} =    Evaluate    json.loads($output)    modules=json
    Should Be Empty    ${forwards}[automatic_forwards]

Check if deleting the route removes its name
    Delete the test route
    Wait Until Keyword Succeeds    60s    2s    Local conf lacks the name    ${ROUTE_HOST}
    [Teardown]    Run Keywords    Delete the test route    AND    Save cluster names

Check if Unbound listens on 53 with system buffers
    ${value} =    Unbound option    so-sndbuf
    Should Be Equal    ${value}    0
    ${value} =    Unbound option    so-rcvbuf
    Should Be Equal    ${value}    0
    ${value} =    Unbound option    interface
    Should End With    ${value}    @53

Check if port 53 is limited to private networks by default
    ${config} =    Read configuration
    Should Be Equal    ${config}[dns_any_network]    ${FALSE}
    Port 53 is limited to private networks

Check if any network removes the source restriction
    Enable on the address    true
    ${config} =    Read configuration
    Should Be Equal    ${config}[dns_any_network]    ${TRUE}
    Port 53 is open to any network
    Enable on the address    false
    Port 53 is limited to private networks

Check if a LAN client gets the ad flag
    [Setup]    Enable on the address    true
    Wait Until Keyword Succeeds    60s    5s    Unbound answers with the AD flag
    [Teardown]    Enable on the address    false

Check if Unbound sees the real client address
    [Setup]    Enable on the address    true
    ${client} =    Execute Command    echo $SSH_CLIENT
    ${client} =    Evaluate    $client.split()[0]
    ${rc} =    Execute Command
    ...    runagent -m ${module_id} sh -c 'printf "server:\\n\\tlog-queries: yes\\n" > unbound.d/zz-test.conf'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    ${rc} =    Execute Command    runagent -m ${module_id} systemctl --user restart unbound-server.service
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    Wait Until Keyword Succeeds    60s    2s    Unbound server is active
    Wait Until Keyword Succeeds    60s    5s    Unbound answers with the AD flag
    Wait Until Keyword Succeeds    30s    5s    Unbound logged the query of    ${client}
    [Teardown]    Run Keywords    Remove the query log    AND    Enable on the address    false

Check if a node-local client gets an answer in private mode
    [Setup]    Enable on the address    false
    ${rc} =    Execute Command
    ...    runagent -m ${module_id} sh -c 'printf "server:\\n\\tlog-queries: yes\\n" > unbound.d/zz-test.conf'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    ${rc} =    Execute Command    runagent -m ${module_id} systemctl --user restart unbound-server.service
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    Wait Until Keyword Succeeds    60s    2s    Unbound server is active
    Wait Until Keyword Succeeds    60s    5s    Node local client gets an answer
    # Pasta rewrites the source to 169.254.1.2 only when the address is on the default route interface
    ${sources} =    Pod source addresses
    ${expected} =    Set Variable If    $ip in $sources    169.254.1.2    ${ip}
    Log    Unbound should see the node-local query from: ${expected}    console=True
    Wait Until Keyword Succeeds    30s    5s    Unbound logged the query of    ${expected}
    [Teardown]    Remove the query log

Check if DoT is refused without Let's Encrypt
    DoT is refused with    "host":"${DOT_HOST}","lets_encrypt":false,"dot_enabled":true    dot_requires_lets_encrypt
    # Let's Encrypt without a host name is refused on the host field
    DoT is refused with    "host":"","lets_encrypt":true    invalid_host
    DoT is saved as    False    False

Check if DoH is refused without Let's Encrypt
    DoT is refused with    "host":"${DOT_HOST}","lets_encrypt":false,"doh_enabled":true    doh_requires_lets_encrypt
    DoH is saved as    False
    ${route} =    DoH route
    Should Be Empty    ${route}

Check if a busy 853 is refused
    ${pid} =    Start a 853 listener on the address
    ${state} =    Port 853 state of the address
    Should Be Equal    ${state}    in_use
    # Checked before the certificate request, so Let's Encrypt is not reached
    DoT is refused with    "host":"${DOT_HOST}","lets_encrypt":true,"dot_enabled":true    port_853_in_use
    DoT is saved as    False    False
    [Teardown]    Stop the 853 listener    ${pid}

Check if a failed Let's Encrypt request is refused
    # The test name has no public suffix, so Let's Encrypt refuses it
    DoT is refused with    "host":"${DOT_HOST}","lets_encrypt":true,"dot_enabled":true    lets_encrypt_failed
    DoT is saved as    False    False
    ${host} =    Module environment value    TRAEFIK_HOST
    Should Be Empty    ${host}
    Services are active
    Port 53 is listening on the address

Check if DoT serves a test certificate
    Allow self-signed uploads to Traefik
    ${serial} =    Upload a test certificate
    Set the DoT environment
    # Any network, so the runner reaches 853. The DoT fields are left out, so the saved ones are kept.
    Enable on the address    true
    DoT is saved as    True    True
    Wait Until Keyword Succeeds    60s    2s    Port 853 is listening on the address
    Wait Until Keyword Succeeds    60s    5s    DoT answers with the AD flag
    DoT serves the serial    ${serial}
    ${ports} =    Pod port bindings
    Should Be Equal    ${{ sorted($ports) }}    ${{ ['53/tcp', '53/udp', '853/tcp'] }}
    ${bindings} =    Evaluate    sorted((b['HostIp'], b['HostPort']) for b in $ports['853/tcp'])
    Should Be Equal    ${bindings}    ${{ [($ip, '853')] }}
    ${sockets} =    Port 853 sockets
    Should Be Equal    ${sockets}    ${ip}:853
    ${state} =    Port 853 state of the address
    Should Be Equal    ${state}    in_use_by_module
    ${config} =    Read configuration
    Should Be Equal    ${config}[host]    ${DOT_HOST}
    Should Be Equal    ${config}[lets_encrypt]    ${TRUE}
    Should Be Equal    ${config}[dot_enabled]    ${TRUE}

Check if get-health reports the served DoT certificate
    ${certificate} =    Wait Until Keyword Succeeds    60s    5s    Health has a certificate
    Should Be Equal    ${certificate}[service]    dot
    Should Be Equal    ${certificate}[host]    ${DOT_HOST}
    Should Be Equal As Integers    ${certificate}[port]    853
    Should Contain    ${certificate}[issuer]    CN = ${DOT_HOST}
    # Self-signed, and valid for 2 days only
    Should Be Equal    ${certificate}[lets_encrypt]    ${FALSE}
    Should Be Equal    ${certificate}[expires_soon]    ${TRUE}
    Should Be True    0 <= $certificate['days_left'] <= 2    msg=${certificate}

Check if DoH answers through Traefik
    # Any network, as the DoT case left it, so the node loopback passes the route
    ${output}  ${rc} =    Configure DoT    "doh_enabled":true    true
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    DoH is saved as    True
    ${port} =    Module environment value    TCP_PORT
    ${route} =    DoH route
    Should Be Equal    ${route}[url]    h2c://127.0.0.1:${port}
    Should Be Equal    ${route}[path]    /dns-query
    Should Be Equal    ${route}[host]    ${DOT_HOST}
    Should Be Equal    ${route}[lets_encrypt]    ${FALSE}
    Should Not Contain    ${route}    ip_allowlist
    Wait Until Keyword Succeeds    60s    5s    DoH answers    GET
    DoH answers    POST
    Wait Until Keyword Succeeds    60s    5s    DoT answers with the AD flag
    ${config} =    Read configuration
    Should Be Equal    ${config}[doh_enabled]    ${TRUE}

Check if get-health reports the DoH certificate when only DoH is on
    ${output}  ${rc} =    Configure DoT    "dot_enabled":false,"doh_enabled":true    true
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    ${certificate} =    Wait Until Keyword Succeeds    60s    5s    Health has a certificate
    Should Be Equal    ${certificate}[service]    doh
    Should Be Equal    ${certificate}[host]    ${DOT_HOST}
    Should Be Equal As Integers    ${certificate}[port]    443
    Should Contain    ${certificate}[issuer]    CN = ${DOT_HOST}
    Should Be Equal    ${certificate}[lets_encrypt]    ${FALSE}
    [Teardown]    Run Keywords    Configure DoT    "dot_enabled":true,"doh_enabled":true    true
    ...    AND    Wait Until Keyword Succeeds    60s    5s    DoT answers with the AD flag

Check if Traefik reaches Unbound from the expected address
    ${rc} =    Execute Command
    ...    runagent -m ${module_id} sh -c 'printf "server:\\n\\tlog-queries: yes\\n" > unbound.d/zz-test.conf'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    ${rc} =    Execute Command    runagent -m ${module_id} systemctl --user restart unbound-server.service
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    Wait Until Keyword Succeeds    60s    2s    Unbound server is active
    Wait Until Keyword Succeeds    60s    5s    DoH answers    GET
    # Pasta hands the connection to the pod eth0 address from a node address, not from 127.0.0.1
    ${sources} =    Pod source addresses
    Wait Until Keyword Succeeds    30s    5s    Unbound logged the DoH query from    ${sources}
    [Teardown]    Remove the query log

Check if the DoH port is on loopback only
    ${port} =    Module environment value    TCP_PORT
    ${ports} =    Pod port bindings
    Should Be Equal    ${{ sorted($ports) }}    ${{ ['53/tcp', '53/udp', '5380/tcp', '853/tcp'] }}
    ${bindings} =    Evaluate    sorted(map(lambda b: (b['HostIp'], b['HostPort']), $ports['5380/tcp']))
    Should Be Equal    ${bindings}    ${{ [('127.0.0.1', $port)] }}
    ${sockets} =    Execute Command    ss -Hlnt | awk '{print $4}' | grep -E ':(5380|${port})$' | sort -u
    Should Be Equal    ${sockets.strip()}    127.0.0.1:${port}
    ${config} =    Read configuration
    ${addresses} =    Set Variable    ${config}[addresses]
    FOR    ${item}    IN    @{addresses}
        Connection is refused    ${item}[address]    ${port}
        Connection is refused    ${item}[address]    5380
    END

Check if the DoH route follows allowed networks
    Enable on the address    false
    DoH is saved as    True
    ${route} =    DoH route
    Should Be Equal    ${{ sorted($route['ip_allowlist']) }}    ${{ sorted($PRIVATE_NETWORKS) }}
    # The node loopback is not a private network
    Wait Until Keyword Succeeds    30s    5s    DoH is refused by Traefik
    # A private client passes the route, and Unbound answers the node address pasta gives it
    ${private} =    Evaluate    ipaddress.ip_address($ip).is_private    modules=ipaddress
    IF    $private
        Wait Until Keyword Succeeds    60s    5s    DoH answers    GET    ${ip}
        DoH answers    POST    ${ip}
    END
    Enable on the address    true
    ${route} =    DoH route
    Should Not Contain    ${route}    ip_allowlist
    Wait Until Keyword Succeeds    60s    5s    DoH answers    GET

Check if DoH off removes the route
    ${output}  ${rc} =    Configure DoT    "doh_enabled":false    true
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    DoH is saved as    False
    ${route} =    DoH route
    Should Be Empty    ${route}
    Wait Until Keyword Succeeds    60s    2s    Services are active
    ${ports} =    Pod port bindings
    Should Not Contain    ${ports}    5380/tcp
    Wait Until Keyword Succeeds    30s    5s    DoH is not served
    Wait Until Keyword Succeeds    60s    5s    DoT answers with the AD flag
    # On again for the next cases
    ${output}  ${rc} =    Configure DoT    "doh_enabled":true    true
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    Wait Until Keyword Succeeds    60s    5s    DoH answers    GET

Check if the 853 rule follows allowed networks
    Port 853 is open to any network
    Enable on the address    false
    Port 853 is limited to private networks
    Port 53 is limited to private networks

Check if a new certificate is put in use
    FOR    ${name}    IN    iana.org    nlnetlabs.nl    example.com
        Wait Until Keyword Succeeds    60s    5s    Query answers from the Internet    ${name} A    A
    END
    ${msg_before}  ${rrset_before} =    Unbound cache counts
    ${instance_before} =    Unbound server instance
    ${serial} =    Upload a test certificate
    Wait Until Keyword Succeeds    60s    2s    DoT serves the serial    ${serial}
    # reload_keep_cache loads the new files on Unbound 1.26.3, without a restart
    ${msg_after}  ${rrset_after} =    Unbound cache counts
    Should Be True    ${msg_after} > 0 and ${msg_after} >= ${msg_before}    msg=msg.cache.count ${msg_before} then ${msg_after}
    ${instance_after} =    Unbound server instance
    Should Be Equal    ${instance_after}    ${instance_before}    msg=unbound-server was restarted

Check if Let's Encrypt off turns DoT off
    ${output}  ${rc} =    Configure DoT    "lets_encrypt":false
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    DoT is saved as    False    False
    ${host} =    Module environment value    TRAEFIK_HOST
    Should Be Equal    ${host}    ${DOT_HOST}
    Wait Until Keyword Succeeds    30s    2s    Port 853 is free on the address
    ${rules} =    DoT rich rules of the address
    Should Be Empty    ${rules}
    ${state} =    Port 853 state of the address
    Should Be Equal    ${state}    free
    ${ports} =    Pod port bindings
    Should Be Equal    ${{ sorted($ports) }}    ${{ ['53/tcp', '53/udp'] }}
    DoH is saved as    False
    ${route} =    DoH route
    Should Be Empty    ${route}

Check if restore brings back the scalars, the local names and the forwards
    # any network on, so the restore proves the value is kept and not reset
    Enable on the address    true
    # DoT and DoH saved on, so the restore proves they come back off
    Set the DoT environment    True
    Save local names    ${LOCAL_NAMES}
    Save forwards    ${FORWARDS}
    Save cluster names    ["${ROUTE_HOST}"]    false
    Use the node local backup repository
    ${snapshot} =    Back up the module
    ${rc} =    Execute Command    remove-module --no-preserve ${module_id}
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    Wait Until Keyword Succeeds    30s    2s    Port 53 is free on the address
    Restore the module    ${snapshot}    false
    ${config} =    Read configuration
    Should Be Equal    ${config}[enabled]    ${TRUE}
    Should Be Equal    ${config}[listen_ip]    ${ip}
    Should Be Equal    ${config}[dns_any_network]    ${TRUE}
    Should Be Equal    ${config}[listen_ip_unavailable]    ${FALSE}
    Should Be Equal    ${config}[host]    ${DOT_HOST}
    Should Be Equal    ${config}[lets_encrypt]    ${FALSE}
    Should Be Equal    ${config}[dot_enabled]    ${FALSE}
    Should Be Equal    ${config}[doh_enabled]    ${FALSE}
    Wait Until Keyword Succeeds    60s    2s    Services are active
    ${route} =    DoH route
    Should Be Empty    ${route}
    ${ports} =    Pod port bindings
    Should Not Contain    ${ports}    5380/tcp
    Local names are    ${LOCAL_NAMES}
    Forwards are    ${FORWARDS}
    Wait Until Keyword Succeeds    30s    2s    Query answers    nas.home.arpa A    A    192.168.1.10
    Should Be Equal    ${config}[autofill_enabled]    ${FALSE}
    ${names} =    Read cluster names
    Should Be Equal    ${names}[exclusions]    ${{ [$ROUTE_HOST] }}
    ${node} =    Node of the module
    Should Be Equal    ${names}[node_overrides]    ${{ [{'node_id': int($node), 'address': $OVERRIDE_IP}] }}
    # Not in the backup: configure-module builds it again
    Should Not Be Empty    ${names}[nodes]

Check if a restore without the saved address comes back disabled
    ${rc} =    Execute Command
    ...    runagent -m ${module_id} sed -i 's/^LISTEN_IP=.*/LISTEN_IP=${UNAVAILABLE_IP}/' environment
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    ${rc} =    Execute Command    redis-cli hset module/${module_id}/environment LISTEN_IP ${UNAVAILABLE_IP}
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    ${old_module_id} =    Set Variable    ${module_id}
    ${snapshot} =    Back up the module
    Restore the module    ${snapshot}    true
    Should Not Be Equal    ${module_id}    ${old_module_id}
    ${config} =    Read configuration
    Should Be Equal    ${config}[enabled]    ${FALSE}
    Should Be Equal    ${config}[listen_ip]    ${UNAVAILABLE_IP}
    Should Be Equal    ${config}[dns_any_network]    ${TRUE}
    Should Be Equal    ${config}[listen_ip_unavailable]    ${TRUE}
    Services are not active
    [Teardown]    Remove the backup repository if created

Check if a clone comes back disabled on a busy address
    # The source holds 53 on the address, so the clone cannot bind it
    Enable on the address    true
    ${output}  ${rc} =    Execute Command
    ...    api-cli run cluster/clone-module --data '{"module":"${module_id}","node":${module_node},"replace":false}'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    ${out} =    Evaluate    json.loads($output)    modules=json
    Set Test Variable    ${clone_id}    ${out}[module_id]
    ${config} =    Read configuration    ${clone_id}
    Should Be Equal    ${config}[enabled]    ${FALSE}
    Should Be Equal    ${config}[listen_ip]    ${ip}
    Should Be Equal    ${config}[dns_any_network]    ${TRUE}
    # The source has auto-fill off since the restore case
    Should Be Equal    ${config}[autofill_enabled]    ${FALSE}
    Should Be Equal    ${config}[doh_enabled]    ${FALSE}
    Services are not active    ${clone_id}
    Services are active
    [Teardown]    Run Keyword If    $clone_id    Execute Command    remove-module --no-preserve ${clone_id}

Check if disabling frees port 53
    ${output}  ${rc} =    Configure module    false    ${ip}
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    Services are not active
    Wait Until Keyword Succeeds    30s    2s    Port 53 is free on the address
    ${now} =    Port 53 sockets
    Should Be Equal    ${now}    ${port53_baseline}
    ${rules} =    DNS rich rules of the address
    Should Be Empty    ${rules}
    ${rules} =    DoT rich rules of the address
    Should Be Empty    ${rules}

Check if unbound is removed correctly
    # DoH on, so the removal has a route to delete
    Set the DoT environment    True
    Enable on the address
    ${traefik} =    Default Traefik
    ${route} =    DoH route    ${traefik}
    Should Not Be Empty    ${route}
    ${rc} =    Execute Command    remove-module --no-preserve ${module_id}
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    ${route} =    DoH route    ${traefik}
    Should Be Empty    ${route}
