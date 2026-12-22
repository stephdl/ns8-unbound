*** Settings ***
Documentation    Expects the disabled instance with the local names and the forwards saved by
...    20_disabled. Enables the module on ip and checks the health report, the
...    trust anchor and the persistent root.key. Leaves the module enabled, private networks only.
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

Check if a save again keeps the module running
    Enable on the address
    Wait Until Keyword Succeeds    30s    2s    Port 53 is listening on the address
    ${state} =    Port 53 state of the address
    Should Be Equal    ${state}    in_use_by_module
