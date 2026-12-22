*** Settings ***
Documentation    Expects the enabled instance of module_id. Disables it and checks that port 53 and
...    the firewall rules are free again.
Library    SSHLibrary
Resource    unbound.resource

*** Test Cases ***
Check if disabling frees port 53
    ${output}  ${rc} =    Configure module    false    ${ip}
    Should Be Equal As Integers    ${rc}  0    msg=${output}
    Services are not active
    Wait Until Keyword Succeeds    30s    2s    Port 53 is free on the address
    ${now} =    Port 53 sockets
    Should Be Equal    ${now}    ${port53_baseline}
    ${rules} =    DNS rich rules of the address
    Should Be Empty    ${rules}
    ${rules} =    DoT rich rules of the address
    Should Be Empty    ${rules}
