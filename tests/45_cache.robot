*** Settings ***
Documentation    Expects the enabled instance with the local names LOCAL_NAMES saved. Checks that
...    an edit keeps the cache, the two flushes and the statistics. Leaves the edited names
...    LOCAL_NAMES_EDITED saved, so 50_forwarding saves LOCAL_NAMES again.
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
