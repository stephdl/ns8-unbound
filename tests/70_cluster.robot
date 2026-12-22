*** Settings ***
Documentation    Expects the enabled instance and the fake upstream of 60_wildcards. Checks the names
...    filled from the cluster: override, Traefik routes, exclusions, node events and a
...    node without metrics. Leaves auto-fill on with the test route removed.
Library    SSHLibrary
Resource    unbound.resource

*** Test Cases ***
Check if an override sets the address of the cluster names
    Save cluster names
    ${names} =    Read cluster names
    ${node} =    Node of the module
    ${override} =    Evaluate    [n['address'] for n in filter(lambda n, i=int($node): n['node_id'] == i, $names['nodes'])]
    Should Be Equal    ${override}    ${{ [$OVERRIDE_IP] }}
    ${fqdn} =    Node FQDN
    # Without the metrics module the node has no FQDN
    IF    $fqdn
        Wait Until Keyword Succeeds    30s    2s    Query answers    ${fqdn} A    A    ${OVERRIDE_IP}
    END
    ${output}  ${error}  ${rc} =    Set cluster names
    ...    {"exclusions":[],"node_overrides":[{"node_id":${node},"address":"127.0.0.1"}]}
    Should Be Equal As Integers    ${rc}  3    msg=${output}${error}
    ${errors} =    Evaluate    json.loads($output)    modules=json
    ${found} =    Evaluate    list(filter(lambda e: e['field'] == 'node_overrides.0.address' and e['error'] == 'loopback_address_refused', $errors))
    Should Not Be Empty    ${found}    msg=${output}

Check if a Traefik route adds its name without a restart
    ${msg_before}  ${rrset_before} =    Unbound cache counts
    ${instance_before} =    Unbound server instance
    Add the test route
    # The hosts-changed event refreshes the names, no action of the module is called
    Wait Until Keyword Succeeds    60s    2s    Query answers    ${ROUTE_HOST} A    A    ${OVERRIDE_IP}
    ${instance_after} =    Unbound server instance
    Should Be Equal    ${instance_after}    ${instance_before}    msg=unbound-server was restarted
    ${msg_after}  ${rrset_after} =    Unbound cache counts
    Should Be True    ${msg_after} >= ${msg_before}    msg=msg.cache.count ${msg_before} then ${msg_after}
    Should Be True    ${rrset_after} >= ${rrset_before}    msg=rrset.cache.count ${rrset_before} then ${rrset_after}

Check if lookup tells a cluster name
    Wait Until Keyword Succeeds    30s    2s    Lookup answers    ${ROUTE_HOST}    A    cluster    insecure    ${OVERRIDE_IP}

Check if module-removed leaves out the routes of the removed module
    # A real module-removed of the route instance would make Traefik delete the route too,
    # so the skip is checked with the script, while the route still exists in Traefik
    Local conf has the name    ${ROUTE_HOST}
    Refresh cluster names    --skip-module    ${ROUTE_INSTANCE}
    Local conf lacks the name    ${ROUTE_HOST}
    Refresh cluster names
    Local conf has the name    ${ROUTE_HOST}
    # The event runs the handler: a module with no route leaves the names as they are
    ${node} =    Node of the module
    ${since} =    Execute Command    date +%s
    Execute Command    redis-cli publish cluster/event/module-removed '{"module":"robotgone1","node":${node}}'
    Wait Until Keyword Succeeds    60s    2s    Journal shows a completed handler since    ${since.strip()}    cluster/event/module-removed
    # The handler read the module field and passed it to the script
    Journal of the module shows since    ${since.strip()}    the routes of module robotgone1 are left out
    Local conf has the name    ${ROUTE_HOST}
    [Teardown]    Run Keywords    Refresh cluster names    AND    Local conf has the name    ${ROUTE_HOST}

Check if fqdn-changed refreshes the names
    ${node} =    Node of the module
    ${since} =    Execute Command    date +%s
    Execute Command    redis-cli publish node/${node}/event/fqdn-changed '{"node":${node}}'
    Wait Until Keyword Succeeds    60s    2s    Journal shows a refresh since    ${since.strip()}

Check if a manual record and an exclusion win over a cluster name
    ${data} =    Evaluate    json.dumps(dict(json.loads($LOCAL_NAMES), records=json.loads($LOCAL_NAMES)['records'] + [{'name': $ROUTE_HOST, 'type': 'A', 'value': '192.0.2.88', 'ptr': False}]))    modules=json
    Save local names    ${data}
    Wait Until Keyword Succeeds    30s    2s    Query answers    ${ROUTE_HOST} A    A    192.0.2.88
    Local conf lacks the name    ${ROUTE_HOST}
    Save local names    ${LOCAL_NAMES}
    Wait Until Keyword Succeeds    30s    2s    Query answers    ${ROUTE_HOST} A    A    ${OVERRIDE_IP}
    Save cluster names    ["${ROUTE_HOST}"]
    Local conf lacks the name    ${ROUTE_HOST}
    ${names} =    Read cluster names
    ${excluded} =    Evaluate    [n['excluded'] for n in filter(lambda n, h=$ROUTE_HOST: n['name'] == h, $names['names'])]
    Should Be Equal    ${excluded}    ${{ [True] }}
    [Teardown]    Run Keywords    Save local names    ${LOCAL_NAMES}    AND    Save cluster names

Check if auto-fill off removes the cluster names
    ${instance_before} =    Unbound server instance
    Save cluster names    autofill=false
    Local conf lacks the name    ${ROUTE_HOST}
    ${config} =    Read configuration
    Should Be Equal    ${config}[autofill_enabled]    ${FALSE}
    Save cluster names
    Local conf has the name    ${ROUTE_HOST}
    ${instance_after} =    Unbound server instance
    Should Be Equal    ${instance_after}    ${instance_before}    msg=unbound-server was restarted
    [Teardown]    Save cluster names

Check if a failed list-nodes keeps cluster-names.json
    # Same data, other bytes: a refresh that succeeds writes the file again
    ${text} =    Execute Command    runagent -m ${module_id} cat cluster-names.json
    ${compact} =    Evaluate    json.dumps(json.loads($text))    modules=json
    Write a module file    cluster-names.json    ${compact}
    ${before} =    Execute Command    runagent -m ${module_id} sha256sum cluster-names.json
    ${output}  ${rc} =    Execute Command
    ...    api-cli run cluster/revoke-actions --data '[{"action":"list-*","to":"reader","on":"cluster"}]'
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    ${error} =    Refresh cluster names
    Should Contain    ${error}    WARNING
    ${after} =    Execute Command    runagent -m ${module_id} sha256sum cluster-names.json
    Should Be Equal    ${after}    ${before}
    [Teardown]    Grant list actions on the cluster back

Check if a node without metrics keeps its last address
    # Set first, the teardown reads them even after a skip
    @{units} =    Create List
    ${metrics} =    Execute Command    redis-cli get cluster/default_instance/metrics
    ${metrics} =    Set Variable    ${metrics.strip()}
    Skip If    not $metrics    No metrics instance: list-nodes cannot report 127.0.0.1 on purpose
    ${before} =    Node main address
    Skip If    not $before['known']    The metrics have no address of the node yet
    ${units} =    Prometheus units    ${metrics}
    Skip If    not $units    No Prometheus unit in ${metrics}
    Execute Command    runagent -m ${metrics} systemctl --user stop @{units}
    # list-nodes now gives 127.0.0.1 and no FQDN: the last FQDN and address of the node are kept
    Refresh cluster names
    ${after} =    Node main address
    Should Be Equal    ${after}[known]    ${TRUE}
    Should Be Equal    ${after}[main_ip]    ${before}[main_ip]
    Should Be Equal    ${after}[fqdn]    ${before}[fqdn]
    ${output}  ${error}  ${rc} =    Set cluster names    {"exclusions":[],"node_overrides":[]}
    Should Be Equal As Integers    ${rc}  0    msg=${output}${error}
    Local conf has the name    ${ROUTE_HOST}    ${before}[main_ip]
    [Teardown]    Start Prometheus again    ${metrics}    @{units}

Check if get-forwards has no automatic forward without Samba
    ${output}  ${error}  ${rc} =    Execute Command
    ...    api-cli run module/${module_id}/get-forwards --data '{}' | /usr/local/agent/pyenv/bin/python3 -c 'import json,sys,jsonschema; d=json.load(sys.stdin); jsonschema.validate(d, json.load(open("/home/${module_id}/.config/actions/get-forwards/validate-output.json"))); print(json.dumps(d))'
    ...    return_rc=True  return_stderr=True
    Should Be Equal As Integers    ${rc}  0    msg=${error}
    ${forwards} =    Evaluate    json.loads($output)    modules=json
    Should Be Empty    ${forwards}[automatic_forwards]

Check if a realm forward to a pod address is not written
    ${sources} =    Pod source addresses
    ${own} =    Set Variable    ${sources}[0]
    ${text} =    Execute Command    runagent -m ${module_id} cat cluster-names.json
    ${realms} =    Evaluate    [{'domain': 'self.example.test', 'servers': [$own]}, {'domain': 'mixed.example.test', 'servers': [$own, '192.0.2.53']}]
    ${data} =    Evaluate    json.dumps(dict(json.loads($text), realms=$realms))    modules=json
    Write a module file    cluster-names.json    ${data}
    # set-forwards compiles from the stored snapshot, the stored forwards stay as they are
    Save forwards    ${FORWARDS}
    ${conf} =    Local conf
    Should Not Contain    ${conf}    name: "self.example.test."
    Should Contain    ${conf}    name: "mixed.example.test."
    ${block} =    Evaluate    re.search(r'name: "mixed\\.example\\.test\\.".*?(?=^forward-zone:|\\Z)', $conf, re.S | re.M).group(0)    modules=re
    Should Contain    ${block}    forward-addr: 192.0.2.53
    Should Not Contain    ${block}    forward-addr: ${own}
    # The action output must match the schema the module ships
    ${output}  ${error}  ${rc} =    Execute Command
    ...    api-cli run module/${module_id}/get-forwards --data '{}' | /usr/local/agent/pyenv/bin/python3 -c 'import json,sys,jsonschema; d=json.load(sys.stdin); jsonschema.validate(d, json.load(open("/home/${module_id}/.config/actions/get-forwards/validate-output.json"))); print(json.dumps(d))'
    ...    return_rc=True  return_stderr=True
    Should Be Equal As Integers    ${rc}  0    msg=${error}
    ${forwards} =    Evaluate    json.loads($output)    modules=json
    ${rows} =    Evaluate    {r['domain']: r for r in $forwards['automatic_forwards']}
    Should Be Equal    ${rows}[self.example.test][own_servers]    ${{ [$own] }}
    Should Be Equal    ${rows}[self.example.test][overridden]    ${FALSE}
    Should Be Equal    ${rows}[mixed.example.test][own_servers]    ${{ [$own] }}
    Should Be Equal    ${rows}[mixed.example.test][overridden]    ${FALSE}
    Should Be Equal    ${rows}[mixed.example.test][servers]    ${{ sorted([$own, '192.0.2.53'], key=lambda a: tuple(map(int, a.split('.')))) }}
    [Teardown]    Run Keywords    Refresh cluster names
    ...    AND    Local conf lacks the realms

Check if deleting the route removes its name
    Delete the test route
    Wait Until Keyword Succeeds    60s    2s    Local conf lacks the name    ${ROUTE_HOST}
    [Teardown]    Run Keywords    Delete the test route    AND    Save cluster names

*** Keywords ***
Local conf lacks the realms
    ${conf} =    Local conf
    Should Not Contain    ${conf}    name: "self.example.test."
    Should Not Contain    ${conf}    name: "mixed.example.test."
