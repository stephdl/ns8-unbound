*** Settings ***
Documentation    Expects the installed and disabled instance of module_id. Opens each page of the
...    UI in a headless browser and takes screenshots. Changes nothing on the node.
Library    SSHLibrary
Resource    unbound.resource

*** Variables ***
${ADMIN_USER}    admin
${ADMIN_PASSWORD}    Nethesis,1234

*** Keywords ***
Login to cluster-admin
    New Page    https://${NODE_ADDR}/cluster-admin/
    Fill Text    text="Username"    ${ADMIN_USER}
    Click    button >> text="Continue"
    Fill Text    text="Password"    ${ADMIN_PASSWORD}
    Click    button >> text="Log in"
    Wait For Elements State    css=#main-content    visible    timeout=10s

*** Test Cases ***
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
    Go To    https://${NODE_ADDR}/cluster-admin/#/apps/${module_id}?page=about
    Wait For Elements State    iframe >>> h2 >> text="About"    visible    timeout=10s
    Wait For Elements State    iframe >>> text=Unbound 1.    visible    timeout=10s
    Take Screenshot    filename=${OUTPUT DIR}/browser/screenshot/3._About.png
    Go To    https://${NODE_ADDR}/cluster-admin/#/apps/${module_id}?page=local-names
    Wait For Elements State    iframe >>> h2 >> text="Local names"    visible    timeout=10s
    # Cluster names may fill the Records tab, so its empty state is not waited for
    Wait For Elements State    iframe >>> text="Cluster nodes"    visible    timeout=10s
    Sleep    5s
    Take Screenshot    filename=${OUTPUT DIR}/browser/screenshot/4._Local_names.png
    Go To    https://${NODE_ADDR}/cluster-admin/#/apps/${module_id}?page=forwarding
    Wait For Elements State    iframe >>> h2 >> text="Forwarding"    visible    timeout=10s
    Wait For Elements State    iframe >>> text="No forward yet"    visible    timeout=10s
    Take Screenshot    filename=${OUTPUT DIR}/browser/screenshot/5._Forwarding.png
    Go To    https://${NODE_ADDR}/cluster-admin/#/apps/${module_id}?page=local-names&view=cluster
    Wait For Elements State    iframe >>> h2 >> text="Local names"    visible    timeout=10s
    Wait For Elements State    iframe >>> text="Fill names from the cluster"    visible    timeout=10s
    Sleep    5s
    Take Screenshot    filename=${OUTPUT DIR}/browser/screenshot/6._Cluster_nodes.png
    Go To    https://${NODE_ADDR}/cluster-admin/#/apps/${module_id}?page=tools
    Wait For Elements State    iframe >>> h2 >> text="Tools"    visible    timeout=10s
    Wait For Elements State    iframe >>> text="Flush the cache"    visible    timeout=10s
    Take Screenshot    filename=${OUTPUT DIR}/browser/screenshot/7._Tools.png
    Close Browser
