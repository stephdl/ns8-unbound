*** Settings ***
Documentation    Expects the enabled instance. Checks the port 53 sockets, the source restriction to
...    private networks, the client address Unbound sees and the answer to a node-local
...    client. Leaves the module enabled in private mode.
Library    SSHLibrary
Resource    unbound.resource

*** Test Cases ***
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
