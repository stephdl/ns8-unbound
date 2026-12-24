*** Settings ***
Documentation    Expects the enabled instance with the local names and the forwards FORWARDS saved.
...    Checks forward over TLS: the validation, the root forward zone applied by a reload, the
...    SERVFAIL when every upstream fails, the health probe, and a public upstream when the node
...    reaches one on 853. Leaves the mode off with an upstream stored.
Library    SSHLibrary
Resource    unbound.resource

*** Variables ***
# A documentation address that never answers, so the upstream always fails
${DOWN_UPSTREAM}    192.0.2.1#dns.example.org

*** Test Cases ***
Check if forward over TLS is off with no upstream after install
    ${config} =    Run action    get-configuration
    Should Be Equal    ${config}[forward_tls]    ${FALSE}
    Should Be Equal    ${config}[forward_tls_servers]    ${{ [] }}
    Root forward zone is absent

Check if bad TLS upstreams are refused
    [Template]    TLS upstreams are refused with
    # The upstreams without the brackets of the JSON list: a row starting with [ is a Robot setting
    "9.9.9.9"                          forward_tls_servers.0    tls_name_required
    "9.9.9.9#853"                      forward_tls_servers.0    invalid_tls_name
    "2620:fe::fe#dns.quad9.net"        forward_tls_servers.0    ipv6_server_refused
    "127.0.0.53#x.example"             forward_tls_servers.0    loopback_server_refused
    "0.0.0.0#x.example"                forward_tls_servers.0    loopback_server_refused
    "${ip}#x.example"                  forward_tls_servers.0    own_address_refused
    "9.9.9.9#a.example","9.9.9.9#A.example"    forward_tls_servers.1    duplicate_server
    ${EMPTY}                           forward_tls_servers      forward_tls_servers_required

Check if a refused save keeps the mode off
    ${value} =    Module environment    FORWARD_TLS
    Should Be Equal    ${value}    False
    ${config} =    Read configuration
    Should Be Equal    ${config}[forward_tls_servers]    ${{ [] }}

Check if the root forward zone is written with TLS
    ${before} =    Unbound server instance
    Save advanced settings    "forward_tls":true,"forward_tls_servers":["${DOWN_UPSTREAM}"]
    ${config} =    Run action    get-configuration
    Should Be Equal    ${config}[forward_tls]    ${TRUE}
    Should Be Equal    ${config}[forward_tls_servers]    ${{ [$DOWN_UPSTREAM] }}
    ${output}  ${rc} =    Execute Command    runagent -m ${module_id} cat unbound.d/advanced.conf
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Contain    ${output}    forward-zone:\n${SPACE * 4}name: "."\n${SPACE * 4}forward-tls-upstream: yes\n
    Should Contain    ${output}    forward-addr: 192.0.2.1@853#dns.example.org
    ${value} =    Unbound option    tls-cert-bundle
    Should Be Equal    ${value}    /etc/ssl/certs/ca-certificates.crt
    ${value} =    Running Unbound option    tls-cert-bundle
    Should Be Equal    ${value}    /etc/ssl/certs/ca-certificates.crt
    Root forward zone is present
    # A reload, not a restart
    ${after} =    Unbound server instance
    Should Be Equal    ${after}    ${before}

Check if local names and forwards answer while the TLS upstream is down
    [Setup]    Start the fake upstream
    Query answers    nas.home.arpa A    A    192.168.1.10
    Wait Until Keyword Succeeds    30s    2s    Query answers    pub.corp.example A    A    198.51.100.10
    [Teardown]    Remove the fake upstream

Check if set-local-names and set-forwards keep the TLS upstreams
    Save local names    ${LOCAL_NAMES}
    Save forwards    ${FORWARDS}
    ${config} =    Read configuration
    Should Be Equal    ${config}[forward_tls_servers]    ${{ [$DOWN_UPSTREAM] }}
    Root forward zone is present

Check if every failed upstream gives SERVFAIL and no plain 53
    Block outgoing 53 of the module user
    ${epoch} =    Evaluate    int(time.time())    modules=time
    # A blackholed upstream gives no answer until Unbound marks it down, about 60 s
    Wait Until Keyword Succeeds    180s    5s    Query gives the rcode    servfail-${epoch}.example.org A    SERVFAIL
    [Teardown]    Unblock outgoing 53

Check if health probes the TLS upstreams
    ${health} =    Read health
    Should Be Equal    ${health}[dns][outgoing_53]    ${NONE}
    Length Should Be    ${health}[dns][forward_tls]    1
    Should Be Equal    ${health}[dns][forward_tls][0][server]    ${DOWN_UPSTREAM}
    Should Be Equal    ${health}[dns][forward_tls][0][status]    unreachable

Check if a public TLS upstream answers
    ${rc} =    Execute Command    timeout 5 bash -c '</dev/tcp/9.9.9.9/853'
    ...    return_rc=True  return_stdout=False
    Skip If    ${rc} != 0    the node cannot reach 9.9.9.9 on TCP 853
    Block outgoing 53 of the module user
    Save advanced settings
    ...    "forward_tls":true,"forward_tls_servers":["9.9.9.9#dns.quad9.net","1.1.1.1#cloudflare-dns.com"]
    # The cache may hold the name from the recursion of the other files. By name:
    # an expired answer survives flush all
    Run action    flush-cache    {"name":"nlnetlabs.nl"}
    Wait Until Keyword Succeeds    60s    5s    Query answers from the Internet    nlnetlabs.nl A    A
    Wait Until Keyword Succeeds    60s    5s    TLS upstreams are    ok    ok
    ${health} =    Read health
    Should Be Equal    ${health}[dns][dnssec]    ok
    Save advanced settings    "forward_tls":true,"forward_tls_servers":["9.9.9.9#wrong.example"]
    ${epoch} =    Evaluate    int(time.time())    modules=time
    # A certificate error fails at once, no timeout to wait for
    Wait Until Keyword Succeeds    30s    5s    Query gives the rcode    wrong-${epoch}.example.org A    SERVFAIL
    TLS upstreams are    certificate_invalid
    [Teardown]    Run Keywords    Unblock outgoing 53
    ...    AND    Save advanced settings    "forward_tls":true,"forward_tls_servers":["${DOWN_UPSTREAM}"]

Check if turning the mode off goes back to recursion without a restart
    ${before} =    Unbound server instance
    Save advanced settings    "forward_tls":false
    ${config} =    Read configuration
    Should Be Equal    ${config}[forward_tls]    ${FALSE}
    # The list is kept for the next time the mode is on
    Should Be Equal    ${config}[forward_tls_servers]    ${{ [$DOWN_UPSTREAM] }}
    Root forward zone is absent
    ${after} =    Unbound server instance
    Should Be Equal    ${after}    ${before}
    Wait Until Keyword Succeeds    90s    5s    Health is fully checked
    ${health} =    Read health
    Should Be Equal    ${health}[dns][forward_tls]    ${NONE}

*** Keywords ***
TLS upstreams are refused with
    [Arguments]    ${servers}    ${field}    ${error}
    Advanced settings are refused with    "forward_tls":true,"forward_tls_servers":[${servers}]    ${field}    ${error}

Unbound forward zones
    ${output}  ${error}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} podman exec unbound-server unbound-control list_forwards
    ...    return_rc=True  return_stderr=True
    Should Be Equal As Integers    ${rc}  0    msg=${output}${error}
    RETURN    ${output}

Root forward zones
    # A save before this one may have restarted Unbound, which opens its control socket a few seconds later
    ${output} =    Wait Until Keyword Succeeds    60s    2s    Unbound forward zones
    ${zones} =    Evaluate    list(filter(lambda line: line.split()[:1] == ['.'], $output.splitlines()))
    RETURN    ${zones}

Root forward zone is present
    ${zones} =    Root forward zones
    Should Not Be Empty    ${zones}

Root forward zone is absent
    ${zones} =    Root forward zones
    Should Be Empty    ${zones}

TLS upstreams are
    [Arguments]    @{expected}
    ${health} =    Read health
    Should Be Equal    ${health}[dns][outgoing_53]    ${NONE}
    ${statuses} =    Evaluate    list(map(lambda row: row['status'], $health['dns']['forward_tls']))
    Should Be Equal    ${statuses}    ${expected}
