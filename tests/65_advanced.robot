*** Settings ***
Documentation    Expects the enabled instance. Checks the advanced switches: the query log turned on
...    and off without a restart, and IPv6 recursion on the IPv4 only CI VM. Leaves both off.
Library    SSHLibrary
Resource    unbound.resource

*** Test Cases ***
Check if the advanced switches are off after install
    ${config} =    Run action    get-configuration
    Should Be Equal    ${config}[log_queries]    ${FALSE}
    Should Be Equal    ${config}[ipv6_recursion]    ${FALSE}
    # The CI VM is IPv4 only
    Should Be Equal    ${config}[ipv6_available]    ${FALSE}
    ${value} =    Unbound option    log-queries
    Should Be Equal    ${value}    no
    ${value} =    Unbound option    do-ip6
    Should Be Equal    ${value}    no

Check if the query log turns on without a restart
    ${before} =    Unbound server instance
    Save advanced settings    "log_queries":true
    ${config} =    Read configuration
    Should Be Equal    ${config}[log_queries]    ${TRUE}
    ${value} =    Running Unbound option    log-queries
    Should Be Equal    ${value}    yes
    ${since} =    Evaluate    int(time.time()) - 1    modules=time
    ${name} =    Query a unique name    log-on
    Wait Until Keyword Succeeds    30s    3s    Journal shows the query since    ${since}    ${name}
    ${after} =    Unbound server instance
    Should Be Equal    ${after}    ${before}

Check if the query log turns off without a restart
    ${before} =    Unbound server instance
    Save advanced settings    "log_queries":false
    ${config} =    Read configuration
    Should Be Equal    ${config}[log_queries]    ${FALSE}
    ${value} =    Running Unbound option    log-queries
    Should Be Equal    ${value}    no
    ${since} =    Evaluate    int(time.time()) - 1    modules=time
    ${name} =    Query a unique name    log-off
    # A logged query reaches the journal within a few seconds, as the case above shows
    Sleep    10s
    ${count} =    Journal count since    ${since}    ${name}. A IN
    Should Be Equal As Integers    ${count}    0
    ${after} =    Unbound server instance
    Should Be Equal    ${after}    ${before}
    [Teardown]    Save advanced settings    "log_queries":false

Check if IPv6 recursion is refused without IPv6
    Advanced settings are refused with    "ipv6_recursion":true    ipv6_recursion    ipv6_unavailable
    ${value} =    Module environment    IPV6_RECURSION
    Should Be Equal    ${value}    False
    ${config} =    Read configuration
    Should Be Equal    ${config}[ipv6_recursion]    ${FALSE}

Check if a stored IPv6 flag is kept and not applied
    Set module environment    IPV6_RECURSION    True
    Save advanced settings    "ipv6_recursion":true
    ${config} =    Read configuration
    Should Be Equal    ${config}[ipv6_recursion]    ${TRUE}
    Should Be Equal    ${config}[ipv6_available]    ${FALSE}
    Wait Until Keyword Succeeds    60s    2s    Services are active
    ${value} =    Wait Until Keyword Succeeds    60s    2s    Running Unbound option    do-ip6
    Should Be Equal    ${value}    no
    # The listen side stays IPv4 only
    ${value} =    Unbound option    interface
    Should Contain    ${value}    0.0.0.0@53
    Should Not Contain    ${value}    ::
    [Teardown]    Save advanced settings    "ipv6_recursion":false
