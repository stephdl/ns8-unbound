*** Settings ***
Documentation    Expects the enabled instance. Replaces the forwards and the local names with wildcard
...    ones, and starts the fake upstream again for the forwarded sub-domain. The fake
...    upstream stays up until the suite teardown in __init__.robot.
Library    SSHLibrary
Resource    unbound.resource

*** Test Cases ***
Check if a wildcard domain answers the table
    # No forwards here: the upstream is gone, and a forward of the 192.168.1 reverse zone would answer SERVFAIL
    Save forwards    {"forwards":[]}
    Save local names    ${WILDCARD_NAMES}
    Local names are    ${WILDCARD_NAMES}
    Wait Until Keyword Succeeds    30s    2s    Query answers    home.arpa A    A    192.168.1.20
    Query answers    anything.home.arpa A    A    192.168.1.20
    Query answers    a.b.c.home.arpa A    A    192.168.1.20
    Query answers    nas.home.arpa A    A    192.168.1.30
    Query gives NXDOMAIN    x.nas.home.arpa A
    Query gives an empty answer    x.home.arpa AAAA
    Query gives NXDOMAIN    -x 192.168.1.20

Check if a record wildcard answers IPv6 and its exceptions
    Query answers    x.apps.home.arpa A    A    192.168.1.40
    Query answers    x.apps.home.arpa AAAA    AAAA    fd00::40
    Query answers    apps.home.arpa AAAA    AAAA    fd00::40
    Query answers    git.apps.home.arpa A    A    192.168.1.41
    Query answers    www.home.arpa A    A    192.168.1.30
    Query gives NXDOMAIN    -x 192.168.1.40

Check if a forwarded sub-domain of a wildcard domain answers from the forward target
    [Setup]    Start the fake upstream
    Save forwards    ${WILDCARD_FORWARDS}
    Wait Until Keyword Succeeds    30s    2s    Query answers    dc1.ad.home.arpa A    A    192.168.1.10
    Query gives NXDOMAIN    nope.ad.home.arpa A
    Query answers    other.home.arpa A    A    192.168.1.20
    [Teardown]    Restore local names and forwards
