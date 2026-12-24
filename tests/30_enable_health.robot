*** Settings ***
Documentation    Expects the disabled instance with the local names and the forwards saved by
...    20_disabled. Enables the module on ip and checks the health report, the
...    trust anchor, the persistent root.key and a start without Internet. Leaves the module
...    enabled, private networks only.
Library    SSHLibrary
Resource    unbound.resource

*** Test Cases ***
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

Check if a start without Internet does not restart Unbound
    # The anchor update at start uses 80 and 443
    Block outgoing 53 of the module user    53, 80, 443
    ${rc} =    Execute Command    runagent -m ${module_id} systemctl --user restart unbound.service unbound-server.service
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    # unbound-anchor can take 20 s before Unbound starts
    Wait Until Keyword Succeeds    60s    2s    Query answers    nas.home.arpa A    A    192.168.1.10
    ${instance} =    Unbound server instance
    # A health check that needs the Internet restarts the container before 200 s
    ${age} =    Unbound server age
    WHILE    ${age} < 60    limit=NONE
        Local name answers without a restart    ${instance}
        Sleep    5s
        ${age} =    Unbound server age
    END
    # In the middle of the outage: the probes ask signed names, which may stay bogus for 30 s after it
    Outgoing 53 is    blocked
    WHILE    ${age} < 200    limit=NONE
        Local name answers without a restart    ${instance}
        Sleep    5s
        ${age} =    Unbound server age
    END
    Local name answers without a restart    ${instance}
    ${health} =    Read health
    Should Be Equal    ${health}[unbound_server][health]    healthy
    Unblock outgoing 53
    # A signed name no earlier case asks, so nothing is cached
    Wait Until Keyword Succeeds    30s    2s    Query answers with the AD flag    www.nic.cz
    ${after} =    Unbound server instance
    Should Be Equal    ${after}    ${instance}
    [Teardown]    Run Keywords    Unblock outgoing 53
    ...    AND    Wait Until Keyword Succeeds    90s    5s    Health is fully checked

Check if a save again keeps the module running
    Enable on the address
    Wait Until Keyword Succeeds    30s    2s    Port 53 is listening on the address
    ${state} =    Port 53 state of the address
    Should Be Equal    ${state}    in_use_by_module

*** Keywords ***
Unbound server age
    ${age}  ${rc} =    Execute Command
    ...    started=$(runagent -m ${module_id} podman inspect -f '{{.State.StartedAt.Unix}}' unbound-server) && echo $(( $(date +%s) - started ))
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    RETURN    ${{ int($age) }}

Local name answers without a restart
    [Arguments]    ${instance}
    Query answers    nas.home.arpa A    A    192.168.1.10
    ${now} =    Unbound server instance
    Should Be Equal    ${now}    ${instance}

Query answers with the AD flag
    [Arguments]    ${name}
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman exec unbound-server timeout 5 drill -D ${name} A @127.0.0.1
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    Should Match Regexp    ${output}    rcode: NOERROR
    Should Match Regexp    ${output}    ;; flags:[a-z ]* ad[ ;]
