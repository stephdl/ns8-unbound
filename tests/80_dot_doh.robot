*** Settings ***
Documentation    Expects the enabled instance, DoT and DoH off. Checks the refusals without Let's
...    Encrypt, the self-signed test certificate in Traefik, DoT, DoH and their firewall
...    rules. Leaves DoT and DoH off. The test certificate is removed in the suite teardown
...    in __init__.robot.
Library    SSHLibrary
Resource    unbound.resource

*** Test Cases ***
Check if DoT is refused without Let's Encrypt
    DoT is refused with    "host":"${DOT_HOST}","lets_encrypt":false,"dot_enabled":true    dot_requires_lets_encrypt
    # Let's Encrypt without a host name is refused on the host field
    DoT is refused with    "host":"","lets_encrypt":true    invalid_host
    DoT is saved as    False    False

Check if DoH is refused without Let's Encrypt
    DoT is refused with    "host":"${DOT_HOST}","lets_encrypt":false,"doh_enabled":true    doh_requires_lets_encrypt
    DoH is saved as    False
    ${route} =    DoH route
    Should Be Empty    ${route}

Check if a busy 853 is refused
    ${pid} =    Start a 853 listener on the address
    ${state} =    Port 853 state of the address
    Should Be Equal    ${state}    in_use
    # Checked before the certificate request, so Let's Encrypt is not reached
    DoT is refused with    "host":"${DOT_HOST}","lets_encrypt":true,"dot_enabled":true    port_853_in_use
    DoT is saved as    False    False
    [Teardown]    Stop the 853 listener    ${pid}

Check if a failed Let's Encrypt request is refused
    # The test name has no public suffix, so Let's Encrypt refuses it
    DoT is refused with    "host":"${DOT_HOST}","lets_encrypt":true,"dot_enabled":true    lets_encrypt_failed
    DoT is saved as    False    False
    ${host} =    Module environment value    TRAEFIK_HOST
    Should Be Empty    ${host}
    Services are active
    Port 53 is listening on the address

Check if DoT serves a test certificate
    Allow self-signed uploads to Traefik
    ${serial} =    Upload a test certificate
    Set the DoT environment
    # Any network, so the runner reaches 853. The DoT fields are left out, so the saved ones are kept.
    Enable on the address    true
    DoT is saved as    True    True
    Wait Until Keyword Succeeds    60s    2s    Port 853 is listening on the address
    Wait Until Keyword Succeeds    60s    5s    DoT answers with the AD flag
    DoT serves the serial    ${serial}
    ${ports} =    Pod port bindings
    Should Be Equal    ${{ sorted($ports) }}    ${{ ['53/tcp', '53/udp', '853/tcp'] }}
    ${bindings} =    Evaluate    sorted((b['HostIp'], b['HostPort']) for b in $ports['853/tcp'])
    Should Be Equal    ${bindings}    ${{ [($ip, '853')] }}
    ${sockets} =    Port 853 sockets
    Should Be Equal    ${sockets}    ${ip}:853
    ${state} =    Port 853 state of the address
    Should Be Equal    ${state}    in_use_by_module
    ${config} =    Read configuration
    Should Be Equal    ${config}[host]    ${DOT_HOST}
    Should Be Equal    ${config}[lets_encrypt]    ${TRUE}
    Should Be Equal    ${config}[dot_enabled]    ${TRUE}

Check if get-health reports the served DoT certificate
    ${certificate} =    Wait Until Keyword Succeeds    60s    5s    Health has a certificate
    Should Be Equal    ${certificate}[service]    dot
    Should Be Equal    ${certificate}[host]    ${DOT_HOST}
    Should Be Equal As Integers    ${certificate}[port]    853
    Should Contain    ${certificate}[issuer]    ${DOT_HOST}
    # Self-signed, and valid for 2 days only
    Should Be Equal    ${certificate}[lets_encrypt]    ${FALSE}
    Should Be Equal    ${certificate}[expires_soon]    ${TRUE}
    Should Be True    0 <= $certificate['days_left'] <= 2    msg=${certificate}

Check if DoH answers through Traefik
    # Any network, as the DoT case left it, so the node loopback passes the route
    ${output}  ${rc} =    Configure DoT    "doh_enabled":true    true
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    DoH is saved as    True
    ${port} =    Module environment value    TCP_PORT
    ${route} =    DoH route
    Should Be Equal    ${route}[url]    h2c://127.0.0.1:${port}
    Should Be Equal    ${route}[path]    /dns-query
    Should Be Equal    ${route}[host]    ${DOT_HOST}
    Should Be Equal    ${route}[lets_encrypt]    ${FALSE}
    Should Not Contain    ${route}    ip_allowlist
    Wait Until Keyword Succeeds    60s    5s    DoH answers    GET
    DoH answers    POST
    Wait Until Keyword Succeeds    60s    5s    DoT answers with the AD flag
    ${config} =    Read configuration
    Should Be Equal    ${config}[doh_enabled]    ${TRUE}

Check if get-health reports the DoH certificate when only DoH is on
    ${output}  ${rc} =    Configure DoT    "dot_enabled":false,"doh_enabled":true    true
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    ${certificate} =    Wait Until Keyword Succeeds    60s    5s    Health has a certificate
    Should Be Equal    ${certificate}[service]    doh
    Should Be Equal    ${certificate}[host]    ${DOT_HOST}
    Should Be Equal As Integers    ${certificate}[port]    443
    Should Contain    ${certificate}[issuer]    ${DOT_HOST}
    Should Be Equal    ${certificate}[lets_encrypt]    ${FALSE}
    [Teardown]    Run Keywords    Configure DoT    "dot_enabled":true,"doh_enabled":true    true
    ...    AND    Wait Until Keyword Succeeds    60s    5s    DoT answers with the AD flag

Check if Traefik reaches Unbound from the expected address
    ${rc} =    Execute Command
    ...    runagent -m ${module_id} sh -c 'printf "server:\\n\\tlog-queries: yes\\n" > unbound.d/zz-test.conf'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    ${rc} =    Execute Command    runagent -m ${module_id} systemctl --user restart unbound-server.service
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    Wait Until Keyword Succeeds    60s    2s    Unbound server is active
    Wait Until Keyword Succeeds    60s    5s    DoH answers    GET
    # Pasta hands the connection to the pod eth0 address from a node address, not from 127.0.0.1
    ${sources} =    Pod source addresses
    Wait Until Keyword Succeeds    30s    5s    Unbound logged the DoH query from    ${sources}
    [Teardown]    Remove the query log

Check if the DoH port is on loopback only
    ${port} =    Module environment value    TCP_PORT
    ${ports} =    Pod port bindings
    Should Be Equal    ${{ sorted($ports) }}    ${{ ['53/tcp', '53/udp', '5380/tcp', '853/tcp'] }}
    ${bindings} =    Evaluate    sorted(map(lambda b: (b['HostIp'], b['HostPort']), $ports['5380/tcp']))
    Should Be Equal    ${bindings}    ${{ [('127.0.0.1', $port)] }}
    ${sockets} =    Execute Command    ss -Hlnt | awk '{print $4}' | grep -E ':(5380|${port})$' | sort -u
    Should Be Equal    ${sockets.strip()}    127.0.0.1:${port}
    ${config} =    Read configuration
    ${addresses} =    Set Variable    ${config}[addresses]
    FOR    ${item}    IN    @{addresses}
        Connection is refused    ${item}[address]    ${port}
        Connection is refused    ${item}[address]    5380
    END

Check if the DoH route follows allowed networks
    Enable on the address    false
    DoH is saved as    True
    ${route} =    DoH route
    Should Be Equal    ${{ sorted($route['ip_allowlist']) }}    ${{ sorted($PRIVATE_NETWORKS) }}
    # The node loopback is not a private network
    Wait Until Keyword Succeeds    30s    5s    DoH is refused by Traefik
    # A private client passes the route, and Unbound answers the node address pasta gives it
    ${private} =    Evaluate    ipaddress.ip_address($ip).is_private    modules=ipaddress
    IF    $private
        Wait Until Keyword Succeeds    60s    5s    DoH answers    GET    ${ip}
        DoH answers    POST    ${ip}
    END
    Enable on the address    true
    ${route} =    DoH route
    Should Not Contain    ${route}    ip_allowlist
    Wait Until Keyword Succeeds    60s    5s    DoH answers    GET

Check if DoH off removes the route
    ${output}  ${rc} =    Configure DoT    "doh_enabled":false    true
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    DoH is saved as    False
    ${route} =    DoH route
    Should Be Empty    ${route}
    Wait Until Keyword Succeeds    60s    2s    Services are active
    ${ports} =    Pod port bindings
    Should Not Contain    ${ports}    5380/tcp
    Wait Until Keyword Succeeds    30s    5s    DoH is not served
    Wait Until Keyword Succeeds    60s    5s    DoT answers with the AD flag
    # On again for the next cases
    ${output}  ${rc} =    Configure DoT    "doh_enabled":true    true
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    Wait Until Keyword Succeeds    60s    5s    DoH answers    GET

Check if the 853 rule follows allowed networks
    Port 853 is open to any network
    Enable on the address    false
    Port 853 is limited to private networks
    Port 53 is limited to private networks

Check if a new certificate is put in use
    FOR    ${name}    IN    iana.org    nlnetlabs.nl    example.com
        Wait Until Keyword Succeeds    60s    5s    Query answers from the Internet    ${name} A    A
    END
    ${msg_before}  ${rrset_before} =    Unbound cache counts
    ${instance_before} =    Unbound server instance
    ${serial} =    Upload a test certificate
    Wait Until Keyword Succeeds    60s    2s    DoT serves the serial    ${serial}
    # reload_keep_cache loads the new files on Unbound 1.26.3, without a restart
    ${msg_after}  ${rrset_after} =    Unbound cache counts
    Should Be True    ${msg_after} > 0 and ${msg_after} >= ${msg_before}    msg=msg.cache.count ${msg_before} then ${msg_after}
    ${instance_after} =    Unbound server instance
    Should Be Equal    ${instance_after}    ${instance_before}    msg=unbound-server was restarted

Check if Let's Encrypt off turns DoT off
    ${output}  ${rc} =    Configure DoT    "lets_encrypt":false
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    DoT is saved as    False    False
    ${host} =    Module environment value    TRAEFIK_HOST
    Should Be Equal    ${host}    ${DOT_HOST}
    Wait Until Keyword Succeeds    30s    2s    Port 853 is free on the address
    ${rules} =    DoT rich rules of the address
    Should Be Empty    ${rules}
    ${state} =    Port 853 state of the address
    Should Be Equal    ${state}    free
    ${ports} =    Pod port bindings
    Should Be Equal    ${{ sorted($ports) }}    ${{ ['53/tcp', '53/udp'] }}
    DoH is saved as    False
    ${route} =    DoH route
    Should Be Empty    ${route}
