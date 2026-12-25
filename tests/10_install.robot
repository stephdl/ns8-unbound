*** Settings ***
Documentation    Starts with no unbound instance on the node. Installs the module. In the update
...    scenario, installs the stephdl forge release, enables it, updates it to IMAGE_URL and disables it.
...    Both scenarios leave the module on IMAGE_URL, disabled, with no address, local name or
...    forward. Sets the globals module_id and port53_baseline.
Library    SSHLibrary
Resource    unbound.resource

*** Test Cases ***
Check if unbound is installed correctly
    ${baseline} =    Port 53 sockets
    Set Global Variable    ${port53_baseline}    ${baseline}
    IF    '${SCENARIO}' == 'update'
        Enable the stephdl forge
        ${image} =    Set Variable    unbound
    ELSE
        ${image} =    Set Variable    ${IMAGE_URL}
    END
    ${output}  ${rc} =    Execute Command    add-module ${image} 1
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    &{output} =    Evaluate    ${output}
    Set Global Variable    ${module_id}    ${output.module_id}
    # A release run tests a version tag, and the forge may publish it before the test ends
    IF    '${SCENARIO}' == 'update'
        Should Not Be Equal    ${output.image_url}    ${IMAGE_URL}
        ...    msg=the forge already serves ${IMAGE_URL}, there is nothing to update from    values=False
    END

Check if an update restarts the resolver
    Skip If    '${SCENARIO}' != 'update'    scenario is ${SCENARIO}, nothing to update
    Choose the node address
    Enable on the address
    Save local names    ${LOCAL_NAMES}
    ${config} =    Read configuration
    Set Suite Variable    ${config_before}    ${config}
    ${ports} =    Pod port bindings
    Set Suite Variable    ${ports_before}    ${ports}
    ${old_image} =    Unbound server image
    ${old_instance} =    Unbound server instance
    Update the module to the tested image
    Wait Until Keyword Succeeds    60s    2s    Services are active
    ${expected} =    Module environment    UNBOUND_SERVER_IMAGE
    ${image} =    Unbound server image
    Should Be Equal    ${image}    ${expected}
    Should Not Be Equal    ${image}    ${old_image}
    ${instance} =    Unbound server instance
    Should Not Be Equal    ${instance}    ${old_instance}
    # podman image exists returns 1 for a missing image, any other code is an error
    ${rc} =    Execute Command    runagent -m ${module_id} podman image exists ${old_image}
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  1    msg=${old_image} is still on the node

Check if an update keeps the settings and the local names
    Skip If    '${SCENARIO}' != 'update'    scenario is ${SCENARIO}, nothing to update
    ${config} =    Read configuration
    # The addresses describe the node. A setting that the forge release does not know is not compared.
    ${keys} =    Evaluate    [k for k in $config_before if k != 'addresses']
    FOR    ${key}    IN    @{keys}
        Should Be Equal    ${config}[${key}]    ${config_before}[${key}]    msg=${key} changed
    END
    Local names are    ${LOCAL_NAMES}
    ${ports} =    Pod port bindings
    Should Be Equal    ${ports}    ${ports_before}
    Port 53 is limited to private networks
    Wait Until Keyword Succeeds    30s    2s    Query answers    nas.home.arpa A    A    192.168.1.10

Check if the updated module can be disabled again
    Skip If    '${SCENARIO}' != 'update'    scenario is ${SCENARIO}, nothing to update
    # The next cases and files expect the state of a new install
    Save local names    {"domains":[],"records":[]}
    ${output}  ${rc} =    Configure module    false    ${EMPTY}
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    Services are not active
    Wait Until Keyword Succeeds    30s    2s    Port 53 is free on the address
    ${now} =    Port 53 sockets
    Should Be Equal    ${now}    ${port53_baseline}

Module image limits the node to one instance
    # The core checks max-per-node only in the Software Center, so the test reads the label
    ${label} =    Execute Command
    ...    podman image inspect --format '{{index .Labels "org.nethserver.max-per-node"}}' ${IMAGE_URL}
    Should Be Equal As Strings    ${label.strip()}    1

No service starts at install
    ${output}  ${rc} =    Execute Command
    ...    runagent -m ${module_id} systemctl --user is-active unbound.service
    ...    return_rc=True
    Should Not Be Equal As Strings    ${output.strip()}    active
    ${now} =    Port 53 sockets
    Should Be Equal    ${now}    ${port53_baseline}

Check if the module has the cluster grants
    ${label} =    Execute Command
    ...    podman image inspect --format '{{index .Labels "org.nethserver.authorizations"}}' ${IMAGE_URL}
    ${grants} =    Evaluate    $label.split()
    # One Traefik grant: the core keeps a single role per agent, so a reader grant on any Traefik
    # next to fulladm on the node one would replace it in no fixed order. fulladm holds list-routes.
    FOR    ${grant}    IN    cluster:reader    traefik@any:fulladm    samba@any:reader
        Should Contain    ${grants}    ${grant}
    END
    Should Not Contain    ${grants}    traefik@any:reader
    ${traefik} =    Default Traefik
    ${role} =    Execute Command    redis-cli hget roles/module/${module_id} cluster
    Should Be Equal    ${role.strip()}    reader
    ${role} =    Execute Command    redis-cli hget roles/module/${module_id} module/${traefik}
    Should Be Equal    ${role.strip()}    fulladm

Check if auto-fill is on after install
    ${config} =    Read configuration
    Should Be Equal    ${config}[autofill_enabled]    ${TRUE}
    ${value} =    Execute Command    runagent -m ${module_id} printenv AUTOFILL_ENABLED
    Should Be Equal    ${value.strip()}    True
    ${rc} =    Execute Command    runagent -m ${module_id} systemctl --user is-enabled --quiet cluster-names.timer
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Check if get-cluster-names lists the node
    Refresh cluster names
    ${names} =    Read cluster names
    ${node} =    Node of the module
    ${ids} =    Evaluate    [n['node_id'] for n in $names['nodes']]
    Should Contain    ${ids}    ${{ int($node) }}
    Should Be Equal    ${names}[autofill_enabled]    ${TRUE}

Check if get-health reports a disabled module
    ${health} =    Read health
    Should Be Equal    ${health}[enabled]    ${FALSE}
    Should Be Equal    ${health}[unbound_server]    ${NONE}
    Should Be Equal    ${health}[dns][dnssec]    ${NONE}
    Should Be Equal    ${health}[dns][outgoing_53]    ${NONE}

# Last: an update on the same tag removes IMAGE_URL from the root storage, where the label cases read it
Check if an update keeps a disabled module stopped
    Update the module to the tested image
    ${config} =    Read configuration
    Should Be Equal    ${config}[enabled]    ${FALSE}
    Services are not active
    Services are not enabled
    ${rc} =    Run the restart hook
    Should Be Equal As Integers    ${rc}  0
    Services are not active
    ${now} =    Port 53 sockets
    Should Be Equal    ${now}    ${port53_baseline}
