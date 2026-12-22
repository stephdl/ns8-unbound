*** Settings ***
Documentation    Expects the enabled instance with the forwards FORWARDS saved. Starts the fake
...    upstream, checks the forwarded zones and removes the fake upstream at the end.
Library    SSHLibrary
Resource    unbound.resource

*** Test Cases ***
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
