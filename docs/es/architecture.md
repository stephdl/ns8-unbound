# Arquitectura

[English](../architecture.md) · [Français](../fr/architecture.md) · **Español** · [Italiano](../it/architecture.md) · [Deutsch](../de/architecture.md)

Cómo funciona ns8-unbound por dentro. Para el uso diario del módulo, consulte la
[guía del administrador](admin-guide.md). Para los dispositivos, consulte la
[guía del cliente](client-guide.md).

Las decisiones de diseño y las respuestas del propietario están en el registro de decisiones de
[stephdl/dev#24](https://github.com/stephdl/dev/issues/24).

## Imágenes

El módulo tiene dos imágenes, ambas construidas por `build-images.sh`.

| Imagen | Contenido |
| --- | --- |
| `unbound` | El módulo en sí: `imageroot` y la interfaz. No tiene ningún contenedor en ejecución. |
| `unbound-server` | Alpine con Unbound, `drill` y `ca-certificates`. Las versiones de Alpine y Unbound están fijadas en `build-images.sh` y Renovate las actualiza. |

La imagen `unbound` lleva estas etiquetas:

- `org.nethserver.max-per-node=1`. El puerto 53 permite una instancia por nodo. El core solo
  aplica esta etiqueta en el diálogo de instalación del Centro de Software, no en la acción
  `add-module`.
- `org.nethserver.tcp-ports-demand=1`. El puerto TCP se usa para la ruta DoH.
- `org.nethserver.rootfull=0`. El módulo es rootless.
- `org.nethserver.authorizations`, consulte [Permisos](#permisos).
- `org.nethserver.min-core=3.16.0`.

El entrypoint de `unbound-server` hace tres cosas antes de arrancar Unbound:

1. Copia el ancla de confianza raíz de la imagen a `/var/lib/unbound/root.key` si falta el
   archivo, y después ejecuta `unbound-anchor`. Sin Internet, se usa el ancla almacenada.
2. Ejecuta `install-tls`, que escribe `/run/unbound-dot/dot.conf`. El archivo está vacío cuando
   DoT está desactivado o falta el certificado, así que el puerto 53 nunca depende de DoT.
3. Arranca `unbound -d`.

`unbound/unbound.conf` y `unbound/entrypoint.sh` siguen los archivos de ns8-pihole. La lista de
comprobación de publicación del README los compara y enumera las partes que difieren a
propósito: la dirección y el puerto de escucha, el paquete TLS, los include e `install-tls`.
Estas partes existen porque este módulo da servicio a la LAN y DoT, mientras que el Unbound de
Pi-hole solo escucha dentro de su pod.

## El pod

```mermaid
flowchart LR
    D["LAN devices"]
    B["DoH clients"]
    subgraph NS8["NS8 node"]
        FW["firewall, default zone<br/>53 and 853 on LISTEN_IP"]
        T["Traefik :443<br/>route unbound1, /dns-query"]
        subgraph Pod["rootless pod unbound"]
            U["unbound-server<br/>0.0.0.0:53, :853, :5380"]
        end
    end
    R["Root and authoritative<br/>DNS servers"]
    D -- "DNS, DoT" --> FW -- "LISTEN_IP:53, :853" --> U
    B -- "https://host/dns-query" --> T -- "127.0.0.1:TCP_PORT" --> U
    U --> R
```

Lo ejecutan dos unidades de usuario de systemd:

- `unbound.service` crea el pod `unbound`. Los argumentos de publicación salen de tres
  variables de `state/environment`: `DNS_PUBLISH`, `DOT_PUBLISH` y `DOH_PUBLISH`. Un
  `ExecCondition` omite el arranque mientras `ENABLED` no sea `True`.
- `unbound-server.service` ejecuta el contenedor en el pod. Está ligado a `unbound.service`.
  Monta el volumen `unbound` en `/var/lib/unbound`, y `state/unbound.d` y `state/tls-certs` en
  solo lectura.
  - Una comprobación de salud con `drill` pide la versión, `version.bind`, cada 30 segundos.
    Unbound la responde él mismo con un rechazo, sin Internet. Cualquier respuesta vale, y
    ningún nombre local ni reenvío puede cambiarla.
  - Tras tres fallos, podman reinicia el contenedor, en unos 2 a 3 minutos. Esto es para un
    Unbound bloqueado. El pod permanece.
  - Un corte no reinicia el contenedor. `get-health` informa de él.
  - El contenedor sí se reinicia tras una caída (`Restart=always`), con un guardado que lo
  requiere, con una actualización o cuando falla una recarga de certificado.
  - `unbound-anchor` solo se ejecuta al arrancar, así que un ancla de confianza antigua puede
    requerir un reinicio a mano.

Otras dos unidades ayudan:

- `get-certificate.service` obtiene el certificado DoT antes de que arranque el servidor. Se
  omite cuando DoT está desactivado.
- `cluster-names.timer` actualiza los nombres del clúster. Consulte
  [Nombres del clúster](#nombres-del-clúster).

El pod publica:

- `LISTEN_IP:53`, TCP y UDP, siempre.
- `LISTEN_IP:853`, solo TCP, con DoT.
- `127.0.0.1:TCP_PORT` hacia el puerto 5380 del contenedor, con DoH. Solo Traefik lo usa.

El pod no se une a ninguna red de Podman dedicada. Usa pasta, así que un puerto publicado
conserva la dirección real del cliente.

## Direcciones de origen con pasta

Unbound filtra los clientes con `access-control`, así que debe saber qué dirección de origen
muestra pasta. Se midieron dos casos en un nodo.

Un cliente del propio nodo, como un Samba DC o `dig`, que consulta una dirección de escucha
IPv4 de la interfaz de red de la ruta predeterminada. Pasta copia esa dirección en el pod, así
que no puede conservarla como origen. Podman 5.3 y posteriores arrancan pasta con
`--map-guest-addr 169.254.1.2`, y Unbound ve que la consulta viene de `169.254.1.2`. En modo
privado, `network.conf` tiene la línea `access-control: 169.254.1.2/32 allow`. La dirección no
está en la lista de orígenes privados, así que las reglas de cortafuegos y la lista de permitidos
de Traefik no cambian. El cortafuegos descarta un paquete remoto con este origen.

Para cualquier otra dirección de escucha, como una dirección IPv6 o una dirección de otra
interfaz, una consulta desde el nodo llega a Unbound con la dirección del nodo como origen. Una
dirección privada se permite como cualquier cliente privado. Una dirección pública se rechaza.

La publicación DoH en `127.0.0.1` también la entrega pasta a la dirección `eth0` del pod, con
una dirección del nodo como origen. Un proceso que escuche en el loopback del pod no recibe
nada. Por este motivo, `doh.conf` enlaza `0.0.0.0@5380` y define `interface-action allow` en
él. Es seguro porque el pod publica el puerto solo en el loopback del nodo. El puerto 53
mantiene el `access-control` de `network.conf`. Todos los clientes DoH llegan a Unbound desde
la misma dirección, así que comparten un único límite de tasa cuando "cualquier red" está
activado.

## Archivos de configuración

La imagen contiene `unbound.conf` con los ajustes fijos: el endurecimiento de DNSSEC, el ancla
de confianza, el socket de control y el paquete de autoridades de certificación. El módulo
escribe el resto en `state/unbound.d`, montado en solo lectura en el contenedor.

| Archivo | Lo escribe | Contenido |
| --- | --- | --- |
| `network.conf` | `10configure` | líneas `access-control`, y `ip-ratelimit: 1000` solo con "cualquier red" |
| `doh.conf` | `10configure` | El listener DoH, vacío mientras DoH está desactivado |
| `advanced.conf` | `10configure` | `log-queries`, `do-ip6` y, con el reenvío por TLS, la `forward-zone` raíz |
| `local.conf` | el compilador de zonas | Nombres locales, reenvíos, nombres del clúster |

Unbound lee el socket de control `/run/unbound.ctl` dentro del contenedor. El módulo llega a él
con `podman exec`. Nada escucha en el nodo para ello.

`tls-cert-bundle` se queda en `unbound.conf` y no en `advanced.conf`. Unbound construye su
contexto TLS saliente solo al arrancar, y una recarga no carga esa línea.

## Compilador de zonas

`imageroot/pypkg/unbound_zones.py` tiene una función pura, `compile(state)`. Lee el estado,
construye un modelo y escribe una sola vez el texto de `local.conf`. No hace ninguna E/S, así
que `unit-tests/` la ejecutan con pytest.

El modelo lo rellenan unos contribuyentes que se ejecutan en este orden:

1. `_domains`. Cada dominio declarado obtiene una zona: `static` para un dominio cerrado,
   `transparent` para uno abierto, `redirect` para un dominio comodín.
2. `_wildcards`. La dirección de un dominio comodín, y los registros con "todos los subdominios", se
   convierten en zonas `redirect` con `local-data`. Un valor comodín tiene una dirección IPv4 y
   una dirección IPv6 opcional, escritas como dos líneas `local-data`. Un comodín no tiene PTR.
3. `_records`. Un registro de un dominio declarado es `local-data` de esa zona. Un registro
   fuera de todo dominio obtiene su propia zona `transparent`, así que solo ese nombre es local
   y el resto de su dominio padre sigue viniendo de Internet.
4. `_cnames`. Un alias a un nombre que tiene una dirección, en los registros, en los nombres
   del clúster o bajo un comodín, se aplana a la dirección. Unbound no sigue un destino local,
   así que de otro modo los clientes glibc no obtendrían respuesta. Un alias a un nombre
   externo obtiene una zona `redirect` con el CNAME.
5. `_cluster`. Cada nombre del clúster es `local-data`, salvo que una fila manual o una
   exclusión lo ocupen, o que el relleno automático esté desactivado. Un nombre dentro de un
   dominio declarado va a esa zona. Un nombre fuera obtiene su propia zona `transparent`. Un
   nombre del clúster no tiene PTR.
6. `_ptrs`. Un registro con PTR obtiene una zona inversa, `transparent`, así que prevalece
   sobre las zonas vacías RFC 1918 que Unbound tiene por defecto.
7. `_forwards`. Cada reenvío escribe `domain-insecure` y `private-domain` para su dominio, una
   zona `transparent` y un bloque `forward-zone`. Los reenvíos de realm de Active Directory se
   unen aquí a los manuales, salvo que un reenvío manual o un nombre local ocupen el dominio.
8. `_exceptions`. Un nombre bajo un comodín sin zona propia respondería la dirección del
   comodín. Obtiene una zona `static`.

En Unbound prevalece la zona más específica, y por eso los reenvíos y las zonas PTR son zonas
`transparent` de su propio nombre.

Cada valor pasa por una última protección (`_safe`) antes de llegar al archivo. Un valor con un
carácter que no sea letra, dígito, punto, dos puntos o guion provoca un error, así que un
`dns.json` editado a mano no puede inyectar una línea de configuración.

`validate` devuelve errores de campo de NS8, como `cname_not_alone` o `duplicate_wildcard`. Las
acciones la llaman en el paso de entrada. Un `dns.json` restaurado o editado a mano no ha
pasado ninguna comprobación de entrada, así que `drop_invalid` omite cada fila incorrecta con
una advertencia, y una restauración nunca falla por ello.

## Respuestas caducadas

`serve-expired: yes` mantiene utilizable una respuesta durante 86400 segundos después de su TTL
(`serve-expired-ttl`). Unbound intenta primero obtener una nueva durante 1800 ms
(`serve-expired-client-timeout`) y después envía la antigua con un TTL de 30 como máximo
(`serve-expired-reply-ttl`). Un tiempo de espera de 0 enviaría respuestas antiguas todos los
días, incluso con los servidores funcionando. `reload_keep_cache` conserva las respuestas
antiguas. Un reinicio o un `reload` completo las descartan. "Vaciar todo" (`flush_zone .`)
descarta solo las respuestas cuyo TTL sigue corriendo. `get-health` vacía primero `iana.org`,
para que una respuesta antigua no pueda demostrar DNSSEC.

## Aplicación en caliente

`set-local-names`, `set-forwards`, `set-cluster-names`, la actualización cada hora y los
eventos del clúster se aplican sin reinicio, así que se conserva la caché.
`unbound_local.apply` hace esto:

1. Escribe `local.conf`.
2. Ejecuta `unbound-checkconf` sobre toda la configuración. Con el pod detenido, lo ejecuta en
   un contenedor de un solo uso de la misma imagen. Un archivo rechazado se restaura y la
   acción falla.
3. Escribe `dns.json`.
4. Espera hasta 30 segundos al socket de control y después ejecuta `reload_keep_cache`. Si eso
   falla, ejecuta `reload`, que descarta la caché. Si el socket sigue sin responder tras 30
   segundos, conserva los archivos nuevos, omite la recarga y devuelve éxito. Unbound los lee
   en su siguiente arranque.
5. Si la recarga falla, se restauran ambos archivos, para que el estado guardado coincida con
   lo que ejecuta Unbound.

`apply_if_changed` omite todo esto cuando el texto compilado no ha cambiado. Un archivo de
bloqueo serializa a los que escriben `dns.json`, `cluster-names.json` y `local.conf`.

`configure-module` reinicia ambas unidades, lo que descarta la caché, con estas excepciones:

- Solo ha cambiado `advanced.conf`: el registro de consultas, la recursión IPv6, el reenvío por
  TLS. Entonces basta una recarga. El guardado recurre a un reinicio cuando la recarga falla.
- Sigue siendo necesario un reinicio cuando ha cambiado alguna de `ENABLED`, `LISTEN_IP`,
  `DNS_ANY_NETWORK`, `TRAEFIK_HOST`, `TRAEFIK_LETS_ENCRYPT`, `DOT_ENABLED`, `DOH_ENABLED` o
  `AUTOFILL_ENABLED`, porque cambian los argumentos de publicación del pod o los listeners.
- Activar la recursión IPv6 necesita un pod que ya tenga IPv6. Un pod arrancado antes de que el
  nodo tuviera IPv6 debe reiniciarse.
- Activar el reenvío por TLS necesita un Unbound en ejecución que haya cargado
  `tls-cert-bundle` al arrancar.
- Deshabilitar el módulo detiene y deshabilita ambas unidades.

El manejador `certificate-changed` pone en uso un certificado DoT renovado. Obtiene los
archivos, ejecuta `install-tls` en el contenedor y recarga. Si eso falla, reinicia
`unbound-server.service`.

## Actualización

La acción del core `update-module` hace esto, en orden:

1. Descarga las nuevas imágenes, instala el nuevo `imageroot`, recarga las unidades de systemd
   y actualiza `state/environment`.
2. Ejecuta los scripts de `imageroot/update-module.d/` en orden alfabético. Un script que falla
   genera una advertencia en el journal, y se ejecuta el siguiente. Un script que no es
   ejecutable se omite.
3. Elimina la imagen `unbound-server` de la versión sustituida.

`20restart` ejecuta `try-restart` sobre `unbound.service` y `unbound-server.service`. Una
instancia en ejecución pasa a la nueva imagen y se pierde su caché. Una instancia parada sigue
parada, si está deshabilitada, detenida a mano o en fallo.

Una actualización no vuelve a escribir los archivos generados. Son `network.conf`, `doh.conf`,
`advanced.conf` y las variables `DNS_PUBLISH`, `DOT_PUBLISH` y `DOH_PUBLISH`. Un cambio en su
plantilla debe incluir un script en `imageroot/update-module.d/` que los vuelva a escribir, con
un número menor que `20restart`. `local.conf` no necesita script, porque la actualización cada
hora lo vuelve a compilar.

## Nombres del clúster

La función de relleno automático mantiene una instantánea del clúster en
`state/cluster-names.json`. La instantánea contiene datos en bruto:

- Los nodos, de la acción de clúster `list-nodes`: id, nombre, FQDN y `main_ip`.
- Los nombres de host de las rutas de Traefik, de `list-routes` del Traefik predeterminado de
  cada nodo. Solo `module-removed` deja fuera las rutas del módulo eliminado. La ruta DoH de
  este módulo también es un nombre del clúster.
- Los realms de Active Directory y la dirección de cada Samba DC, de `get-configuration` de
  cada DC que el clúster lista como proveedor `ldap` con `schema=ad`.

`unbound_zones` resuelve las direcciones en el momento de compilar: la sustitución del nodo, o
si no su `main_ip`. Un nodo cuyo `main_ip` es loopback o está vacío es desconocido, y sus
nombres no reciben respuesta.

La instantánea se reconstruye:

- Por `cluster-names.timer`, 2 minutos después del arranque y luego cada hora, con un retraso
  aleatorio de hasta 5 minutos.
- Por los eventos `hosts-changed` y `fqdn-changed`. El primero actualiza una segunda vez tras
  10 segundos, porque Traefik envía el evento antes de que su API liste la nueva ruta.
- Por `module-removed`, que deja fuera las rutas y el DC del módulo eliminado.
- Por `service-ldap-changed` de un módulo Samba, cuando se crea un DC o cambia su dirección.
  OpenLDAP envía el mismo evento, y se ignora.
- Por `configure-module` y `set-cluster-names`.

La actualización de los nombres hace lo que puede. Si falla una llamada al clúster, se mantiene la última
instantánea y la acción continúa. Un nodo sin métricas durante un momento, que `list-nodes`
muestra como `127.0.0.1` sin FQDN, conserva su último FQDN y dirección. Un nodo que ha salido
del clúster deja de aparecer en la lista, así que pierde sus nombres. Dos actualizaciones
pueden ejecutarse en paralelo, y una instantánea más antigua que la almacenada se descarta.

El reenvío de realm de Active Directory sigue a un DC en cualquier punto del clúster. Se
mantiene cuando el relleno automático está desactivado. No se comprueba contra las direcciones
que pasta copia en el pod: un DC de este nodo en una dirección de la interfaz de la ruta
predeterminada obtiene un reenvío que entra en bucle. La guía del administrador indica qué
hacer.

## Estado

`state/environment` contiene los ajustes que son un único valor cada uno:

| Variable | Significado |
| --- | --- |
| `ENABLED` | El resolvedor está encendido |
| `LISTEN_IP` | Dirección IPv4 donde se publica el puerto 53 |
| `DNS_ANY_NETWORK` | Cualquier red puede consultar |
| `AUTOFILL_ENABLED` | Responder a los nombres del clúster, activado por defecto |
| `TRAEFIK_HOST`, `TRAEFIK_LETS_ENCRYPT` | Nombre de host y solicitud de certificado |
| `DOT_ENABLED`, `DOH_ENABLED` | Interruptores de DoT y DoH |
| `LOG_QUERIES`, `IPV6_RECURSION`, `FORWARD_TLS` | Interruptores avanzados |
| `DNS_PUBLISH`, `DOT_PUBLISH`, `DOH_PUBLISH` | Argumentos de publicación de Podman, calculados |
| `DNS_FW_ADDRESS` | La dirección para la que se aplicaron las reglas de cortafuegos |

El core define además `TCP_PORT`, el puerto local de la ruta DoH, y `UNBOUND_SERVER_IMAGE`, la
imagen que ejecutan las unidades.

`state/dns.json` contiene las listas, con `"version": 1`: `domains`, `records`, `forwards`,
`cluster_exclusions`, `node_overrides` y `forward_tls_servers`. Una versión que no conoce hace
que las acciones fallen en lugar de sobrescribir el archivo. Un futuro cambio de esquema va en
`imageroot/update-module.d/`, nunca en la restauración.

`state/cluster-names.json` contiene la instantánea del clúster descrita arriba.

La copia de seguridad conserva `state/dns.json`, listado en
`imageroot/etc/state-include.conf`, y los valores de `state/environment` que lee la
restauración. No conserva:

- `cluster-names.json`. La restauración ejecuta `configure-module`, que lo vuelve a construir.
- El volumen `unbound`. El ancla de confianza vuelve desde la imagen.
- Los certificados de `state/tls-certs`, y los archivos generados de `state/unbound.d`.

La restauración y la clonación ejecutan `configure-module` con todos los campos salvo
`forward_tls_servers`, que vuelve en `dns.json`, y con `lets_encrypt`, `dot_enabled` y
`doh_enabled` en `false`, ya que no debe hacerse ninguna solicitud de certificado durante una
restauración. DoT y DoH vuelven desactivados, y el nombre de host se conserva. Si `LISTEN_IP`
no está en el nodo de destino, o el puerto 53 está ocupado allí, el módulo vuelve con
`enabled` en false y con todos los datos conservados. La interfaz muestra el aviso "Dirección
de escucha no disponible" solo cuando la dirección no existe en el nodo. Un puerto 53 ocupado
no muestra ningún aviso. La opción IPv6 y la lista del reenvío por TLS se conservan incluso en
un nodo sin IPv6, y las filas de servidores incorrectas se omiten con una advertencia, así que
una restauración nunca falla por ellas.

## Cortafuegos

`bin/apply-dns-firewall` gestiona las reglas ricas del módulo en la zona predeterminada. Cada
regla indica la dirección de escucha como destino, así que las reglas de ns8-pihole en el mismo
nodo no se tocan.

- Modo privado: 53/tcp y 53/udp, más 853/tcp con DoT, desde `10.0.0.0/8`, `172.16.0.0/12`,
  `192.168.0.0/16` y `100.64.0.0/10`. Una dirección de escucha IPv6 usaría `fc00::/7` y
  `fe80::/10`, pero por ahora la dirección de escucha es solo IPv4.
- "Cualquier red": los mismos puertos desde cualquier origen.

El script auxiliar añade las reglas nuevas antes de eliminar las antiguas, así que la LAN
conserva el puerto 53 durante un cambio. `DNS_FW_ADDRESS` recuerda la dirección de la última
ejecución, y una eliminación fallida se vuelve a intentar. El script recibe la dirección como
parámetro, sin suponer que es IPv4. Deshabilitar el módulo y `destroy-module` eliminan todas
las reglas.

La ruta DoH sigue la misma política. Traefik recibe `ip_allowlist` con todos los orígenes
privados, IPv6 incluido, o una lista vacía con "cualquier red".

## Permisos

`org.nethserver.authorizations` es `node:fwadm cluster:reader traefik@any:fulladm samba@any:reader`.

- `node:fwadm`: las reglas de cortafuegos.
- `cluster:reader`: `list-nodes`, para el FQDN y la dirección de los nodos.
- `samba@any:reader`: `get-configuration` de los Samba DC, para el realm y su dirección.
- `traefik@any:fulladm`: `set-certificate`, `set-route`, `get-route`, `delete-route` del
  Traefik de este nodo, y `list-routes` en el Traefik de todos los nodos.

El último es amplio a propósito. El core mantiene un solo rol por agente, así que la pareja
`traefik@any:reader` y `traefik@node:fulladm` no es fiable: cualquiera de las dos etiquetas
podía ganar, y `set-certificate` recibía un 403. El coste es tener administración de rutas y
certificados en todos los Traefik.

## Acciones y eventos

| Acción | Función |
| --- | --- |
| `configure-module` | Ajustes. Pasos: `05validate`, `07certificate`, `08route`, `10configure`, `12cluster_names`, `15local_names`, `20firewall`, `80start_services` |
| `get-configuration` | Ajustes, direcciones del nodo con el estado de los puertos 53 y 853 |
| `get-local-names`, `set-local-names` | Dominios y registros, la lista completa cada vez |
| `get-forwards`, `set-forwards` | Reenvíos, la lista completa cada vez |
| `get-cluster-names`, `set-cluster-names` | Filas del clúster, exclusiones, sustituciones de nodos, interruptor de relleno automático |
| `get-health` | Salud del contenedor, DNSSEC, puerto 53 saliente, servidores TLS, certificado |
| `get-statistics` | Contadores de `unbound-control stats_noreset` |
| `lookup`, `flush-cache` | Página Herramientas |
| `restore-module`, `clone-module` | Consulte [Estado](#estado) |

Eventos: `hosts-changed`, `fqdn-changed`, `module-removed`, `service-ldap-changed` actualizan
los nombres del clúster. `certificate-changed` recarga el certificado DoT.

La primera versión no tiene ninguna migración: `dns.json` empieza en la versión 1.

## Pruebas

- `unit-tests/` contiene pruebas pytest de `imageroot/pypkg`, primero del compilador, y de
  `unbound/unbound.conf`. `AGENTS.md` da el comando.
- `tests/` contiene la batería de Robot Framework, dividida por áreas, que se ejecuta en un
  nodo con la infraestructura de pruebas de NS8. La CI la ejecuta en dos escenarios: `install`
  instala la imagen que se prueba, y `update` instala la última versión publicada y después la
  actualiza a esa imagen.
