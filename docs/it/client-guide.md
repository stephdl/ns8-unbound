# Guida per i client

[English](../client-guide.md) · [Français](../fr/client-guide.md) · [Español](../es/client-guide.md) · **Italiano** · [Deutsch](../de/client-guide.md)

Questa guida è per chi configura la rete e i dispositivi: il router, i computer e i telefoni.
L'amministratore di NS8 fornisce l'indirizzo del resolver e, se li ha attivati, il nome host per
DNS over TLS e DNS over HTTPS. La pagina Stato del modulo mostra questi valori sotto
**Configura i tuoi dispositivi**.

Gli esempi usano l'indirizzo `192.0.2.10` e il nome host `dns.example.org`.

## Come un dispositivo usa il resolver

Un dispositivo chiede al proprio server DNS l'indirizzo di ogni nome. Se quel server è il
resolver, risponde dalla propria cache, dai nomi locali della rete, o interrogando direttamente
Internet. Lungo il percorso controlla le firme DNSSEC. Un nome con una firma errata non riceve
risposta. Il resolver non blocca la pubblicità.

Il resolver conosce anche i nomi della rete aggiunti dall'amministratore, come `nas.home.arpa`,
e i nomi host del cluster NS8.

## Il router

Il modo migliore è impostare il resolver una sola volta nel router. Ogni dispositivo lo riceve
allora insieme al proprio indirizzo, senza nulla da modificare sul dispositivo.

1. Aprire la pagina di amministrazione del router.
2. Trovare le impostazioni DHCP o LAN.
3. Impostare il primo server DNS a `192.0.2.10`. Lasciare vuoto il secondo, se possibile. Un
   dispositivo può usare uno qualsiasi dei due, e un secondo server pubblico aggirerebbe i nomi
   locali.
4. Salvare. I dispositivi ricevono il nuovo server DNS quando rinnovano l'indirizzo. Per
   applicarlo subito, disconnetterli e riconnetterli, oppure riavviarli.

Alcuni router dei provider Internet non permettono di cambiare il server DNS che distribuiscono.
In tal caso disattivare il server DHCP del router e usare un altro server DHCP, oppure impostare
l'indirizzo su ogni dispositivo come indicato sotto.

Se si usa un dominio Active Directory, il domain controller è il server DNS dei computer del
dominio. L'amministratore imposta il resolver come forwarder del controller. Non modificare quei
computer.

### Solo reti private

Per impostazione predefinita il resolver risponde solo agli indirizzi privati: `10.0.0.0/8`,
`172.16.0.0/12`, `192.168.0.0/16` e `100.64.0.0/10`. DoH accetta anche gli intervalli IPv6
privati `fc00::/7` e `fe80::/10`. Un dispositivo al di fuori di essi, per esempio un telefono
con i dati mobili, non riceve risposta sulla porta 53 a meno che l'amministratore non abbia
aperto il resolver a qualsiasi rete.

## Un singolo dispositivo

Usare questo metodo quando non si può modificare il router.

### Windows

1. Aprire **Settings > Network and internet** (Impostazioni > Rete e Internet), poi la
   connessione, quindi **Hardware properties** (Proprietà hardware).
2. Accanto a **DNS server assignment** (assegnazione server DNS), fare clic su **Edit**
   (Modifica) e scegliere **Manual** (Manuale).
3. Attivare **IPv4** e digitare `192.0.2.10` come **Preferred DNS** (DNS preferito). Lasciare
   vuoto **Alternate DNS** (DNS alternativo).
4. Salvare.

### Linux con NetworkManager

Sostituire `"Wired connection 1"` con il nome della propria connessione, ricavato da
`nmcli connection show`:

```sh
nmcli connection modify "Wired connection 1" ipv4.dns 192.0.2.10 ipv4.ignore-auto-dns yes
nmcli connection up "Wired connection 1"
```

### Linux con systemd-resolved

Impostare il server in `/etc/systemd/resolved.conf`:

```ini
[Resolve]
DNS=192.0.2.10
```

Riavviare poi il resolver:

```sh
sudo systemctl restart systemd-resolved
```

### macOS

1. Aprire **System Settings > Network** (Impostazioni di Sistema > Rete), poi la connessione,
   quindi **Details** (Dettagli).
2. Aprire **DNS**, rimuovere i server elencati, aggiungere `192.0.2.10` e fare clic su **OK**.

### IPv6

Se la rete assegna indirizzi IPv6, il router può distribuire anche un server DNS IPv6. I
dispositivi possono allora interrogare quello invece del resolver. Disattivare il server DNS
IPv6 del router. Il resolver risponde solo su un indirizzo IPv4.

## DNS over TLS

Usare DNS over TLS (DoT) per i dispositivi che escono dalla rete locale, come i telefoni con i
dati mobili o i portatili su altre reti. Le query sono cifrate e raggiungono il resolver sulla
porta 853.

L'amministratore deve prima attivarlo. Richiede un nome host con un certificato Let's Encrypt, e
il nome host deve raggiungere la porta 853 dell'indirizzo di ascolto, direttamente o tramite un
inoltro NAT del router. Per i dispositivi al di fuori delle reti private l'amministratore deve
anche aprire il resolver a qualsiasi rete. Rivolgersi a lui.

Il client deve usare il nome host, per esempio `dns.example.org`. È il nome che il dispositivo
confronta con il certificato. Un indirizzo IP non funziona.

### Android

Android 9 e successivi hanno il DNS privato. Aprire le impostazioni di rete, trovare
**Private DNS** (DNS privato), scegliere **Private DNS provider hostname** (nome host del
provider DNS privato) e digitare `dns.example.org`. I nomi dei menu cambiano da un produttore
all'altro. Su molti telefoni si trova in **Settings > Network and internet** (Impostazioni >
Rete e Internet).

La modalità con nome host è rigida. Se il server non è raggiungibile o il certificato non è
valido, il telefono resta senza DNS su quella rete. Se i nomi non vengono più risolti,
riportare Private DNS su **Automatic** (Automatico).

### iOS e macOS

Serve iOS 14 o macOS 11 o successivi. Non esiste una semplice impostazione per DoT. Usare un
profilo di configurazione con un payload di impostazioni DNS. Salvare il seguente contenuto come
`dns-dot.mobileconfig`, e sostituire il nome host e gli UUID:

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

Inviare il file al dispositivo e installarlo dalle impostazioni dei profili. Attivare poi
l'impostazione DNS in **Settings > General > VPN & Device Management > DNS** (Impostazioni >
Generali > VPN e gestione dispositivi > DNS) su iOS, oppure in **System Settings**
(Impostazioni di Sistema) su macOS.

### Linux con systemd-resolved

In `/etc/systemd/resolved.conf`, o in un file drop-in, scrivere l'indirizzo, poi `#` e il nome
host:

```ini
[Resolve]
DNS=192.0.2.10#dns.example.org
DNSOverTLS=yes
```

Riavviare poi il resolver:

```sh
sudo systemctl restart systemd-resolved
```

Al di fuori della rete locale, l'indirizzo deve essere uno che raggiunge la porta 853 del
resolver, per esempio un indirizzo pubblico con un inoltro di porta sul router. Un portatile che
si sposta tra la LAN e l'esterno richiede sulla LAN un router con NAT loopback, altrimenti lì il
DNS non funziona. Un'altra possibilità è impostare DoT per singola connessione invece che nel
file globale.

### Windows

DoT non è affidabile in Windows. Su Windows usare DoH, oppure impostare il router. Windows 11 ha
DoH in **Settings > Network & internet** (Impostazioni > Rete e Internet), nelle impostazioni
DNS della connessione: impostare l'indirizzo del resolver come server DNS, scegliere
**On (manual template)** (Attivato, modello manuale) e incollare l'URL DoH. Sulle versioni
precedenti di Windows, usare DoH nel browser, vedere
[Chrome, Edge e Brave](#chrome-edge-e-brave).

### Verificare DNS over TLS

Interrogare un nome con uno strumento che parli DoT. `kdig` è incluso nel pacchetto
`knot-dnsutils`:

```sh
kdig +tls-ca +tls-hostname=dns.example.org @dns.example.org example.org
```

Si ottiene una risposta. Il comando fallisce se il certificato non corrisponde al nome, che è ciò
che controllano anche i telefoni.

## DNS over HTTPS

Usare DNS over HTTPS (DoH) in un browser o in un sistema che chiede un URL. Le query appaiono
come traffico web sulla porta 443. L'amministratore deve prima attivarlo. Richiede un nome host
con un certificato Let's Encrypt, e il nome host deve raggiungere la porta 443 del nodo NS8. Per
i dispositivi al di fuori delle reti private l'amministratore deve anche aprire il resolver a
qualsiasi rete. L'URL è:

```
https://dns.example.org/dns-query
```

Copiarlo dalla pagina Stato.

### Firefox

1. Aprire **Settings > Privacy & Security** (Impostazioni > Privacy e sicurezza).
2. Sotto **DNS over HTTPS**, scegliere **Max Protection** (Protezione massima) o
   **Increased Protection** (Protezione avanzata).
3. Scegliere **Custom** (Personalizzato) come provider e incollare l'URL.

### Chrome, Edge e Brave

1. Aprire le impostazioni e cercare **Secure DNS** (DNS sicuro). In Chrome si trova in
   **Privacy and security > Security** (Privacy e sicurezza > Sicurezza).
2. Attivare **Use secure DNS** (Usa DNS sicuro) e scegliere **With: Custom** (Con:
   Personalizzato).
3. Incollare l'URL.

### iOS e macOS

Usare il profilo della sezione DoT, e cambiare il protocollo e l'indirizzo:

```xml
<key>DNSProtocol</key><string>HTTPS</string>
<key>ServerURL</key><string>https://dns.example.org/dns-query</string>
```

### Verificare DNS over HTTPS

```sh
curl -s -o /dev/null -w '%{http_code} %{content_type}\n' -H 'accept: application/dns-message' \
  'https://dns.example.org/dns-query?dns=AAABAAABAAAAAAAAA3d3dwdleGFtcGxlA29yZwAAAQAB'
```

`200 application/dns-message` significa che la route funziona. Un `403` significa che il proprio
indirizzo non è consentito: l'amministratore deve aprire il resolver a qualsiasi rete per i
client al di fuori delle reti private.

## Verificare che funzioni

Dal dispositivo, interrogare un nome:

```sh
nslookup example.org
```

La riga del server in alto deve mostrare `192.0.2.10`. Interrogare poi un nome della propria
rete, se l'amministratore ne ha aggiunto uno:

```sh
nslookup nas.home.arpa
```

La risposta è l'indirizzo indicato dall'amministratore. Per verificare la validazione DNSSEC,
interrogare un nome con una firma errata:

```sh
nslookup dnssec-failed.org
```

La query deve fallire. Un indirizzo reale significa che il dispositivo non usa questo resolver.

I browser possono aggirare il resolver con un proprio DNS sicuro. Disattivarlo nelle
impostazioni sulla privacy del browser, o puntarlo all'URL DoH indicato sopra.

## Un nome non si risolve

- Un nome della propria rete non si risolve: chiedere all'amministratore di controllare le
  pagine **Nomi locali** e **Inoltro**. La pagina **Strumenti** può cercare il nome e mostra da
  dove arriva la risposta.
- Un sito è stato modificato e il dispositivo mostra ancora il vecchio indirizzo: svuotare la
  cache del dispositivo. L'amministratore può svuotare la cache del resolver nella pagina
  Strumenti.

```sh
ipconfig /flushdns                  # Windows
resolvectl flush-caches             # Linux
sudo dscacheutil -flushcache        # macOS
```
