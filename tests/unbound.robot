*** Settings ***
Library    SSHLibrary

*** Variables ***
${ADMIN_USER}    admin
${ADMIN_PASSWORD}    Nethesis,1234
${module_id}    ${EMPTY}
${port53_baseline}    ${EMPTY}
${ip}    ${EMPTY}
${ip_family}    ipv4
${clone_id}    ${EMPTY}
# The networks a default configuration lets query port 53. The firewall takes only the family of the address.
@{PRIVATE_NETWORKS}    10.0.0.0/8    172.16.0.0/12    192.168.0.0/16    100.64.0.0/10    fc00::/7    fe80::/10
# A query for iana.org A with the RD and AD bits: a validating resolver sets AD in a signed answer
${AD_QUERY}    b"\\x12\\x34\\x01\\x20\\x00\\x01"+b"\\x00"*6+b"\\x04iana\\x03org\\x00\\x00\\x01\\x00\\x01"
${UNAVAILABLE_IP}    192.0.2.1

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
    Should Be Equal    ${networks}    ${{ sorted($PRIVATE_NETWORKS) }}
    ${ratelimit} =    Unbound option    ip-ratelimit
    Should Be Equal    ${ratelimit}    0

Port 53 is open to any network
    ${expected} =    Evaluate
    ...    sorted(itertools.starmap('rule family="{0}" destination address="{1}" port port="53" protocol="{2}" accept'.format, itertools.product([$ip_family], [$ip], ('tcp', 'udp'))))
    ...    modules=itertools
    ${rules} =    DNS rich rules of the address
    Should Be Equal    ${rules}    ${expected}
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

Check if get-health reports blocked outgoing 53
    Block outgoing 53 of the module user
    # Four probes of 3 s each per root server pair, so the verdict takes about 12 s
    Wait Until Keyword Succeeds    60s    5s    Outgoing 53 is    blocked
    [Teardown]    Run Keywords    Unblock outgoing 53
    ...    AND    Wait Until Keyword Succeeds    90s    5s    Outgoing 53 is    ok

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

Check if restore brings back the scalars
    # any network on, so the restore proves the value is kept and not reset
    Enable on the address    true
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
    Wait Until Keyword Succeeds    60s    2s    Services are active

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

Check if unbound is removed correctly
    ${rc} =    Execute Command    remove-module --no-preserve ${module_id}
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
