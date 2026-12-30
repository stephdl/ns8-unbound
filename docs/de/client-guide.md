# Client-Anleitung

[English](../client-guide.md) · [Français](../fr/client-guide.md) · [Español](../es/client-guide.md) · [Italiano](../it/client-guide.md) · **Deutsch**

Diese Anleitung ist für alle, die das Netzwerk und die Geräte einrichten: den Router, die
Computer und die Telefone. Der NS8-Administrator gibt Ihnen die Adresse des Resolvers und, falls
er sie eingeschaltet hat, den Hostnamen für DNS über TLS und DNS über HTTPS. Die Seite Status des
Moduls zeigt diese Werte unter **Geräte konfigurieren**.

Die Beispiele verwenden die Adresse `192.0.2.10` und den Hostnamen `dns.example.org`.

## Wie ein Gerät den Resolver nutzt

Ein Gerät fragt seinen DNS-Server nach der Adresse jedes Namens. Ist dieser Server der Resolver,
antwortet er aus seinem Cache, aus den lokalen Namen Ihres Netzwerks oder indem er selbst im
Internet nachfragt. Dabei prüft er die DNSSEC-Signaturen. Ein Name mit fehlerhafter Signatur
erhält keine Antwort. Werbung blockiert er nicht.

Der Resolver kennt auch die Namen Ihres Netzwerks, die der Administrator hinzugefügt hat, etwa
`nas.home.arpa`, und die Hostnamen des NS8-Clusters.

## Der Router

Am besten tragen Sie den Resolver einmal im Router ein. Jedes Gerät erhält ihn dann zusammen mit
seiner Adresse, ohne dass am Gerät etwas geändert werden muss.

1. Öffnen Sie die Verwaltungsseite Ihres Routers.
2. Suchen Sie die DHCP- oder LAN-Einstellungen.
3. Setzen Sie den ersten DNS-Server auf `192.0.2.10`. Lassen Sie den zweiten wenn möglich leer.
   Ein Gerät kann jeden der beiden verwenden, und ein zweiter, öffentlicher Server würde Ihre
   lokalen Namen umgehen.
4. Speichern Sie. Die Geräte erhalten den neuen DNS-Server, wenn sie ihre Adresse erneuern.
   Trennen Sie sie und verbinden Sie sie neu, oder starten Sie sie neu, um ihn sofort anzuwenden.

Bei manchen Routern von Internetanbietern lässt sich der verteilte DNS-Server nicht ändern.
Schalten Sie dann den DHCP-Server des Routers aus und verwenden Sie einen anderen DHCP-Server,
oder tragen Sie die Adresse wie unten beschrieben auf jedem Gerät ein.

Wenn Sie eine Active-Directory-Domäne verwenden, ist der Domänencontroller der DNS-Server der
Domänencomputer. Der Administrator trägt den Resolver als Weiterleitung des Controllers ein.
Ändern Sie diese Computer nicht.

### Nur private Netzwerke

Standardmäßig antwortet der Resolver nur privaten Adressen: `10.0.0.0/8`, `172.16.0.0/12`,
`192.168.0.0/16` und `100.64.0.0/10`. DoH akzeptiert außerdem die privaten IPv6-Bereiche
`fc00::/7` und `fe80::/10`. Ein Gerät außerhalb dieser Bereiche, zum Beispiel ein Telefon im
Mobilfunknetz, erhält auf Port 53 keine Antwort, sofern der Administrator den Resolver nicht für
jedes Netzwerk geöffnet hat.

## Ein einzelnes Gerät

Verwenden Sie diesen Weg, wenn Sie den Router nicht ändern können.

### Windows

1. Öffnen Sie **Settings > Network and internet** (Einstellungen > Netzwerk und Internet), dann
   Ihre Verbindung und dann **Hardware properties** (Hardwareeigenschaften).
2. Klicken Sie neben **DNS server assignment** (DNS-Serverzuweisung) auf **Edit** (Bearbeiten)
   und wählen Sie **Manual** (Manuell).
3. Schalten Sie **IPv4** ein und geben Sie `192.0.2.10` als **Preferred DNS** (Bevorzugter DNS)
   ein. Lassen Sie **Alternate DNS** (Alternativer DNS) leer.
4. Speichern Sie.

### Linux mit NetworkManager

Ersetzen Sie `"Wired connection 1"` durch den Namen Ihrer Verbindung aus `nmcli connection show`:

```sh
nmcli connection modify "Wired connection 1" ipv4.dns 192.0.2.10 ipv4.ignore-auto-dns yes
nmcli connection up "Wired connection 1"
```

### Linux mit systemd-resolved

Tragen Sie den Server in `/etc/systemd/resolved.conf` ein:

```ini
[Resolve]
DNS=192.0.2.10
```

Starten Sie dann den Resolver neu:

```sh
sudo systemctl restart systemd-resolved
```

### macOS

1. Öffnen Sie **System Settings > Network** (Systemeinstellungen > Netzwerk), dann Ihre
   Verbindung und dann **Details**.
2. Öffnen Sie **DNS**, entfernen Sie die aufgeführten Server, fügen Sie `192.0.2.10` hinzu und
   klicken Sie auf **OK**.

### IPv6

Wenn Ihr Netzwerk IPv6-Adressen vergibt, verteilt der Router möglicherweise auch einen
IPv6-DNS-Server. Die Geräte können dann diesen statt des Resolvers fragen. Schalten Sie den
IPv6-DNS-Server des Routers aus. Der Resolver antwortet nur auf einer IPv4-Adresse.

## DNS über TLS

Verwenden Sie DNS über TLS (DoT) für Geräte, die das lokale Netzwerk verlassen, etwa Telefone im
Mobilfunknetz oder Laptops in anderen Netzwerken. Die Anfragen sind verschlüsselt und erreichen
den Resolver auf Port 853.

Der Administrator muss es zuerst einschalten. Es benötigt einen Hostnamen mit einem
Let's-Encrypt-Zertifikat, und der Hostname muss Port 853 der Abhöradresse erreichen, direkt oder
über eine NAT-Weiterleitung des Routers. Für Geräte außerhalb Ihrer privaten Netzwerke muss der
Administrator außerdem den Resolver für jedes Netzwerk öffnen. Fragen Sie ihn.

Der Client muss den Hostnamen verwenden, zum Beispiel `dns.example.org`. Das ist der Name, den
das Gerät gegen das Zertifikat prüft. Eine IP-Adresse funktioniert nicht.

### Android

Android 9 und neuer bietet Private DNS (Privates DNS). Öffnen Sie die Netzwerkeinstellungen,
suchen Sie **Private DNS** (Privates DNS), wählen Sie **Private DNS provider hostname** (Hostname
des Anbieters für privates DNS) und geben Sie `dns.example.org` ein. Die Menünamen unterscheiden
sich von Hersteller zu Hersteller. Auf vielen Telefonen finden Sie es unter
**Settings > Network and internet** (Einstellungen > Netzwerk und Internet).

Der Modus mit Hostnamen ist strikt. Wenn der Server nicht erreichbar ist oder die
Zertifikatsprüfung fehlschlägt, hat das Telefon in diesem Netzwerk kein DNS. Wenn keine Namen
mehr aufgelöst werden, stellen Sie Private DNS wieder auf **Automatic** (Automatisch).

### iOS und macOS

Dafür ist iOS 14 oder macOS 11 oder neuer nötig. Es gibt keine einfache Einstellung für DoT.
Verwenden Sie ein Konfigurationsprofil mit einer Nutzlast für DNS-Einstellungen. Speichern Sie
Folgendes als `dns-dot.mobileconfig` und ersetzen Sie den Hostnamen und die UUIDs:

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

Senden Sie die Datei an das Gerät und installieren Sie sie in den Profileinstellungen. Schalten
Sie dann die DNS-Einstellung ein, unter iOS in
**Settings > General > VPN & Device Management > DNS** (Einstellungen > Allgemein > VPN und
Geräteverwaltung > DNS), unter macOS in den **System Settings** (Systemeinstellungen).

### Linux mit systemd-resolved

Schreiben Sie in `/etc/systemd/resolved.conf` oder in eine Drop-in-Datei die Adresse, dann `#`
und den Hostnamen:

```ini
[Resolve]
DNS=192.0.2.10#dns.example.org
DNSOverTLS=yes
```

Starten Sie dann den Resolver neu:

```sh
sudo systemctl restart systemd-resolved
```

Außerhalb des lokalen Netzwerks muss die Adresse eine sein, die Port 853 des Resolvers erreicht,
zum Beispiel eine öffentliche Adresse mit einer Portweiterleitung auf Ihrem Router. Ein Laptop,
der zwischen dem LAN und draußen wechselt, benötigt im LAN einen Router mit NAT-Loopback, sonst
schlägt DNS dort fehl. Eine andere Möglichkeit ist, DoT pro Verbindung statt in der globalen
Datei einzustellen.

### Windows

DoT ist unter Windows nicht zuverlässig. Verwenden Sie unter Windows DoH, oder richten Sie den
Router ein. Windows 11 bietet DoH unter **Settings > Network & internet** (Einstellungen >
Netzwerk und Internet) in den DNS-Einstellungen der Verbindung: tragen Sie die Adresse des
Resolvers als DNS-Server ein, wählen Sie **On (manual template)** (Ein (manuelle Vorlage)) und
fügen Sie die DoH-URL ein. Unter älterem Windows verwenden Sie DoH im Browser, siehe
[Chrome, Edge und Brave](#chrome-edge-und-brave).

### DNS über TLS prüfen

Fragen Sie einen Namen mit einem Werkzeug ab, das DoT spricht. `kdig` ist im Paket
`knot-dnsutils` enthalten:

```sh
kdig +tls-ca +tls-hostname=dns.example.org @dns.example.org example.org
```

Sie erhalten eine Antwort. Der Befehl schlägt fehl, wenn das Zertifikat nicht zum Namen passt,
und genau das prüfen auch die Telefone.

## DNS über HTTPS

Verwenden Sie DNS über HTTPS (DoH) in einem Browser oder System, das nach einer URL fragt. Die
Anfragen sehen wie Web-Verkehr auf Port 443 aus. Der Administrator muss es zuerst einschalten.
Es benötigt einen Hostnamen mit einem Let's-Encrypt-Zertifikat, und der Hostname muss Port 443
des NS8-Knotens erreichen. Für Geräte außerhalb Ihrer privaten Netzwerke muss der Administrator
außerdem den Resolver für jedes Netzwerk öffnen. Die URL lautet:

```
https://dns.example.org/dns-query
```

Kopieren Sie sie von der Seite Status.

### Firefox

1. Öffnen Sie **Settings > Privacy & Security** (Einstellungen > Datenschutz & Sicherheit).
2. Wählen Sie unter **DNS over HTTPS** (DNS über HTTPS) die Option **Max Protection**
   (Maximaler Schutz) oder **Increased Protection** (Erhöhter Schutz).
3. Wählen Sie als Anbieter **Custom** (Benutzerdefiniert) und fügen Sie die URL ein.

### Chrome, Edge und Brave

1. Öffnen Sie die Einstellungen und suchen Sie nach **Secure DNS** (Sicheres DNS). In Chrome
   finden Sie es unter **Privacy and security >
   Security** (Datenschutz und Sicherheit > Sicherheit).
2. Schalten Sie **Use secure DNS** (Sicheres DNS verwenden) ein und wählen Sie **With: Custom**
   (Mit: Benutzerdefiniert).
3. Fügen Sie die URL ein.

### iOS und macOS

Verwenden Sie das Profil aus dem DoT-Abschnitt und ändern Sie das Protokoll und die Adresse:

```xml
<key>DNSProtocol</key><string>HTTPS</string>
<key>ServerURL</key><string>https://dns.example.org/dns-query</string>
```

### DNS über HTTPS prüfen

```sh
curl -s -o /dev/null -w '%{http_code} %{content_type}\n' -H 'accept: application/dns-message' \
  'https://dns.example.org/dns-query?dns=AAABAAABAAAAAAAAA3d3dwdleGFtcGxlA29yZwAAAQAB'
```

`200 application/dns-message` bedeutet, dass die Route funktioniert. Ein `403` bedeutet, dass
Ihre Adresse nicht zugelassen ist: der Administrator muss den Resolver für Clients außerhalb der
privaten Netzwerke für jedes Netzwerk öffnen.

## Funktion prüfen

Fragen Sie vom Gerät aus einen Namen ab:

```sh
nslookup example.org
```

Die Server-Zeile oben muss `192.0.2.10` zeigen. Fragen Sie dann einen Namen Ihres Netzwerks ab,
falls der Administrator einen hinzugefügt hat:

```sh
nslookup nas.home.arpa
```

Die Antwort ist die Adresse, die der Administrator eingetragen hat. Um die DNSSEC-Validierung zu
prüfen, fragen Sie einen Namen mit fehlerhafter Signatur ab:

```sh
nslookup dnssec-failed.org
```

Die Abfrage muss fehlschlagen. Eine echte Adresse bedeutet, dass das Gerät diesen Resolver nicht
verwendet.

Browser können den Resolver mit ihrem eigenen sicheren DNS umgehen. Schalten Sie es in den
Datenschutzeinstellungen des Browsers aus, oder richten Sie es auf die obige DoH-URL aus.

## Ein Name wird nicht aufgelöst

- Ein Name Ihres Netzwerks wird nicht aufgelöst: bitten Sie den Administrator, die Seiten
  **Lokale Namen** und **Weiterleitung** zu prüfen. Die Seite **Werkzeuge** kann den Namen
  abfragen und zeigt, woher die Antwort kommt.
- Eine Website wurde geändert und Ihr Gerät zeigt noch die alte Adresse: leeren Sie den Cache des
  Geräts. Der Administrator kann den Cache des Resolvers auf der Seite Werkzeuge leeren.

```sh
ipconfig /flushdns                  # Windows
resolvectl flush-caches             # Linux
sudo dscacheutil -flushcache        # macOS
```
