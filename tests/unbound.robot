*** Settings ***
Library    SSHLibrary

*** Variables ***
${ADMIN_USER}    admin
${ADMIN_PASSWORD}    Nethesis,1234
${module_id}    ${EMPTY}
${port53_baseline}    ${EMPTY}

*** Keywords ***
Login to cluster-admin
    New Page    https://${NODE_ADDR}/cluster-admin/
    Fill Text    text="Username"    ${ADMIN_USER}
    Click    button >> text="Continue"
    Fill Text    text="Password"    ${ADMIN_PASSWORD}
    Click    button >> text="Log in"
    Wait For Elements State    css=#main-content    visible    timeout=10s

Unbound server is active
    ${rc} =    Execute Command    runagent -m ${module_id} systemctl --user is-active --quiet unbound-server.service
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

*** Test Cases ***
Check if unbound is installed correctly
    ${baseline} =    Execute Command    ss -lntuH | grep ':53 ' || true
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
    ${now} =    Execute Command    ss -lntuH | grep ':53 ' || true
    Should Be Equal    ${now}    ${port53_baseline}

Take screenshots
    [Tags]    ui
    Import Library    Browser
    New Browser    chromium    headless=True
    New Context    ignoreHTTPSErrors=True
    Login to cluster-admin
    Go To    https://${NODE_ADDR}/cluster-admin/#/apps/${module_id}
    Wait For Elements State    iframe >>> h2 >> text="Status"    visible    timeout=10s
    Sleep    5s
    Take Screenshot    filename=${OUTPUT DIR}/browser/screenshot/1._Status.png
    Go To    https://${NODE_ADDR}/cluster-admin/#/apps/${module_id}?page=settings
    Wait For Elements State    iframe >>> h2 >> text="Settings"    visible    timeout=10s
    Sleep    5s
    Take Screenshot    filename=${OUTPUT DIR}/browser/screenshot/2._Settings.png
    Close Browser

Check if unbound can be configured
    ${rc} =    Execute Command    api-cli run module/${module_id}/configure-module --data '{}'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Unbound server keeps root.key across a restart
    Wait Until Keyword Succeeds    60s    2s    Unbound server is active
    ${rc} =    Execute Command    runagent -m ${module_id} podman exec unbound-server test -s /var/lib/unbound/root.key
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    # The entrypoint recreates root.key when it is missing, so only the marker proves the volume persists
    ${rc} =    Execute Command    runagent -m ${module_id} podman exec unbound-server touch /var/lib/unbound/persist-marker
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    ${rc} =    Execute Command    runagent -m ${module_id} systemctl --user restart unbound-server.service
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    Wait Until Keyword Succeeds    60s    2s    Unbound server is active
    ${rc} =    Execute Command    runagent -m ${module_id} podman exec unbound-server test -e /var/lib/unbound/persist-marker
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    ${rc} =    Execute Command    runagent -m ${module_id} podman exec unbound-server test -s /var/lib/unbound/root.key
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Nothing listens on 53 after start
    ${now} =    Execute Command    ss -lntuH | grep ':53 ' || true
    Should Be Equal    ${now}    ${port53_baseline}

Check if unbound is removed correctly
    ${rc} =    Execute Command    remove-module --no-preserve ${module_id}
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
