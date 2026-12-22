*** Settings ***
Documentation    Expects the installed and disabled instance. Checks the input validation of the
...    actions while the module is disabled, and that local names and forwards are saved
...    without a running server. Sets the global ip. Leaves local names and forwards
...    saved and the module still disabled.
Library    SSHLibrary
Resource    unbound.resource

*** Test Cases ***
Check if get-configuration lists the node addresses
    ${config} =    Read configuration
    Should Be Equal    ${config}[enabled]    ${FALSE}
    ${addresses} =    Evaluate    [a['address'] for a in $config['addresses']]
    Should Not Be Empty    ${addresses}
    # The address the runner reaches, so the client side cases can query it
    ${chosen} =    Evaluate    $NODE_ADDR if $NODE_ADDR in $addresses else $addresses[0]
    Set Global Variable    ${ip}    ${chosen}
    ${state} =    Port 53 state of the address
    Should Be Equal    ${state}    free

Check if a busy address is refused
    ${pid} =    Start a listener on the address
    ${state} =    Port 53 state of the address
    Should Be Equal    ${state}    in_use
    ${output}  ${rc} =    Configure module    true    ${ip}
    Should Not Be Equal As Integers    ${rc}  0
    Should Contain    ${output}    port_53_in_use
    ${config} =    Read configuration
    Should Be Equal    ${config}[enabled]    ${FALSE}
    [Teardown]    Stop the listener    ${pid}

Check if set-local-names refuses invalid input
    Local names are refused with
    ...    {"domains":[],"records":[{"name":"nas.lan.local","type":"A","value":"192.168.1.10","ptr":true}]}
    ...    records.0.name    local_domain_refused
    Local names are refused with
    ...    {"domains":[{"name":"lan.local","mode":"closed"}],"records":[]}
    ...    domains.0.name    local_domain_refused
    Local names are refused with
    ...    {"domains":[],"records":[{"name":"nas.home.arpa","type":"A","value":"192.168.1.10","ptr":true},{"name":"printer.home.arpa","type":"A","value":"192.168.1.300","ptr":true}]}
    ...    records.1.value    invalid_ipv4
    Local names are refused with
    ...    {"domains":[],"records":[{"name":"files.home.arpa","type":"A","value":"192.168.1.20","ptr":true},{"name":"files.home.arpa","type":"CNAME","value":"www.example.com","ptr":false}]}
    ...    records.1.name    cname_not_alone

Check if set-local-names refuses invalid wildcards
    Local names are refused with
    ...    {"domains":[],"records":[{"name":"a.home.arpa","type":"CNAME","value":"b.example","ptr":false,"subdomains":true}]}
    ...    records.0.subdomains    subdomains_on_cname
    Local names are refused with
    ...    {"domains":[],"records":[{"name":"apps.home.arpa","type":"A","value":"192.168.1.40","ptr":false,"subdomains":true},{"name":"apps.home.arpa","type":"A","value":"192.168.1.41","ptr":false,"subdomains":true}]}
    ...    records.1.name    duplicate_wildcard
    Local names are refused with
    ...    {"domains":[{"name":"home.arpa","mode":"wildcard","address":"192.168.1.300"}],"records":[]}
    ...    domains.0.address    invalid_ipv4

Check if local names are saved while disabled
    ${config} =    Read configuration
    Should Be Equal    ${config}[enabled]    ${FALSE}
    Save local names    ${LOCAL_NAMES}
    Local names are    ${LOCAL_NAMES}
    ${output}  ${rc} =    Execute Command    runagent -m ${module_id} cat dns.json
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    ${state} =    Evaluate    json.loads($output)    modules=json
    Should Be Equal As Integers    ${state}[version]    1
    ${rc} =    Execute Command    runagent -m ${module_id} test -s unbound.d/local.conf
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Check if set-forwards refuses invalid input
    Forwards are refused with
    ...    {"forwards":[{"domain":"corp.example","servers":["fd00::1"]}]}
    ...    forwards.0.servers    ipv6_server_refused
    Forwards are refused with
    ...    {"forwards":[{"domain":"corp.example","servers":["127.0.0.1"]}]}
    ...    forwards.0.servers    loopback_server_refused
    Forwards are refused with
    ...    {"forwards":[{"domain":"corp.example","servers":["198.51.100.53#70000"]}]}
    ...    forwards.0.servers    invalid_port
    Forwards are refused with
    ...    {"forwards":[{"domain":"corp.example","servers":["dns.example"]}]}
    ...    forwards.0.servers    invalid_server
    Forwards are refused with
    ...    {"forwards":[{"domain":"corp.example","servers":["198.51.100.53"]},{"domain":"Corp.Example.","servers":["198.51.100.54"]}]}
    ...    forwards.1.domain    duplicate_forward
    # home.arpa is a local domain since the previous test
    Forwards are refused with
    ...    {"forwards":[{"domain":"home.arpa","servers":["198.51.100.53"]}]}
    ...    forwards.0.domain    forward_is_local_domain
    Forwards are refused with
    ...    {"forwards":[{"domain":"lan.local","servers":["198.51.100.53"]}]}
    ...    forwards.0.domain    local_domain_refused

Check if lookup refuses invalid names
    Action is refused with    lookup    {"name":"bad_name!","type":"A"}    name    invalid_name
    Action is refused with    lookup    {"name":"printer.local","type":"A"}    name    local_domain_refused
    Action is refused with    flush-cache    {"name":"bad_name!"}    name    invalid_name
    Action is refused with    flush-cache    {"name":"printer.local"}    name    local_domain_refused
    # The module is disabled here, so a valid name finds no server
    Action is refused with    lookup    {"name":"www.iana.org","type":"A"}    name    server_not_running
    Action is refused with    flush-cache    {"all":true}    all    server_not_running
    # The schema refuses a type outside its list
    ${output}  ${stderr}  ${rc} =    Execute Command
    ...    api-cli run module/${module_id}/lookup --data '{"name":"www.iana.org","type":"ANY"}'
    ...    return_rc=True  return_stderr=True
    Should Not Be Equal As Integers    ${rc}  0

Check if forwards are saved while disabled
    ${config} =    Read configuration
    Should Be Equal    ${config}[enabled]    ${FALSE}
    Save forwards    ${FORWARDS}
    Forwards are    ${FORWARDS}
    # set-forwards keeps the local names
    Local names are    ${LOCAL_NAMES}
    ${output}  ${rc} =    Execute Command    runagent -m ${module_id} cat unbound.d/local.conf
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Contain    ${output}    forward-addr: 198.51.100.53@5300
