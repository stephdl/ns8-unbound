# Guía del administrador

[English](../admin-guide.md) · [Français](../fr/admin-guide.md) · **Español** · [Italiano](../it/admin-guide.md) · [Deutsch](../de/admin-guide.md)

Esta guía es para el administrador de NS8 que gestiona el módulo. La configuración de los
dispositivos está en la [guía del cliente](client-guide.md). El funcionamiento interno del
módulo está en [arquitectura](architecture.md).

Los ejemplos usan la instancia `unbound1`, el dominio `example.org` y las direcciones de
documentación `192.0.2.0/24`, `198.51.100.0/24` y `203.0.113.0/24`. Sustitúyalas por las
suyas.

## Qué hace el módulo

ns8-unbound es un resolvedor DNS recursivo privado con validación DNSSEC y sin bloqueo de
publicidad. También responde a los nombres que usted declare, reenvía algunos dominios a otros
servidores DNS y completa por sí mismo los nombres del clúster. DNS over TLS (DoT) y DNS over
HTTPS (DoH) son opcionales.

El menú tiene seis páginas: Estado, Nombres locales, Reenvío, Herramientas, Ajustes y Acerca
de.

## Antes de instalar

El módulo publica el puerto 53, TCP y UDP, en una dirección del nodo. Esa dirección debe tener
libre el puerto 53. Otros servidores DNS del nodo pueden estar ocupándolo. Consulte
[Conflictos de puertos](#conflictos-de-puertos).

Solo puede ejecutarse una instancia por nodo.

Todos los dispositivos consultan al resolvedor en esta dirección. Asigne al nodo una dirección
fija, o una reserva DHCP en su router.

## Instalación

```sh
add-module ghcr.io/stephdl/unbound:latest 1
```

La salida del comando devuelve el nombre de la instancia, por ejemplo `unbound1`.

El módulo se instala deshabilitado. No arranca ningún servicio y nada nuevo ocupa el
puerto 53. Actívelo en Ajustes.

## Ajustes

Rellene la página Ajustes, o ejecute `configure-module`:

```sh
api-cli run module/unbound1/configure-module --data - <<EOF
{
  "enabled": true,
  "listen_ip": "192.0.2.10",
  "dns_any_network": false
}
EOF
```

`enabled`, `listen_ip` y `dns_any_network` son obligatorios. Los demás campos son opcionales.
Un campo que omita conserva su valor guardado.

- `enabled`: **Habilitar el resolvedor DNS**. Desactivado, detiene el pod y elimina las reglas
  de cortafuegos.
- `listen_ip`: **Dirección de escucha**. Una dirección IPv4 del nodo. Solo está vacía cuando
  `enabled` es false.
- `dns_any_network`: **Responder a consultas de cualquier red**.
- `autofill_enabled`: responder a los nombres del clúster. Consulte
  [Relleno automático](#relleno-automático-desde-el-clúster).
- `host`, `lets_encrypt`, `dot_enabled`, `doh_enabled`: consulte
  [DoT y DoH](#dns-over-tls-y-dns-over-https).
- `log_queries`: consulte [Registro de consultas](#registro-de-consultas).
- `ipv6_recursion`: consulte [Recursión IPv6](#recursión-ipv6).
- `forward_tls`, `forward_tls_servers`: consulte [Reenvío por TLS](#reenvío-por-tls).

Cada dirección del nodo en la lista **Dirección de escucha** muestra el estado del puerto 53:
"puerto 53 libre", "puerto 53 en uso" o "puerto 53 usado por esta instancia".

En un nodo con dirección pública, como un servidor en la nube, la lista también muestra las
direcciones de la interfaz pública. Elija la dirección de la red privada cuando los clientes
estén en ella. Elija la dirección pública solo para ofrecer DoT a dispositivos de Internet. El
puerto 53 permanece cerrado a los orígenes públicos mientras **Responder a consultas de
cualquier red** está desactivado. Una consulta enviada desde el propio nodo a una dirección de
la interfaz de la ruta predeterminada no obtiene respuesta, porque pasta copia esas direcciones
en el pod.

Un guardado reinicia el pod, lo que vacía la caché, salvo cuando solo han cambiado los ajustes
avanzados. Consulte [arquitectura](architecture.md#aplicación-en-caliente). El interruptor de la pestaña
Nodos del clúster usa en cambio `set-cluster-names`, así que conserva la caché.

### Errores

| Código | Significado |
| --- | --- |
| `listen_ip_unknown` | La dirección no es una dirección IPv4 de este nodo |
| `port_53_in_use` | Otro programa ocupa el puerto 53 en esta dirección |
| `port_853_in_use` | Otro programa ocupa el puerto 853 en esta dirección, con DoT |
| `dot_requires_lets_encrypt` | DoT necesita un nombre de host y Let's Encrypt |
| `doh_requires_lets_encrypt` | DoH necesita un nombre de host y Let's Encrypt |
| `invalid_host` | El nombre de host está vacío con Let's Encrypt activado, o no es un nombre de host con al menos un punto |
| `lets_encrypt_failed` | Traefik no ha podido solicitar el certificado |
| `domain_already_used_in_traefik` | Otra ruta de Traefik ya sirve este nombre de host |
| `doh_route_failed` | Traefik no ha podido crear la ruta DoH |
| `ipv6_unavailable` | La recursión IPv6 está activada y el nodo no tiene IPv6 utilizable |

Los errores del reenvío por TLS están en [esa sección](#reenvío-por-tls).

### Deshabilitado tras una restauración

Una restauración o un clon en un nodo que no tiene la dirección guardada, o donde el puerto 53
está ocupado, vuelve deshabilitado. Se conservan todos los datos. Cuando la dirección guardada
no existe en el nodo, la página Ajustes muestra el aviso **Dirección de escucha no
disponible**. Cuando el puerto 53 está ocupado, no aparece ningún aviso: el resolvedor
simplemente está apagado. En ambos casos, elija una dirección libre y vuelva a habilitar el
resolvedor.

## Conflictos de puertos

La página Ajustes y `configure-module` comprueban el puerto con un `bind()` real en la
dirección. Un puerto ocupado da **El puerto 53 ya está en uso en esta dirección**, código
`port_53_in_use`.

La dirección de escucha es una dirección global del nodo. El stub de loopback de
`systemd-resolved` en `127.0.0.53` nunca entra en conflicto con ella.

| Módulo en el mismo nodo | Cómo ocupa el puerto 53 | ¿Puede ejecutarse junto a ns8-unbound? |
| --- | --- | --- |
| ns8-pihole | Todas las direcciones del nodo | No, sea cual sea la dirección que use ns8-unbound |
| ns8-adguard-home | Las direcciones que usted elija, o todas | Sí en otra dirección, si AdGuard Home no escucha en todas |
| Samba DC | Su propia dirección dedicada | Sí en otra dirección. Consulte [Active Directory](#active-directory) |
| ns8-dnsmasq con DNS activado | Todas las direcciones de su interfaz de red | Solo en una dirección de otra interfaz |

ns8-pihole con DoT activado también ocupa `0.0.0.0:853`. Bloquea DoT de ns8-unbound en todo el
nodo.

Para liberar un puerto, desactive el otro servicio DNS, o muévalo a otra dirección.

## Redes permitidas

Por defecto, solo las redes privadas pueden consultar el resolvedor:

- `10.0.0.0/8`
- `172.16.0.0/12`
- `192.168.0.0/16`
- `100.64.0.0/10`

El módulo abre el puerto 53 en el cortafuegos solo para estos orígenes. También escribe las
líneas `access-control` correspondientes en Unbound. La ruta DoH de Traefik y las líneas
`access-control` aceptan además los rangos IPv6 privados `fc00::/7` y `fe80::/10`. Los puertos
53 y 853 están en una dirección IPv4, así que solo se llega a ellos por IPv4. Los clientes del
propio nodo, como un Samba DC o `dig`, también están permitidos.

Active **Responder a consultas de cualquier red** para aceptar cualquier origen. La página
muestra entonces la advertencia **Resolvedor abierto**:

> Cualquier equipo que alcance esta dirección puede usar el resolvedor. Las consultas están
> limitadas por cliente, pero conviene restringir el acceso con un firewall externo para evitar
> abusos.

En este modo, Unbound limita cada dirección de cliente a 1000 consultas por segundo
(`ip-ratelimit`). El límite está desactivado en modo privado. Un resolvedor abierto a Internet
puede usarse en ataques de amplificación DNS, así que no active esta opción salvo que la
necesite, y ponga un cortafuegos delante.

El puerto 853 (DoT) y la ruta DoH siguen el mismo ajuste. Los dispositivos fuera de las redes
privadas solo pueden usarlos cuando esta opción está activada. Todos los clientes DoH llegan a
Unbound desde la misma dirección, así que comparten un único límite de tasa.

## Nombres locales

La página Nombres locales tiene dos pestañas: Registros y Nodos del clúster. Los cambios se
aplican de inmediato, sin reinicio, y se conserva la caché. Si el resolvedor está apagado, los
nombres se guardan y responden cuando lo habilite. Ambas pestañas tienen un cuadro de búsqueda
que filtra la tabla por el texto mostrado, direcciones incluidas.

### Registros

Un registro tiene un nombre, un tipo y un valor:

- `A`: una dirección IPv4.
- `AAAA`: una dirección IPv6.
- `CNAME`: un alias de otro nombre.

Ejemplo: el nombre `nas.home.arpa` con la dirección `192.0.2.20`.

Un registro no necesita ningún dominio. Un nombre responde por sí solo, y los demás nombres de
su dominio padre siguen viniendo de Internet, salvo que los cubra un dominio definido en la
línea de comandos (consulte Dominios más abajo).

**Responder a búsquedas inversas (PTR)** añade un registro inverso a un registro `A` o `AAAA`,
de modo que una búsqueda de la dirección devuelve el nombre. Un alias no tiene búsqueda
inversa.

**Responder también para todos los subdominios** convierte un registro `A` o `AAAA` en un
comodín. Para el nombre `apps.home.arpa`, el propio nombre y todos los nombres por debajo
responden la dirección. No tiene PTR, porque una dirección puede servir muchos nombres. Un
alias no puede ser un comodín.

Un nombre con su propio registro por debajo de un comodín responde su propio registro. La
página lo marca como **Excepción, se creará una zona dedicada**. Un nombre reenviado por debajo
de un comodín va a su reenvío.

Reglas para las filas:

- Un alias es el único registro de su nombre (`cname_not_alone`).
- Los alias no pueden apuntar unos a otros (`cname_loop`).
- Un alias a un nombre de un dominio cerrado necesita un registro para ese destino
  (`cname_target_unknown`).
- Un alias que apunta fuera de este servidor oculta los nombres que están por debajo de él
  (`name_below_cname_alias`).
- Un nombre no puede ser a la vez un dominio definido en la línea de comandos y un registro que
  responde para todos los subdominios (`wildcard_is_domain`).
- Se rechazan el mismo registro dos veces (`duplicate_record`) y dos comodines en un mismo
  nombre (`duplicate_wildcard`).
- Un nombre reenviado no puede ser un alias ni un comodín (`cname_is_forwarded`,
  `wildcard_is_forwarded`). Elimine primero su reenvío.

Los nombres se validan: letras, dígitos y guiones, separados por puntos (`invalid_name`). Las
demás comprobaciones de la página:

- Un tipo distinto de `A`, `AAAA` o `CNAME` (`invalid_type`).
- Un valor que no es una dirección IPv4 para `A` (`invalid_ipv4`), o que no es una dirección
  IPv6 para `AAAA` (`invalid_ipv6`). Se rechaza una dirección IPv6 con un ámbito `%`.
- Un destino de alias que no es un nombre válido (`invalid_cname_target`).
- Un alias con **Responder también para todos los subdominios** (`subdomains_on_cname`).

### Línea de comandos

`set-local-names` recibe la lista completa cada vez, y `get-local-names` la devuelve:

```sh
api-cli run module/unbound1/set-local-names --data - <<EOF
{
  "domains": [
    {"name": "home.arpa", "mode": "closed"}
  ],
  "records": [
    {"name": "nas.home.arpa", "type": "A", "value": "192.0.2.20", "ptr": true},
    {"name": "files.home.arpa", "type": "CNAME", "value": "nas.home.arpa", "ptr": false},
    {"name": "apps.example.org", "type": "A", "value": "192.0.2.30", "ptr": false, "subdomains": true}
  ]
}
EOF
```

#### Dominios

Un dominio indica qué ocurre con los nombres que usted no ha añadido. Un registro no necesita
ninguno, y la mayoría de las instalaciones no tienen ninguno. La página no muestra los
dominios. Los conserva cuando añade, edita o elimina un registro. Elija un modo:

- **closed**: solo existen los registros que añada. Los demás nombres del dominio no existen y
  responden NXDOMAIN, nunca se buscan en Internet.
- **open**: sus registros responden primero. Los demás nombres del dominio se buscan en
  Internet. Los registros simples sin dominio hacen lo mismo y son la forma preferida.
- **wildcard**: todos los nombres del dominio responden una dirección IPv4 y una dirección IPv6
  opcional (`address` y `address6`). Sin la dirección IPv6, una búsqueda IPv6 devuelve una
  respuesta vacía. Un registro con **Responder también para todos los subdominios** hace lo
  mismo y es la forma preferida.

Unbound ya responde NXDOMAIN para los nombres de `home.arpa` que no tienen registro, así que
`home.arpa` no necesita un dominio cerrado. Para otro, use un subdominio de un dominio que
posea, como `lan.example.org`. Se rechazan:

- `.local`, que está reservado para mDNS (`local_domain_refused`).
- Los dominios inversos como `168.192.in-addr.arpa` (`reverse_domain_refused`). Las búsquedas
  inversas se crean a partir de sus registros.
- Un dominio que además se reenvía (`domain_is_forwarded`). Elimine primero su reenvío.
- Un dominio que aparece dos veces (`duplicate_domain`).

Para listar los dominios, ejecute `get-local-names`. Devuelve los `domains` y los `records`:

```sh
api-cli run module/unbound1/get-local-names --data '{}'
```

Para eliminar un dominio, vuelva a enviar las dos listas completas sin él. `set-local-names`
sustituye ambas listas, así que copie también los registros de la salida, o se borrarán.
Eliminar un dominio conserva sus registros. Los nombres sin registro siguen entonces a un
dominio padre, un registro comodín o un alias, si existe. En caso contrario, se buscan en
Internet.

## Reenvío

El reenvío envía las consultas sobre un dominio a los servidores DNS que indique, en lugar de
buscar en Internet. Úselo para nombres que solo existen en su red: un dominio de Active
Directory, los nombres que asigna el DHCP de su router, las búsquedas inversas de su LAN, una
sede remota por VPN. Todos los demás nombres los sigue resolviendo el módulo. Un cuadro de
búsqueda filtra la lista de reenvíos.

Un reenvío tiene un dominio y una lista de servidores. Un servidor es `IP` o `IP#port`, por
ejemplo `198.51.100.10` o `198.51.100.11#5300`. Un reenvío tiene de 1 a 8 servidores. En la
página, sepárelos con comas o espacios. En la línea de comandos, `set-forwards` recibe un array
JSON.

El módulo configura las excepciones de DNSSEC y de direcciones privadas para el dominio, así
que las respuestas privadas y las zonas sin firmar funcionan. Las consultas de un dominio
reenviado no se validan con DNSSEC.

Se rechazan los servidores cuando son:

- IPv6 (`ipv6_server_refused`). Por ahora, los servidores de reenvío son solo IPv4.
- Loopback o `0.0.0.0` (`loopback_server_refused`).
- De formato incorrecto (`invalid_server`) o con un puerto incorrecto (`invalid_port`).
- Una dirección que lleva de vuelta al módulo (`own_address_refused`): cualquier dirección de
  la interfaz de red de la ruta predeterminada del nodo, y la dirección de escucha en el
  puerto 53. Pasta copia esas direcciones en el pod, así que la consulta nunca saldría del módulo.
  Para reenviar a un servidor DNS de este nodo, use una dirección de otra interfaz.

Un dominio no se puede reenviar cuando es un dominio local, un alias o un comodín de Nombres
locales (`forward_is_local_domain`, `forward_is_cname_alias`, `forward_is_wildcard`), o cuando
ya se reenvía (`duplicate_forward`).

### Zonas inversas

Para reenviar las búsquedas inversas de una LAN, escriba su red en **Red**, por ejemplo
`192.0.2.0/24`. La página rellena **Dominio** con la zona inversa, `2.0.192.in-addr.arpa`. Solo
las redes `/8`, `/16` y `/24` funcionan así.

### Active Directory

Un controlador de dominio Samba del clúster añade por sí mismo un reenvío para su realm.
Aparece en la lista con la etiqueta **Active Directory**. Se añade en menos de un minuto cuando
se crea el DC, y sigue los cambios de su dirección (evento `service-ldap-changed`). Sigue a un
DC en cualquier punto del clúster y se mantiene cuando el relleno automático está desactivado,
así que los inicios de sesión siguen funcionando. Un reenvío que añada para el mismo dominio lo
reemplaza, y la fila automática muestra **Reemplazado por un reenvío manual**. Un dominio
local, un alias o un comodín de Nombres locales con el mismo nombre también lo reemplaza.

El reenvío automático no se comprueba contra las direcciones de este nodo. Si el DC se ejecuta
en este nodo, en una dirección de la interfaz de red de la ruta predeterminada del nodo, el
reenvío entra en bucle: pasta copia esa dirección en el pod, así que la consulta nunca sale del
módulo y el realm no se resuelve. Ponga el DC, o la dirección de escucha del módulo, en otra
interfaz. O añada un reenvío manual para el realm a una dirección a la que el pod pueda llegar.
El reenvío manual reemplaza al automático. Esto no puede ocurrir cuando esa interfaz tiene una
dirección pública: ns8-samba no la ofrece para el DC.

La configuración recomendada es dejar que el Samba DC reenvíe sus demás consultas a
ns8-unbound.

1. Asigne a ns8-unbound una dirección de escucha que no sea la dirección del DC.
2. Configure esa dirección como reenviador DNS del Samba DC.
3. Mantenga los clientes del dominio con el DC como servidor DNS.

El controlador de dominio responde a los nombres de AD. Todo lo demás va a ns8-unbound, con
validación DNSSEC. El DC es un cliente del nodo o de su LAN, y ambos están permitidos en modo
privado.

### Línea de comandos

```sh
api-cli run module/unbound1/set-forwards --data - <<EOF
{
  "forwards": [
    {"domain": "ad.example.org", "servers": ["198.51.100.10", "198.51.100.11"]},
    {"domain": "2.0.192.in-addr.arpa", "servers": ["198.51.100.10"]}
  ]
}
EOF
```

## Relleno automático desde el clúster

En la pestaña Nodos del clúster de Nombres locales, el interruptor **Rellenar nombres desde el
clúster** responde a:

- El nombre de host de cada ruta de Traefik del clúster, con la dirección del nodo que la
  sirve.
- El FQDN de cada nodo, con la dirección del nodo.
- El nombre de host DoH de este módulo, cuando DoH está activado.

El cambio se aplica al momento y conserva la caché. El interruptor está activado tras la
instalación. Cuando está desactivado, los nombres del clúster no reciben respuesta, pero el
reenvío de Active Directory se mantiene.

La dirección de cada nodo viene del clúster. La tabla muestra la **Dirección del clúster**, una
**Sustitución** y la **Dirección en uso**. Un nodo sin dirección utilizable, por ejemplo uno en
`127.0.0.1`, aparece con la dirección desconocida, y sus nombres no reciben respuesta. Defina una
sustitución con la dirección IPv4 del nodo en su LAN cuando la dirección del clúster sea
incorrecta o desconocida. Una sustitución se rechaza cuando no es una dirección IPv4
(`invalid_ipv4`), cuando es loopback o `0.0.0.0` (`loopback_address_refused`), cuando el nodo
no existe (`invalid_node_id`) o cuando el nodo ya tiene una (`duplicate_override`).

La pestaña Registros también lista los nombres del clúster. Fíltrelos con **Origen**: Manual o
Clúster. Para un nombre del clúster puede:

- **Excluir** el nombre, para que no reciba respuesta. **Incluir** lo recupera.
- Añadir un registro manual para el mismo nombre. El registro manual prevalece, y la fila del
  clúster muestra **Reemplazado por un registro manual**.

Los nombres se actualizan aproximadamente cada hora, y de inmediato cuando cambia una ruta, un
FQDN, un Samba DC o un módulo. Si el clúster no responde, se mantienen los últimos nombres. Un
nodo que ha salido del clúster pierde sus nombres.

## DNS over TLS y DNS over HTTPS

Ambos necesitan un nombre de host y un certificado Let's Encrypt. En Ajustes, rellene:

- **Nombre de host**: un nombre público para este servidor, por ejemplo `dns.example.org`. El
  puerto 80 debe llegar al Traefik de este nodo para la solicitud del certificado. Para DoH, el
  nombre debe resolver al Traefik de este nodo. Para DoT, el nombre debe llegar a la dirección
  de escucha en el puerto 853, directamente o mediante una redirección NAT. DoT se publica solo
  en la dirección de escucha. Con una dirección de escucha de LAN y un nombre público, los
  dispositivos fuera de la LAN fallan salvo que el router redirija el puerto 853 hacia ella.
- **Solicitar certificado Let's Encrypt**: activado.

Después active una o ambas:

- **DNS over TLS (puerto 853)**: Unbound ofrece DoT en la dirección de escucha, puerto 853.
- **DNS over HTTPS**: Traefik sirve `https://dns.example.org/dns-query` en el puerto 443 y lo
  envía a Unbound. Ningún otro módulo debe tener ya una ruta para este nombre de host
  (`domain_already_used_in_traefik`).

Ambas siguen **Responder a consultas de cualquier red**. En modo privado, solo los orígenes
privados llegan a ellas. Con DoH, todos los clientes comparten el límite de tasa de "cualquier
red". Consulte [Redes permitidas](#redes-permitidas).

Un cambio del nombre de host pide a Traefik un certificado nuevo. Una renovación pone en uso el
certificado nuevo con una recarga, sin reinicio. Si desactiva Let's Encrypt, DoT y DoH se
desactivan con él. La página le advierte antes de guardar.

La página Estado muestra el nombre de host DoT, la URL DoH con un botón para copiar, y una fila
**Certificado**. Indica si el certificado servido es un certificado Let's Encrypt válido, quién
lo ha emitido y cuándo caduca. Comprueba el certificado servido por DoT, o por DoH cuando DoT
está desactivado. Un certificado que caduca en menos de 14 días se señala.

Una restauración o un clon traen Let's Encrypt, DoT y DoH desactivados. El nombre de host se
conserva. Active primero de nuevo **Solicitar certificado Let's Encrypt**, y después DoT y DoH.
Activar solo DoT o DoH falla con `dot_requires_lets_encrypt` o `doh_requires_lets_encrypt`.

```sh
api-cli run module/unbound1/configure-module --data - <<EOF
{
  "enabled": true,
  "listen_ip": "192.0.2.10",
  "dns_any_network": false,
  "host": "dns.example.org",
  "lets_encrypt": true,
  "dot_enabled": true,
  "doh_enabled": true
}
EOF
```

## Reenvío por TLS

Algunas redes bloquean el puerto 53 de salida. Con **Reenvío por TLS**, el módulo envía a los
servidores que usted elija, por TLS en el puerto 853, todos los nombres que no son locales, del
clúster ni reenviados.

Actívelo en Ajustes, en Avanzado, y añada los **Servidores TLS**. Escriba cada uno como
`IPv4#name`, por ejemplo `203.0.113.53#dns.example.net`. Aquí `#name` es el nombre TLS del
servidor, que Unbound comprueba contra su certificado. No es un puerto como en Reenvío. El
puerto es siempre 853. No hay ninguna lista predeterminada.

El paquete de autoridades de certificación de la imagen unbound-server comprueba los
certificados. Unbound comprueba el servidor cuando se conecta, no cuando usted guarda.

Es un interruptor manual. No hay paso automático al puerto 53 cuando fallan todos los
servidores, porque un cambio silencioso filtraría las consultas que este modo protege. La
página Estado muestra una fila por servidor, **Servidor TLS** con **Accesible, certificado
válido**, **No accesible** o **Certificado no válido**, y un resumen de salud indica cuándo
cambiar.

Reglas:

- `forward_tls_servers_required`: añada al menos un servidor, o desactive el modo.
- `tls_name_required`: añada el nombre TLS después de `#`.
- `invalid_tls_name`: use el nombre de host del certificado, no un puerto.
- `invalid_server`: use una dirección IPv4 seguida de `#name`.
- `ipv6_server_refused` y `loopback_server_refused`: como en los reenvíos.
- `own_address_refused`: la dirección lleva de vuelta a este servidor. La dirección de escucha
  se rechaza en cualquier puerto, porque el puerto 853 puede ser el DoT de este módulo. Se
  acepta una dirección de otra interfaz del nodo, como una dirección VPN.
- `duplicate_server`: el servidor ya está en la lista.

```sh
api-cli run module/unbound1/configure-module --data - <<EOF
{
  "enabled": true,
  "listen_ip": "192.0.2.10",
  "dns_any_network": false,
  "forward_tls": true,
  "forward_tls_servers": ["203.0.113.53#dns.example.net", "203.0.113.54#dns.example.net"]
}
EOF
```

## Herramientas

La página Herramientas solo funciona mientras el resolvedor está en ejecución.

**Consultar un nombre** pregunta a este servidor un nombre y un tipo (`A`, `AAAA`, `CNAME`,
`MX`, `NS`, `PTR`, `SOA`, `SRV`, `TXT`, `CAA`), como lo haría un dispositivo de su red. La
respuesta puede salir de la caché. El resultado muestra:

- La respuesta, y los registros de la respuesta con su TTL.
- El estado DNSSEC: **Seguro** (firmado y validado), **Inseguro** (sin firma), **Inválido** (la
  comprobación de la firma falló, los dispositivos no reciben respuesta) o **Desconocido**.
- El origen: Nombres locales, Clúster, Reenvío o Internet (recursión). Es una estimación a
  partir de los ajustes guardados. Con el reenvío por TLS activado, Internet (recursión)
  significa los servidores TLS.
- El tiempo de consulta.

**Vaciar la caché** elimina un nombre de la caché, así que la siguiente consulta lo obtiene de
nuevo. **Vaciar todo** descarta las respuestas en caché que no han caducado. Unbound sigue en
ejecución y se conservan las estadísticas.

Cuando no llega una respuesta nueva, Unbound sirve la última conocida, durante un día como
máximo después de que caducara. Por eso, evite **Vaciar todo** durante un corte. Una respuesta
antigua también puede ocultar un dominio cuyo DNSSEC está roto: vacíe su nombre para ver el
fallo.

Ambas herramientas fallan con `server_not_running` cuando el resolvedor está apagado. Desde la
línea de comandos:

```sh
api-cli run module/unbound1/lookup --data '{"name": "www.iana.org", "type": "A"}'
api-cli run module/unbound1/flush-cache --data '{"name": "example.com"}'
api-cli run module/unbound1/flush-cache --data '{"all": true}'
```

La página Estado muestra las estadísticas desde la última recarga: consultas, tasa de aciertos
de la caché y consultas limitadas por tasa.

## Registro de consultas

**Registro de consultas** está en Ajustes, en Avanzado. Está desactivado por defecto. Actívelo
solo para diagnosticar los problemas de un cliente.

Nota de privacidad, tal como la muestra la página:

> Cada consulta se escribe en el registro del clúster con la dirección del cliente y el nombre
> consultado. Cualquiera que pueda leer los registros del clúster puede verlas. Actívelo solo
> para diagnosticar problemas.

El registro va al journal del nodo y al registro del clúster con la retención del clúster. No
se almacena nada en el contenedor, y el módulo no tiene visor de registros.

Los fallos se registran siempre, incluso con el registro de consultas desactivado. Cuando un
nombre no obtiene respuesta, el motivo aparece en el journal, por ejemplo una firma DNSSEC que
no se valida:

```sh
journalctl -t unbound-server | grep -E 'SERVFAIL|validation failure' | grep example.org
```

## Recursión IPv6

**Recursión IPv6** permite al resolvedor llegar a los servidores DNS superiores por IPv6. Los
clientes siguen conectándose por IPv4, porque la dirección de escucha es solo IPv4. Está
desactivada por defecto.

El guardado se rechaza con `ipv6_unavailable` cuando el nodo no tiene una dirección IPv6 global
o no tiene una ruta IPv6 predeterminada. Si el ajuste ya estaba activado, por ejemplo tras una
restauración en un nodo sin IPv6, se conserva, se muestra deshabilitado y no se aplica.

## Copia de seguridad y restauración

El módulo se incluye en la copia de seguridad de NS8. La copia conserva los ajustes, y sus
dominios, registros, reenvíos, exclusiones, sustituciones de nodos y servidores TLS. No
conserva los nombres del clúster, que se reconstruyen, el ancla de confianza, que se vuelve a
crear a partir de la imagen, ni los certificados.

Tras una restauración o un clon:

- Let's Encrypt, DoT y DoH están desactivados. Active primero de nuevo Let's Encrypt, y después
  DoT y DoH.
- Si la dirección de escucha guardada no está en el nodo nuevo, o el puerto 53 está ocupado
  allí, el módulo queda deshabilitado hasta que elija una dirección.
- Los nombres del clúster vuelven tras la primera actualización.

## Actualización

```sh
update-module ghcr.io/stephdl/unbound:latest unbound1 --force
```

`--force` vuelve a descargar la imagen. Sin él, una instancia instalada desde `latest` no se
actualiza.

Una actualización reinicia el resolvedor. El DNS se detiene durante un breve tiempo y la caché
se vacía. Los ajustes y los nombres locales se conservan.

Una instancia que estaba parada antes de la actualización sigue parada:

- Si está deshabilitada, habilítela en Ajustes cuando la necesite.
- Si había fallado o se había detenido a mano, corrija la causa y después guarde en Ajustes.

## Página Estado

La página Estado muestra el estado del módulo, la dirección de escucha con un botón para
copiar, la salud y las estadísticas.

- **Salud** muestra **Todo correcto** o el número de problemas. Comprueba los contenedores,
  **Validación DNSSEC**, **DNS saliente (puerto 53)**, la fecha de **Ancla de confianza
  actualizada** y el certificado. **Internet bloqueado** significa que ningún servidor raíz
  responde en el puerto 53. **Fallo de DNSSEC** significa que la validación de un nombre
  firmado ha fallado.
- Con el reenvío por TLS activado, la comprobación del puerto 53 saliente se sustituye por una
  fila por cada servidor TLS.
- **Configure sus dispositivos** da la dirección que debe poner en su servidor DHCP. Consulte
  la [guía del cliente](client-guide.md).

## Desinstalación

```sh
remove-module --no-preserve unbound1
```

Esto elimina las reglas de cortafuegos, la ruta DoH y, cuando ninguna otra ruta usa el nombre,
la solicitud de Let's Encrypt.
