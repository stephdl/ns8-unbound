*** Settings ***
Documentation    Starts with no unbound instance on the node. Installs the module and leaves it
...    installed and disabled. Sets the globals module_id and port53_baseline.
Library    SSHLibrary
Resource    unbound.resource

*** Test Cases ***
Check if unbound is installed correctly
    ${baseline} =    Port 53 sockets
    Set Global Variable    ${port53_baseline}    ${baseline}
    ${output}  ${rc} =    Execute Command    add-module ${IMAGE_URL} 1
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    &{output} =    Evaluate    ${output}
    Set Global Variable    ${module_id}    ${output.module_id}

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
