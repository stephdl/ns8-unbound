# Guía del cliente

[English](../client-guide.md) · [Français](../fr/client-guide.md) · **Español** · [Italiano](../it/client-guide.md) · [Deutsch](../de/client-guide.md)

Esta guía es para quien configura la red y los dispositivos: el router, los ordenadores y los
teléfonos. El administrador de NS8 le da la dirección del resolvedor y, si lo ha activado, el
nombre de host para DNS over TLS y DNS over HTTPS. La página Estado del módulo muestra estos
valores en **Configure sus dispositivos**.

Los ejemplos usan la dirección `192.0.2.10` y el nombre de host `dns.example.org`.

## Cómo usa un dispositivo el resolvedor

Un dispositivo pide a su servidor DNS la dirección de cada nombre. Si ese servidor es el
resolvedor, responde desde su caché, desde los nombres locales de su red o preguntando él mismo
a Internet. Por el camino comprueba las firmas DNSSEC. Un nombre con una firma rota no obtiene
respuesta. No bloquea la publicidad.

El resolvedor también conoce los nombres de su red que ha añadido el administrador, como
`nas.home.arpa`, y los nombres de host del clúster NS8.

## El router

Lo mejor es configurar el resolvedor una sola vez en el router. Todos los dispositivos lo
reciben entonces junto con su dirección, sin cambiar nada en ellos.

1. Abra la página de administración de su router.
2. Busque los ajustes de DHCP o de LAN.
3. Ponga `192.0.2.10` como primer servidor DNS. Deje vacío el segundo si puede. Un dispositivo
   puede usar cualquiera de los dos, y un segundo servidor público se saltaría sus nombres
   locales.
4. Guarde. Los dispositivos reciben el nuevo servidor DNS cuando renuevan su dirección.
   Desconéctelos y vuelva a conectarlos, o reinícielos, para aplicarlo de inmediato.

Algunos routers de proveedores de Internet no permiten cambiar el servidor DNS que reparten. En
ese caso, desactive el servidor DHCP del router y use otro servidor DHCP, o configure la
dirección en cada dispositivo como se indica más abajo.

Si usa un dominio de Active Directory, el controlador de dominio es el servidor DNS de los
equipos del dominio. El administrador configura el resolvedor como reenviador del controlador.
No modifique esos equipos.

### Solo redes privadas

Por defecto, el resolvedor solo responde a direcciones privadas: `10.0.0.0/8`, `172.16.0.0/12`,
`192.168.0.0/16` y `100.64.0.0/10`. DoH también acepta los rangos IPv6 privados `fc00::/7` y
`fe80::/10`. Un dispositivo fuera de ellos, por ejemplo un teléfono con datos móviles, no
obtiene respuesta en el puerto 53 salvo que el administrador haya abierto el resolvedor a
cualquier red.

## Un solo dispositivo

Use este método cuando no pueda cambiar el router.

### Windows

1. Abra **Configuración > Red e Internet**, después su conexión y luego **Hardware properties**
   (propiedades de hardware).
2. Junto a **DNS server assignment** (asignación del servidor DNS), haga clic en **Editar** y
   elija **Manual**.
3. Active **IPv4** y escriba `192.0.2.10` como **DNS preferido**. Deje vacío **DNS
   alternativo**.
4. Guarde.

### Linux con NetworkManager

Sustituya `"Wired connection 1"` por el nombre de su conexión, que muestra
`nmcli connection show`:

```sh
nmcli connection modify "Wired connection 1" ipv4.dns 192.0.2.10 ipv4.ignore-auto-dns yes
nmcli connection up "Wired connection 1"
```

### Linux con systemd-resolved

Defina el servidor en `/etc/systemd/resolved.conf`:

```ini
[Resolve]
DNS=192.0.2.10
```

Después reinicie el resolvedor:

```sh
sudo systemctl restart systemd-resolved
```

### macOS

1. Abra **Ajustes del Sistema > Red**, después su conexión y luego **Detalles**.
2. Abra **DNS**, elimine los servidores de la lista, añada `192.0.2.10` y haga clic en **OK**
   (Aceptar).

### IPv6

Si su red reparte direcciones IPv6, el router también puede repartir un servidor DNS IPv6. Los
dispositivos pueden entonces consultarlo en lugar del resolvedor. Desactive el servidor DNS
IPv6 del router. El resolvedor solo responde en una dirección IPv4.

## DNS over TLS

Use DNS over TLS (DoT) en los dispositivos que salen de la red local, como teléfonos con datos
móviles o portátiles en otras redes. Las consultas van cifradas y llegan al resolvedor por el
puerto 853.

El administrador debe activarlo antes. Necesita un nombre de host con un certificado Let's
Encrypt, y el nombre de host debe llegar al puerto 853 de la dirección de escucha,
directamente o mediante una redirección NAT del router. Para los dispositivos fuera de sus
redes privadas, el administrador debe además abrir el resolvedor a cualquier red. Pídaselo.

El cliente debe usar el nombre de host, por ejemplo `dns.example.org`. Es el nombre que el
dispositivo contrasta con el certificado. Una dirección IP no funciona.

### Android

Android 9 y posteriores tienen DNS privado. Abra los ajustes de red, busque **DNS privado**,
elija **Nombre de host del proveedor de DNS privado** y escriba `dns.example.org`. Los nombres
de los menús cambian de un fabricante a otro. En muchos teléfonos está en
**Ajustes > Redes e Internet**.

El modo de nombre de host es estricto. Si no se puede llegar al servidor o el certificado
falla, el teléfono se queda sin DNS en esa red. Si los nombres dejan de resolverse, vuelva a
poner DNS privado en **Automático**.

### iOS y macOS

Se necesita iOS 14 o macOS 11 o posterior. No existe un ajuste sencillo para DoT. Use un perfil
de configuración con una carga útil de ajustes DNS. Guarde esto como `dns-dot.mobileconfig` y
sustituya el nombre de host y los UUID:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>PayloadType</key><string>Configuration</string>
  <key>PayloadVersion</key><integer>1</integer>
  <key>PayloadIdentifier</key><string>org.example.dns.dot</string>
  <key>PayloadUUID</key><string>11111111-1111-4111-8111-111111111111</string>
  <key>PayloadDisplayName</key><string>DNS over TLS</string>
  <key>PayloadContent</key>
  <array>
    <dict>
      <key>PayloadType</key><string>com.apple.dnsSettings.managed</string>
      <key>PayloadVersion</key><integer>1</integer>
      <key>PayloadIdentifier</key><string>org.example.dns.dot.settings</string>
      <key>PayloadUUID</key><string>22222222-2222-4222-8222-222222222222</string>
      <key>PayloadDisplayName</key><string>Private resolver</string>
      <key>DNSSettings</key>
      <dict>
        <key>DNSProtocol</key><string>TLS</string>
        <key>ServerName</key><string>dns.example.org</string>
      </dict>
    </dict>
  </array>
</dict>
</plist>
```

Envíe el archivo al dispositivo e instálelo desde los ajustes de perfiles. Después active el
ajuste DNS en **Ajustes > General > VPN & Device Management > DNS** (VPN y gestión de
dispositivos) en iOS, o en **Ajustes del Sistema** en macOS.

### Linux con systemd-resolved

En `/etc/systemd/resolved.conf`, o en un archivo drop-in, escriba la dirección, después `#` y
el nombre de host:

```ini
[Resolve]
DNS=192.0.2.10#dns.example.org
DNSOverTLS=yes
```

Después reinicie el resolvedor:

```sh
sudo systemctl restart systemd-resolved
```

Fuera de la red local, la dirección debe ser una que llegue al puerto 853 del resolvedor, por
ejemplo una dirección pública con una redirección de puertos en su router. Un portátil que se
mueve entre la LAN y el exterior necesita un router con NAT loopback en la LAN, o el DNS falla
allí. Otra opción es configurar DoT por conexión en lugar de en el archivo global.

### Windows

DoT no es fiable en Windows. Use DoH en Windows, o configure el router. Windows 11 tiene DoH en
**Configuración > Red e Internet**, en los ajustes DNS de la conexión: ponga la dirección del
resolvedor como servidor DNS, elija **Activado (plantilla manual)** y pegue la URL DoH. En
versiones anteriores de Windows, use DoH en el navegador. Consulte
[Chrome, Edge y Brave](#chrome-edge-y-brave).

### Comprobar DNS over TLS

Consulte un nombre con una herramienta que hable DoT. `kdig` viene con el paquete
`knot-dnsutils`:

```sh
kdig +tls-ca +tls-hostname=dns.example.org @dns.example.org example.org
```

Obtendrá una respuesta. El comando falla si el certificado no coincide con el nombre, que es lo
mismo que comprueban los teléfonos.

## DNS over HTTPS

Use DNS over HTTPS (DoH) en un navegador o en un sistema que pida una URL. Las consultas
parecen tráfico web en el puerto 443. El administrador debe activarlo antes. Necesita un nombre
de host con un certificado Let's Encrypt, y el nombre de host debe llegar al puerto 443 del
nodo NS8. Para los dispositivos fuera de sus redes privadas, el administrador debe además abrir
el resolvedor a cualquier red. La URL es:

```
https://dns.example.org/dns-query
```

Cópiela desde la página Estado.

### Firefox

1. Abra **Ajustes > Privacidad & Seguridad**.
2. En **DNS sobre HTTPS**, elija **Protección máxima** o **Protección aumentada**.
3. Elija **Personalizado** como proveedor y pegue la URL.

### Chrome, Edge y Brave

1. Abra la configuración y busque **DNS seguro**. En Chrome está en
   **Privacidad y seguridad > Seguridad**.
2. Active **Usar DNS seguro** y elija **With: Custom** (con un proveedor personalizado).
3. Pegue la URL.

### iOS y macOS

Use el perfil de la sección de DoT y cambie el protocolo y la dirección:

```xml
<key>DNSProtocol</key><string>HTTPS</string>
<key>ServerURL</key><string>https://dns.example.org/dns-query</string>
```

### Comprobar DNS over HTTPS

```sh
curl -s -o /dev/null -w '%{http_code} %{content_type}\n' -H 'accept: application/dns-message' \
  'https://dns.example.org/dns-query?dns=AAABAAABAAAAAAAAA3d3dwdleGFtcGxlA29yZwAAAQAB'
```

`200 application/dns-message` significa que la ruta funciona. Un `403` significa que su
dirección no está permitida: el administrador debe abrir el resolvedor a cualquier red para los
clientes fuera de las redes privadas.

## Compruebe que funciona

Desde el dispositivo, consulte un nombre:

```sh
nslookup example.org
```

La línea del servidor en la parte superior debe mostrar `192.0.2.10`. Después consulte un
nombre de su red, si el administrador ha añadido alguno:

```sh
nslookup nas.home.arpa
```

La respuesta es la dirección que ha dado el administrador. Para comprobar la validación DNSSEC,
consulte un nombre con una firma rota:

```sh
nslookup dnssec-failed.org
```

La consulta debe fallar. Una dirección real significa que el dispositivo no usa este
resolvedor.

Los navegadores pueden saltarse el resolvedor con su propio DNS seguro. Desactívelo en los
ajustes de privacidad del navegador, o apúntelo a la URL DoH anterior.

## Un nombre no se resuelve

- Un nombre de su red no se resuelve: pida al administrador que revise las páginas **Nombres
  locales** y **Reenvío**. La página **Herramientas** puede consultar el nombre y muestra de
  dónde viene la respuesta.
- Un sitio ha cambiado y su dispositivo sigue mostrando la dirección antigua: vacíe la caché
  del dispositivo. El administrador puede vaciar la caché del resolvedor en la página
  Herramientas.

```sh
ipconfig /flushdns                  # Windows
resolvectl flush-caches             # Linux
sudo dscacheutil -flushcache        # macOS
```
