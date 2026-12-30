# Client guide

**English** · [Français](fr/client-guide.md) · [Español](es/client-guide.md) · [Italiano](it/client-guide.md) · [Deutsch](de/client-guide.md)

This guide is for whoever sets up the network and the devices: the router, the computers and the
phones. The administrator of NS8 gives you the address of the resolver and, if they turned it
on, the host name for DNS over TLS and DNS over HTTPS. The Status page of the module shows these
values under **Configure your devices**.

The examples use the address `192.0.2.10` and the host name `dns.example.org`.

## How a device uses the resolver

A device asks its DNS server the address of each name. If that server is the resolver, it answers
from its cache, from the local names of your network, or by asking the Internet itself. It checks
the DNSSEC signatures on the way. A name with a broken signature gets no answer. It does not block
ads.

The resolver also knows the names of your network that the administrator added, such as
`nas.home.arpa`, and the host names of the NS8 cluster.

## The router

The best way is to set the resolver once in the router. Every device then gets it with its
address, with nothing to change on the device.

1. Open the admin page of your router.
2. Find the DHCP or LAN settings.
3. Set the first DNS server to `192.0.2.10`. Leave the second one empty if you can. A device may
   use either of them, and a second public server would bypass your local names.
4. Save. Devices get the new DNS server when they renew their address. Disconnect and reconnect
   them, or restart them, to apply it at once.

Some routers of Internet providers do not let you change the DNS server they hand out. Then turn
off the DHCP server of the router and use another DHCP server, or set the address on each device
as below.

If you use an Active Directory domain, the domain controller is the DNS server of the domain
computers. The administrator sets the resolver as the forwarder of the controller. Do not change
those computers.

### Private networks only

By default the resolver answers only private addresses: `10.0.0.0/8`, `172.16.0.0/12`,
`192.168.0.0/16` and `100.64.0.0/10`. DoH also accepts the private IPv6 ranges `fc00::/7` and
`fe80::/10`. A device outside them, for example a phone on mobile data,
gets no answer on port 53 unless the administrator opened the resolver to any network.

## One device

Use this when you cannot change the router.

### Windows

1. Open **Settings > Network and internet**, then your connection, then **Hardware properties**.
2. Next to **DNS server assignment**, click **Edit** and choose **Manual**.
3. Turn on **IPv4** and type `192.0.2.10` as **Preferred DNS**. Leave **Alternate DNS** empty.
4. Save.

### Linux with NetworkManager

Replace `"Wired connection 1"` with the name of your connection, from `nmcli connection show`:

```sh
nmcli connection modify "Wired connection 1" ipv4.dns 192.0.2.10 ipv4.ignore-auto-dns yes
nmcli connection up "Wired connection 1"
```

### Linux with systemd-resolved

Set the server in `/etc/systemd/resolved.conf`:

```ini
[Resolve]
DNS=192.0.2.10
```

Then restart the resolver:

```sh
sudo systemctl restart systemd-resolved
```

### macOS

1. Open **System Settings > Network**, then your connection, then **Details**.
2. Open **DNS**, remove the servers listed, add `192.0.2.10`, and click **OK**.

### IPv6

If your network gives IPv6 addresses, the router may also hand out an IPv6 DNS server. Devices
can then ask it instead of the resolver. Turn off the IPv6 DNS server of the router. The
resolver answers on an IPv4 address only.

## DNS over TLS

Use DNS over TLS (DoT) for devices that leave the local network, such as phones on mobile data or
laptops on other networks. The queries are encrypted and reach the resolver on port 853.

The administrator must turn it on first. It needs a host name with a Let's Encrypt certificate,
and the host name must reach port 853 of the listen address, directly or through a NAT forward
of the router. For devices outside your private
networks the administrator must also open the resolver to any network. Ask them.

The client must use the host name, for example `dns.example.org`. That is the name the device
checks against the certificate. An IP address does not work.

### Android

Android 9 and later has Private DNS. Open the network settings, find **Private DNS**, choose
**Private DNS provider hostname**, and type `dns.example.org`. The menu names change from one
vendor to another. On many phones it is under **Settings > Network and internet**.

The hostname mode is strict. If the server cannot be reached or the certificate fails, the phone
has no DNS on that network. If names stop resolving, switch Private DNS back to **Automatic**.

### iOS and macOS

This needs iOS 14 or macOS 11 or later. There is no plain setting for DoT. Use a configuration
profile with a DNS settings payload. Save this as `dns-dot.mobileconfig`, and replace the host
name and the UUIDs:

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

Send the file to the device and install it from the profile settings. Then turn on the DNS setting
under **Settings > General > VPN & Device Management > DNS** on iOS, or in **System Settings** on
macOS.

### Linux with systemd-resolved

In `/etc/systemd/resolved.conf`, or in a drop-in file, write the address, then `#` and the host
name:

```ini
[Resolve]
DNS=192.0.2.10#dns.example.org
DNSOverTLS=yes
```

Then restart the resolver:

```sh
sudo systemctl restart systemd-resolved
```

Outside the local network, the address must be one that reaches port 853 of the resolver, for
example a public address with a port forward on your router. A laptop that moves between the
LAN and outside needs a router with NAT loopback on the LAN, or DNS fails there. Another way is to
set DoT per connection instead of in the global file.

### Windows

DoT is not reliable in Windows. Use DoH on Windows, or set the router. Windows 11 has DoH in
**Settings > Network & internet**, in the DNS settings of the connection: set the resolver address
as the DNS server, choose **On (manual template)** and paste the DoH URL. On older Windows, use
DoH in the browser, see [Chrome, Edge and Brave](#chrome-edge-and-brave).

### Check DNS over TLS

Ask a name with a tool that speaks DoT. `kdig` comes with the `knot-dnsutils` package:

```sh
kdig +tls-ca +tls-hostname=dns.example.org @dns.example.org example.org
```

You get an answer. The command fails if the certificate does not match the name, which is what
phones check too.

## DNS over HTTPS

Use DNS over HTTPS (DoH) in a browser or a system that asks for a URL. The queries look like web
traffic on port 443. The administrator must turn it on first. It needs a host name with a Let's
Encrypt certificate, and the host name must reach port 443 of the NS8 node. For devices outside
your private networks the administrator must also open the resolver to any network. The URL is:

```
https://dns.example.org/dns-query
```

Copy it from the Status page.

### Firefox

1. Open **Settings > Privacy & Security**.
2. Under **DNS over HTTPS**, choose **Max Protection** or **Increased Protection**.
3. Choose **Custom** as the provider and paste the URL.

### Chrome, Edge and Brave

1. Open the settings and search for **Secure DNS**. In Chrome it is under **Privacy and security >
   Security**.
2. Turn on **Use secure DNS** and choose **With: Custom**.
3. Paste the URL.

### iOS and macOS

Use the profile of the DoT section, and change the protocol and the address:

```xml
<key>DNSProtocol</key><string>HTTPS</string>
<key>ServerURL</key><string>https://dns.example.org/dns-query</string>
```

### Check DNS over HTTPS

```sh
curl -s -o /dev/null -w '%{http_code} %{content_type}\n' -H 'accept: application/dns-message' \
  'https://dns.example.org/dns-query?dns=AAABAAABAAAAAAAAA3d3dwdleGFtcGxlA29yZwAAAQAB'
```

`200 application/dns-message` means the route works. A `403` means your address is not allowed: the
administrator must open the resolver to any network for clients outside the private networks.

## Check it works

From the device, ask a name:

```sh
nslookup example.org
```

The server line at the top must show `192.0.2.10`. Then ask a name of your network, if the
administrator added one:

```sh
nslookup nas.home.arpa
```

The answer is the address the administrator gave. To check the DNSSEC validation, ask a name with
a broken signature:

```sh
nslookup dnssec-failed.org
```

The query must fail. A real address means the device does not use this resolver.

Browsers can bypass the resolver with their own secure DNS. Turn it off in the privacy settings
of the browser, or point it to the DoH URL above.

## A name does not resolve

- A name of your network does not resolve: ask the administrator to check the **Local names** and
  **Forwarding** pages. The **Tools** page can look the name up and shows where the answer comes
  from.
- A site was changed and your device still shows the old address: flush the cache of the device.
  The administrator can flush the cache of the resolver in the Tools page.

```sh
ipconfig /flushdns                  # Windows
resolvectl flush-caches             # Linux
sudo dscacheutil -flushcache        # macOS
```
