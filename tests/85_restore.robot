*** Settings ***
Documentation    Expects the enabled instance with the local names, the forwards and the cluster names
...    saved by the previous files. Backs up and restores the module, then clones it. Sets
...    module_id to the restored instance.
Library    SSHLibrary
Resource    unbound.resource

*** Test Cases ***
Check if restore brings back the scalars, the local names and the forwards
    # any network on, so the restore proves the value is kept and not reset
    Enable on the address    true
    # DoT and DoH saved on, so the restore proves they come back off
    Set the DoT environment    True
    # Both advanced switches saved on, so the restore proves they are kept. IPv6 stays stored on the IPv4 only VM.
    Set module environment    LOG_QUERIES    True
    Set module environment    IPV6_RECURSION    True
    # Forward over TLS saved on, so the restore proves the mode and the list in dns.json come back
    Save advanced settings    "forward_tls":true,"forward_tls_servers":["192.0.2.1#dns.example.org"]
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
    Should Be Equal    ${config}[log_queries]    ${TRUE}
    Should Be Equal    ${config}[ipv6_recursion]    ${TRUE}
    Should Be Equal    ${config}[ipv6_available]    ${FALSE}
    Should Be Equal    ${config}[forward_tls]    ${TRUE}
    Should Be Equal    ${config}[forward_tls_servers]    ${{ ['192.0.2.1#dns.example.org'] }}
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
    # The source has both advanced switches on since the restore case
    Should Be Equal    ${config}[log_queries]    ${TRUE}
    Should Be Equal    ${config}[ipv6_recursion]    ${TRUE}
    # Forward over TLS is on since the restore case
    Should Be Equal    ${config}[forward_tls]    ${TRUE}
    Should Be Equal    ${config}[forward_tls_servers]    ${{ ['192.0.2.1#dns.example.org'] }}
    Services are not active    ${clone_id}
    Services are active
    [Teardown]    Run Keyword If    $clone_id    Execute Command    remove-module --no-preserve ${clone_id}
