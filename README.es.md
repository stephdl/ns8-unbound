# ns8-unbound

[English](README.md) · [Français](README.fr.md) · **Español** · [Italiano](README.it.md) · [Deutsch](README.de.md)

Resolvedor DNS recursivo privado con validación DNSSEC para [NethServer 8](https://github.com/NethServer/ns8-core).

El módulo ejecuta [Unbound](https://nlnetlabs.nl/projects/unbound/) en un pod de Podman rootless. No bloquea publicidad. Responde a sus nombres locales, reenvía los dominios elegidos a otros servidores DNS, completa los nombres del clúster y puede ofrecer DNS over TLS y DNS over HTTPS.

## Documentación

- [Guía del administrador](docs/es/admin-guide.md): instalación, ajustes, nombres locales, reenvío, DoT y DoH, herramientas, copia de seguridad.
- [Guía del cliente](docs/es/client-guide.md): configurar los dispositivos, DHCP, DoT y DoH.
- [Arquitectura](docs/es/architecture.md): cómo funciona el módulo por dentro.

## Instalación

Ejecute una instancia por nodo. `add-module` no bloquea una segunda, pero el puerto 53 sí. Cree
una instancia del módulo con:

    add-module ghcr.io/stephdl/unbound:latest 1

La salida del comando devuelve el nombre de la instancia. Ejemplo:

    {"module_id": "unbound1", "image_name": "unbound", "image_url": "ghcr.io/stephdl/unbound:latest"}

El módulo se instala deshabilitado. Abra su página Ajustes, elija la dirección de escucha y habilite el resolvedor. Consulte la [guía del administrador](docs/es/admin-guide.md#ajustes).

## Desinstalación

    remove-module --no-preserve unbound1

## Lista de comprobación de publicación

- Compare `unbound/unbound.conf`, `unbound/entrypoint.sh` y la comprobación de salud `drill` de `imageroot/systemd/user/unbound-server.service` con [stephdl/ns8-pihole](https://github.com/stephdl/ns8-pihole). Deben coincidir, salvo en las partes que cada módulo necesita: el comentario de cabecera, la línea `interface` (`0.0.0.0@53` aquí, `127.0.0.1@5335` en Pi-hole), `tls-cert-bundle`, las dos líneas `include:`, la línea `install-tls` de `entrypoint.sh` y el puerto de la comprobación de salud.

## Ejecutar las pruebas en local

Este módulo usa la infraestructura de pruebas estándar de NS8. Para saber cómo ejecutar la batería de pruebas en local, consulte la sección [Running tests locally](https://github.com/NethServer/ns8-github-actions/blob/v1/README.md#running-tests-locally) del README de ns8-github-actions.

## Traducciones

La interfaz está traducida al inglés, francés, italiano, alemán, español, portugués, portugués
de Brasil, euskera, árabe, tamil y ucraniano, en `ui/public/i18n/<lang>/translation.json`.
Este README y las páginas de `docs/` están traducidos al francés, español, italiano y alemán,
en `README.<lang>.md` y `docs/<lang>/`.
