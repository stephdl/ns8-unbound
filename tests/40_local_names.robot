*** Settings ***
Documentation    Expects the enabled instance with the local names LOCAL_NAMES saved. Checks the
...    answers of a closed and an open domain, lookup and PTR. Leaves the state unchanged.
Library    SSHLibrary
Resource    unbound.resource

*** Test Cases ***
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
