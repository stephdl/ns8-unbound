*** Settings ***
Documentation    Expects the enabled instance of module_id. Removes it with its Traefik route.
...    Last file of the suite.
Library    SSHLibrary
Resource    unbound.resource

*** Test Cases ***
Check if unbound is removed correctly
    # DoH on, so the removal has a route to delete
    Set the DoT environment    True
    Enable on the address
    ${traefik} =    Default Traefik
    ${route} =    DoH route    ${traefik}
    Should Not Be Empty    ${route}
    ${rc} =    Execute Command    remove-module --no-preserve ${module_id}
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    ${route} =    DoH route    ${traefik}
    Should Be Empty    ${route}
