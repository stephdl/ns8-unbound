*** Settings ***
Library           SSHLibrary
Resource          unbound.resource

*** Variables ***
${SSH_KEYFILE}    %{HOME}/.ssh/id_ecdsa

*** Keywords ***
Connect to the node
    Open Connection   ${NODE_ADDR}
    Login With Public Key    root    ${SSH_KEYFILE}
    ${output} =    Execute Command    systemctl is-system-running  --wait
    Should Be True    '${output}' == 'running' or '${output}' == 'degraded'

*** Settings ***
Suite Setup       Connect to the Node
# The fake upstream and the test certificate outlive the files that create them
Suite Teardown    Run Keywords    Remove the fake upstream    AND    Remove the test certificate
