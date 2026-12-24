*** Settings ***
Documentation    Expects the enabled instance with the local names LOCAL_NAMES saved. Checks that
...    an edit keeps the cache, the two flushes and the statistics. Then, with the forwards
...    FORWARDS saved and the fake upstream, checks the expired answers while the server is
...    down. Leaves the edited names LOCAL_NAMES_EDITED saved, so 50_forwarding saves
...    LOCAL_NAMES again.
Library    SSHLibrary
Resource    unbound.resource

*** Test Cases ***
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

Check if a changed value is answered after the TTL
    [Setup]    Start the fake upstream
    Wait Until Keyword Succeeds    30s    2s    Query answers    short.corp.example A    A    198.51.100.21
    ${changed} =    Evaluate    $UPSTREAM_CONF.replace('198.51.100.21', '198.51.100.23')
    Write a module file    robot-upstream.conf    ${changed}
    ${rc} =    Execute Command    runagent -m ${module_id} podman kill --signal HUP robot-upstream
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    Wait Until Keyword Succeeds    30s    2s    Fake upstream gives    short.corp.example    198.51.100.23
    # Longer than the TTL of the name
    Sleep    6s
    # Asked once: the old value must not come first
    Query answers    short.corp.example A    A    198.51.100.23

Check if an expired name answers while its server is down
    Query answers    short.corp.example A    A    198.51.100.23
    Query answers    second.corp.example A    A    198.51.100.22
    Query answers    dc1.corp.example A    A    192.168.1.30
    ${rc} =    Execute Command    runagent -m ${module_id} podman stop robot-upstream
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    # The TTL of short and second ends, the one of dc1 keeps running
    Sleep    6s
    ${expired_before} =    Unbound stat    total.num.expired
    Query answers in time    short.corp.example A    A    198.51.100.23
    Query answers in time    second.corp.example A    A    198.51.100.22
    ${expired_after} =    Unbound stat    total.num.expired
    Should Be True    ${expired_after} > ${expired_before}    msg=total.num.expired ${expired_before} then ${expired_after}

Check if flush of one name drops the expired answer
    Run action    flush-cache    {"name":"short.corp.example"}
    Query does not give    short.corp.example A
    Query answers in time    second.corp.example A    A    198.51.100.22

Check if flush all keeps only the expired answers
    Run action    flush-cache    {"all":true}
    Query answers in time    second.corp.example A    A    198.51.100.22
    Query does not give    dc1.corp.example A
    [Teardown]    Remove the fake upstream

*** Keywords ***
Fake upstream gives
    [Arguments]    ${name}    ${address}
    # Asked to the upstream itself, so the cache of the module is not involved
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman exec unbound-server drill -p 5300 ${name} @${UPSTREAM_IP}
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    Should Contain    ${output}    ${address}
