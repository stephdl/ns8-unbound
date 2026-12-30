# Administratorhandbuch

[English](../admin-guide.md) · [Français](../fr/admin-guide.md) · [Español](../es/admin-guide.md) · [Italiano](../it/admin-guide.md) · **Deutsch**

Dieses Handbuch ist für den NS8-Administrator, der das Modul betreibt. Die Einrichtung der Geräte
beschreibt die [Client-Anleitung](client-guide.md). Wie das Modul intern funktioniert, steht in
der [Architektur](architecture.md).

Die Beispiele verwenden die Instanz `unbound1`, die Domain `example.org` und die
Dokumentationsadressen `192.0.2.0/24`, `198.51.100.0/24` und `203.0.113.0/24`. Ersetzen Sie sie
durch Ihre eigenen.

## Was das Modul macht

ns8-unbound ist ein privater rekursiver DNS-Resolver mit DNSSEC-Validierung und ohne
Werbeblocker. Außerdem beantwortet er die Namen, die Sie eintragen, leitet einige Domains an
andere DNS-Server weiter und übernimmt die Namen des Clusters selbstständig. DNS über TLS (DoT)
und DNS über HTTPS (DoH) sind optional.

Das Menü hat sechs Seiten: Status, Lokale Namen, Weiterleitung, Werkzeuge, Einstellungen und Über.

## Vor der Installation

Das Modul veröffentlicht Port 53, TCP und UDP, auf einer Adresse des Knotens. Port 53 muss auf
dieser Adresse frei sein. Andere DNS-Server des Knotens können ihn belegen, siehe
[Portkonflikte](#portkonflikte).

Auf einem Knoten kann nur eine Instanz laufen.

Jedes Gerät fragt den Resolver unter dieser Adresse. Geben Sie dem Knoten eine feste Adresse oder eine DHCP-Reservierung auf Ihrem Router.

## Installation

```sh
add-module ghcr.io/stephdl/unbound:latest 1
```

Die Ausgabe des Befehls liefert den Namen der Instanz, zum Beispiel `unbound1`.

Das Modul wird deaktiviert installiert. Kein Dienst startet, und nichts Neues belegt Port 53.
Schalten Sie es in den Einstellungen ein.

## Einstellungen

Füllen Sie die Seite Einstellungen aus, oder starten Sie `configure-module`:

```sh
api-cli run module/unbound1/configure-module --data - <<EOF
{
  "enabled": true,
  "listen_ip": "192.0.2.10",
  "dns_any_network": false
}
EOF
```

`enabled`, `listen_ip` und `dns_any_network` sind erforderlich. Die anderen Felder sind optional.
Ein Feld, das Sie weglassen, behält seinen gespeicherten Wert.

- `enabled`: **DNS-Resolver aktivieren**. Aus stoppt den Pod und entfernt die Firewall-Regeln.
- `listen_ip`: **Abhöradresse**. Eine IPv4-Adresse des Knotens. Sie ist nur leer, wenn `enabled`
  false ist.
- `dns_any_network`: **Anfragen aus jedem Netzwerk beantworten**.
- `autofill_enabled`: die Namen des Clusters beantworten, siehe
  [Automatisches Ausfüllen](#automatisches-ausfüllen-aus-dem-cluster).
- `host`, `lets_encrypt`, `dot_enabled`, `doh_enabled`: siehe
  [DoT und DoH](#dns-über-tls-und-dns-über-https).
- `log_queries`: siehe [Abfrageprotokoll](#abfrageprotokoll).
- `ipv6_recursion`: siehe [IPv6-Rekursion](#ipv6-rekursion).
- `forward_tls`, `forward_tls_servers`: siehe [Weiterleitung über TLS](#weiterleitung-über-tls).

Jede Adresse des Knotens in der Liste **Abhöradresse** zeigt den Zustand von Port 53:
"Port 53 frei", "Port 53 belegt" oder "Port 53 von dieser Instanz verwendet".

Auf einem Knoten mit öffentlicher Adresse, etwa einem Cloud-Server, zeigt die Liste auch die
Adressen der öffentlichen Schnittstelle. Wählen Sie die Adresse des privaten Netzwerks, wenn die
Clients darin sind. Wählen Sie die öffentliche Adresse nur, um DoT für Geräte im Internet
bereitzustellen. Port 53 bleibt für öffentliche Quellen geschlossen, solange **Anfragen aus jedem
Netzwerk beantworten** ausgeschaltet ist. Eine Anfrage, die vom Knoten selbst an eine Adresse der
Schnittstelle der Standardroute gesendet wird, erhält keine Antwort, weil pasta diese Adressen in
den Pod kopiert.

Ein Speichern startet den Pod neu, was den Cache leert, außer wenn sich nur die erweiterten
Einstellungen geändert haben. Siehe [Architektur](architecture.md#anwenden-im-laufenden-betrieb). Der Schalter des
Reiters Cluster-Knoten verwendet stattdessen `set-cluster-names` und behält daher den Cache.

### Fehler

| Code | Bedeutung |
| --- | --- |
| `listen_ip_unknown` | Die Adresse ist keine IPv4-Adresse dieses Knotens |
| `port_53_in_use` | Ein anderes Programm belegt Port 53 auf dieser Adresse |
| `port_853_in_use` | Ein anderes Programm belegt Port 853 auf dieser Adresse, bei DoT |
| `dot_requires_lets_encrypt` | DoT benötigt einen Hostnamen und Let's Encrypt |
| `doh_requires_lets_encrypt` | DoH benötigt einen Hostnamen und Let's Encrypt |
| `invalid_host` | Der Hostname ist bei eingeschaltetem Let's Encrypt leer oder ist kein Hostname mit mindestens einem Punkt |
| `lets_encrypt_failed` | Traefik konnte das Zertifikat nicht anfordern |
| `domain_already_used_in_traefik` | Eine andere Traefik-Route bedient diesen Hostnamen bereits |
| `doh_route_failed` | Traefik konnte die DoH-Route nicht erstellen |
| `ipv6_unavailable` | IPv6-Rekursion ist eingeschaltet, und der Knoten hat kein nutzbares IPv6 |

Die Fehler der Weiterleitung über TLS stehen in [diesem Abschnitt](#weiterleitung-über-tls).

### Nach einer Wiederherstellung deaktiviert

Eine Wiederherstellung oder ein Klon auf einem Knoten, der die gespeicherte Adresse nicht hat
oder auf dem Port 53 belegt ist, kommt deaktiviert zurück. Alle Daten bleiben erhalten. Wenn die
gespeicherte Adresse auf dem Knoten fehlt, zeigt die Seite Einstellungen den Hinweis
**Abhöradresse nicht verfügbar**. Wenn Port 53 belegt ist, erscheint kein Hinweis: der Resolver
ist nur aus. Wählen Sie in beiden Fällen eine freie Adresse und aktivieren Sie den Resolver
erneut.

## Portkonflikte

Die Seite Einstellungen und `configure-module` testen den Port mit einem echten `bind()` auf der
Adresse. Ein belegter Port ergibt **Port 53 ist auf dieser Adresse bereits belegt**, Code
`port_53_in_use`.

Die Abhöradresse ist eine globale Adresse des Knotens. Der Loopback-Stub von `systemd-resolved`
auf `127.0.0.53` kollidiert nie damit.

| Modul auf demselben Knoten | Wie es Port 53 belegt | Kann es neben ns8-unbound laufen? |
| --- | --- | --- |
| ns8-pihole | Alle Adressen des Knotens | Nein, egal welche Adresse ns8-unbound verwendet |
| ns8-adguard-home | Die Adressen, die Sie wählen, oder alle | Ja, auf einer anderen Adresse, wenn AdGuard Home nicht auf allen lauscht |
| Samba DC | Seine eigene dedizierte Adresse | Ja, auf einer anderen Adresse. Siehe [Active Directory](#active-directory) |
| ns8-dnsmasq mit eingeschaltetem DNS | Jede Adresse seiner Netzwerkschnittstelle | Nur auf einer Adresse einer anderen Schnittstelle |

ns8-pihole mit eingeschaltetem DoT belegt auch `0.0.0.0:853`. Es blockiert DoT von ns8-unbound auf
dem gesamten Knoten.

Um einen Port freizugeben, schalten Sie den anderen DNS-Dienst aus, oder verlegen Sie ihn auf eine
andere Adresse.

## Zugelassene Netzwerke

Standardmäßig können nur private Netzwerke den Resolver abfragen:

- `10.0.0.0/8`
- `172.16.0.0/12`
- `192.168.0.0/16`
- `100.64.0.0/10`

Das Modul öffnet Port 53 in der Firewall nur für diese Quellen. Außerdem schreibt es die
passenden `access-control`-Zeilen in Unbound. Die DoH-Route von Traefik und die
`access-control`-Zeilen akzeptieren auch die privaten IPv6-Bereiche `fc00::/7` und `fe80::/10`.
Port 53 und 853 liegen auf einer IPv4-Adresse und werden daher nur über IPv4 erreicht. Clients
auf dem Knoten selbst, etwa ein Samba DC oder `dig`, sind ebenfalls zugelassen.

Schalten Sie **Anfragen aus jedem Netzwerk beantworten** ein, um jede Quelle zu akzeptieren. Die
Seite zeigt dann die Warnung **Offener Resolver**:

> Jeder Host, der diese Adresse erreicht, kann den Resolver nutzen. Anfragen werden pro Client
> begrenzt, aber Sie sollten den Zugriff mit einer externen Firewall einschränken, um Missbrauch
> zu vermeiden.

In diesem Modus begrenzt Unbound jede Client-Adresse auf 1000 Anfragen pro Sekunde
(`ip-ratelimit`). Im privaten Modus ist die Begrenzung aus. Ein zum Internet offener Resolver
kann für DNS-Amplification-Angriffe verwendet werden. Schalten Sie die Option daher nur ein, wenn
Sie sie brauchen, und setzen Sie eine Firewall davor.

Port 853 (DoT) und die DoH-Route folgen derselben Einstellung. Geräte außerhalb der privaten
Netzwerke können sie nur nutzen, wenn diese Option eingeschaltet ist. Alle DoH-Clients erreichen
Unbound von derselben Adresse, daher teilen sie sich ein Ratenlimit.

## Lokale Namen

Die Seite Lokale Namen hat zwei Reiter: Einträge und Cluster-Knoten. Änderungen wirken sofort,
ohne Neustart, und der Cache bleibt erhalten. Wenn der Resolver aus ist, werden die Namen
gespeichert und antworten, sobald Sie ihn aktivieren. Beide Reiter haben ein Suchfeld, das die
Tabelle nach dem angezeigten Text filtert, Adressen eingeschlossen.

### Einträge

Ein Eintrag hat einen Namen, einen Typ und einen Wert:

- `A`: eine IPv4-Adresse.
- `AAAA`: eine IPv6-Adresse.
- `CNAME`: ein Alias auf einen anderen Namen.

Beispiel: der Name `nas.home.arpa` mit der Adresse `192.0.2.20`.

Ein Eintrag benötigt keine Domain. Ein Name antwortet allein, und die anderen Namen seiner
übergeordneten Domain kommen weiterhin aus dem Internet, sofern keine auf der Befehlszeile
gesetzte Domain ihn abdeckt (siehe Domains unten).

**Rückwärtsabfragen beantworten (PTR)** fügt einen Reverse-Eintrag für einen `A`- oder
`AAAA`-Eintrag hinzu, sodass eine Abfrage der Adresse den Namen liefert. Ein Alias hat keine
Rückwärtsabfrage.

**Auch für alle Subdomains antworten** macht aus einem `A`- oder `AAAA`-Eintrag eine Wildcard.
Beim Namen `apps.home.arpa` antworten der Name selbst und jeder Name darunter mit der Adresse.
Sie hat keinen PTR, weil eine Adresse viele Namen bedienen kann. Ein Alias kann keine Wildcard
sein.

Ein Name mit eigenem Eintrag unterhalb einer Wildcard antwortet mit seinem eigenen Eintrag. Die
Seite kennzeichnet ihn mit **Ausnahme, eine eigene Zone wird erstellt**. Ein weitergeleiteter
Name unterhalb einer Wildcard geht an seine Weiterleitung.

Regeln für die Zeilen:

- Ein Alias steht allein auf seinem Namen (`cname_not_alone`).
- Aliase können nicht aufeinander zeigen (`cname_loop`).
- Ein Alias auf einen Namen in einer geschlossenen Domain benötigt einen Eintrag für dieses Ziel
  (`cname_target_unknown`).
- Ein Alias, der aus diesem Server hinaus zeigt, verdeckt die Namen darunter
  (`name_below_cname_alias`).
- Ein Name kann nicht gleichzeitig eine auf der Befehlszeile gesetzte Domain und ein Eintrag
  sein, der für alle Subdomains antwortet (`wildcard_is_domain`).
- Derselbe Eintrag zweimal (`duplicate_record`) oder zwei Wildcards auf einem Namen
  (`duplicate_wildcard`) werden abgelehnt.
- Ein weitergeleiteter Name kann kein Alias und keine Wildcard sein (`cname_is_forwarded`,
  `wildcard_is_forwarded`). Löschen Sie zuerst seine Weiterleitung.

Namen werden geprüft: Buchstaben, Ziffern und Bindestriche, durch Punkte getrennt
(`invalid_name`). Die weiteren Prüfungen der Seite:

- Ein anderer Typ als `A`, `AAAA` oder `CNAME` (`invalid_type`).
- Ein Wert, der bei `A` keine IPv4-Adresse ist (`invalid_ipv4`) oder bei `AAAA` keine
  IPv6-Adresse (`invalid_ipv6`). Eine IPv6-Adresse mit einem `%`-Scope wird abgelehnt.
- Ein Alias-Ziel, das kein gültiger Name ist (`invalid_cname_target`).
- Ein Alias mit **Auch für alle Subdomains antworten** (`subdomains_on_cname`).

### Befehlszeile

`set-local-names` nimmt jedes Mal die ganze Liste entgegen, und `get-local-names` gibt sie zurück:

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

#### Domains

Eine Domain legt fest, was mit den Namen passiert, die Sie nicht hinzugefügt haben. Ein Eintrag
benötigt keine, und die meisten Installationen haben keine. Die Seite zeigt die Domains nicht an.
Sie behält sie bei, wenn Sie einen Eintrag hinzufügen, bearbeiten oder löschen. Wählen Sie einen
Modus:

- **closed**: nur die Einträge, die Sie hinzufügen, existieren. Andere Namen der Domain existieren
  nicht und antworten mit NXDOMAIN, sie werden nie im Internet gesucht.
- **open**: Ihre Einträge antworten zuerst. Andere Namen der Domain werden im Internet gesucht.
  Einfache Einträge ohne Domain tun dasselbe und sind der bevorzugte Weg.
- **wildcard**: jeder Name der Domain antwortet mit einer IPv4-Adresse und optional einer
  IPv6-Adresse (`address` und `address6`). Ohne die IPv6-Adresse liefert eine IPv6-Abfrage eine
  leere Antwort. Ein Eintrag mit **Auch für alle Subdomains antworten** tut dasselbe und ist der
  bevorzugte Weg.

Unbound antwortet für die Namen von `home.arpa`, die keinen Eintrag haben, bereits mit NXDOMAIN,
daher benötigt `home.arpa` keine geschlossene Domain. Verwenden Sie für eine andere eine Subdomain
einer Domain, die Ihnen gehört, etwa `lan.example.org`. Folgende werden abgelehnt:

- `.local`, das für mDNS reserviert ist (`local_domain_refused`).
- Reverse-Domains wie `168.192.in-addr.arpa` (`reverse_domain_refused`). Die Rückwärtsabfragen
  werden aus Ihren Einträgen erzeugt.
- Eine Domain, die auch weitergeleitet wird (`domain_is_forwarded`). Löschen Sie zuerst ihre
  Weiterleitung.
- Eine doppelt aufgeführte Domain (`duplicate_domain`).

Um die Domains aufzulisten, starten Sie `get-local-names`. Es liefert die `domains` und die
`records`:

```sh
api-cli run module/unbound1/get-local-names --data '{}'
```

Um eine Domain zu entfernen, senden Sie beide vollständigen Listen erneut ohne sie.
`set-local-names` ersetzt beide Listen, kopieren Sie also auch die Einträge aus der Ausgabe,
sonst werden sie gelöscht. Beim Entfernen einer Domain bleiben ihre Einträge erhalten. Die Namen
ohne Eintrag folgen dann einer übergeordneten Domain, einem Wildcard-Eintrag oder einem Alias,
falls es einen gibt. Andernfalls werden sie im Internet gesucht.

## Weiterleitung

Die Weiterleitung sendet die Anfragen zu einer Domain an die DNS-Server, die Sie angeben, statt
im Internet zu suchen. Verwenden Sie sie für Namen, die nur in Ihrem Netzwerk existieren: eine
Active-Directory-Domäne, die vom DHCP Ihres Routers vergebenen Namen, Rückwärtsabfragen Ihres
LAN, einen entfernten Standort über VPN. Alle anderen Namen löst weiterhin das Modul auf. Ein
Suchfeld filtert die Liste der Weiterleitungen.

Eine Weiterleitung hat eine Domain und eine Liste von Servern. Ein Server ist `IP` oder `IP#port`,
zum Beispiel `198.51.100.10` oder `198.51.100.11#5300`. Eine Weiterleitung hat 1 bis 8 Server.
Trennen Sie sie auf der Seite mit Kommas oder Leerzeichen. Auf der Befehlszeile erwartet
`set-forwards` ein JSON-Array.

Das Modul setzt für die Domain die Ausnahmen für DNSSEC und private Adressen, sodass private
Antworten und unsignierte Zonen funktionieren. Die Anfragen einer weitergeleiteten Domain werden
nicht mit DNSSEC validiert.

Server werden abgelehnt, wenn sie:

- IPv6 sind (`ipv6_server_refused`). Weiterleitungsserver sind vorerst nur IPv4.
- Loopback oder `0.0.0.0` sind (`loopback_server_refused`).
- eine falsche Form (`invalid_server`) oder einen falschen Port (`invalid_port`) haben.
- eine Adresse sind, die zum Modul zurückführt (`own_address_refused`): jede Adresse der
  Netzwerkschnittstelle der Standardroute des Knotens und die Abhöradresse auf Port 53. Pasta
  kopiert diese Adressen in den Pod, sodass die Anfrage das Modul nie verlassen würde. Um an einen
  DNS-Server auf diesem Knoten weiterzuleiten, verwenden Sie eine Adresse auf einer anderen
  Schnittstelle.

Eine Domain kann nicht weitergeleitet werden, wenn sie eine lokale Domain, ein Alias oder eine
Wildcard in Lokale Namen ist (`forward_is_local_domain`, `forward_is_cname_alias`,
`forward_is_wildcard`) oder wenn sie bereits weitergeleitet wird (`duplicate_forward`).

### Reverse-Zonen

Um die Rückwärtsabfragen eines LAN weiterzuleiten, geben Sie dessen Netzwerk bei **Netzwerk** ein,
zum Beispiel `192.0.2.0/24`. Die Seite füllt **Domain** mit der Reverse-Zone,
`2.0.192.in-addr.arpa`. Das funktioniert nur mit `/8`-, `/16`- und `/24`-Netzwerken.

### Active Directory

Ein Samba-Domänencontroller des Clusters fügt selbst eine Weiterleitung für seinen Realm hinzu.
Sie erscheint in der Liste mit der Markierung **Active Directory**. Sie wird innerhalb einer
Minute hinzugefügt, wenn der DC erstellt wird, und folgt einer Änderung seiner Adresse (Ereignis
`service-ldap-changed`). Sie folgt einem DC überall im Cluster, und sie bleibt bestehen, wenn das
automatische Ausfüllen aus ist, sodass die Anmeldungen weiter funktionieren. Eine Weiterleitung,
die Sie für dieselbe Domain hinzufügen, ersetzt sie, und die automatische Zeile zeigt **Durch
eine manuelle Weiterleitung ersetzt**. Eine lokale Domain, ein Alias oder eine Wildcard in Lokale
Namen auf demselben Namen ersetzt sie ebenfalls.

Die automatische Weiterleitung wird nicht gegen die Adressen dieses Knotens geprüft. Wenn der DC
auf diesem Knoten läuft, unter einer Adresse der Netzwerkschnittstelle der Standardroute des
Knotens, entsteht eine Schleife: pasta kopiert diese Adresse in den Pod, sodass die Anfrage das
Modul nie verlässt und der Realm nicht aufgelöst wird. Legen Sie den DC oder die Abhöradresse des
Moduls auf eine andere Schnittstelle. Oder fügen Sie eine manuelle Weiterleitung für den Realm auf
eine Adresse hinzu, die der Pod erreichen kann. Die manuelle Weiterleitung ersetzt die
automatische. Das kann nicht passieren, wenn diese Schnittstelle eine öffentliche Adresse hat:
ns8-samba bietet sie für den DC nicht an.

Empfohlen wird, den Samba DC seine übrigen Anfragen an ns8-unbound weiterleiten zu lassen.

1. Geben Sie ns8-unbound eine Abhöradresse, die nicht die Adresse des DC ist.
2. Tragen Sie diese Adresse als DNS-Weiterleitung des Samba DC ein.
3. Lassen Sie die Clients der Domäne beim DC als DNS-Server.

Der Domänencontroller beantwortet die AD-Namen. Alles andere geht an ns8-unbound, mit
DNSSEC-Validierung. Der DC ist ein Client auf dem Knoten oder in Ihrem LAN, und beides ist im
privaten Modus zugelassen.

### Befehlszeile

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

## Automatisches Ausfüllen aus dem Cluster

Auf dem Reiter Cluster-Knoten von Lokale Namen beantwortet der Schalter **Namen aus dem Cluster
übernehmen**:

- Den Hostnamen jeder Traefik-Route des Clusters, mit der Adresse des Knotens, der sie bedient.
- Den FQDN jedes Knotens, mit der Adresse des Knotens.
- Den DoH-Hostnamen dieses Moduls, wenn DoH eingeschaltet ist.

Die Änderung gilt sofort und behält den Cache. Der Schalter ist nach der Installation
eingeschaltet. Wenn er aus ist, werden die Cluster-Namen nicht beantwortet, aber die
Active-Directory-Weiterleitung bleibt.

Die Adresse jedes Knotens kommt aus dem Cluster. Die Tabelle zeigt die **Cluster-Adresse**, eine
**Überschreibung** und die **Verwendete Adresse**. Ein Knoten ohne nutzbare Adresse, zum Beispiel
einer unter `127.0.0.1`, wird als unbekannt angezeigt, und seine Namen werden nicht beantwortet.
Setzen Sie eine Überschreibung mit der IPv4-Adresse des Knotens in Ihrem LAN, wenn die
Cluster-Adresse falsch oder unbekannt ist. Eine Überschreibung wird abgelehnt, wenn sie keine
IPv4-Adresse ist (`invalid_ipv4`), wenn sie Loopback oder `0.0.0.0` ist
(`loopback_address_refused`), wenn der Knoten nicht existiert (`invalid_node_id`) oder wenn der
Knoten bereits eine hat (`duplicate_override`).

Der Reiter Einträge führt auch die Cluster-Namen auf. Filtern Sie sie mit **Quelle**: Manuell oder
Cluster. Für einen Cluster-Namen können Sie:

- ihn über **Ausschließen** unterdrücken, sodass er nicht beantwortet wird. **Einschließen** holt
  ihn zurück.
- einen manuellen Eintrag für denselben Namen hinzufügen. Der manuelle Eintrag gewinnt, und die
  Cluster-Zeile zeigt **Durch einen manuellen Eintrag ersetzt**.

Die Namen werden etwa jede Stunde aktualisiert und sofort, wenn sich eine Route, ein FQDN, ein
Samba DC oder ein Modul ändert. Wenn der Cluster nicht antwortet, bleiben die letzten Namen
erhalten. Ein Knoten, der den Cluster verlassen hat, verliert seine Namen.

## DNS über TLS und DNS über HTTPS

Beide benötigen einen Hostnamen und ein Let's-Encrypt-Zertifikat. Füllen Sie in den Einstellungen
aus:

- **Hostname**: ein öffentlicher Name für diesen Server, zum Beispiel `dns.example.org`. Port 80
  muss für die Zertifikatsanforderung Traefik dieses Knotens erreichen. Für DoH muss der Name auf
  Traefik dieses Knotens auflösen. Für DoT muss der Name die Abhöradresse auf Port 853 erreichen,
  direkt oder über eine NAT-Weiterleitung. DoT wird nur auf der Abhöradresse veröffentlicht. Bei
  einer Abhöradresse im LAN und einem öffentlichen Namen scheitern Geräte außerhalb des LAN,
  sofern der Router Port 853 nicht dorthin weiterleitet.
- **Let's-Encrypt-Zertifikat anfordern**: ein.

Schalten Sie dann eines oder beides ein:

- **DNS over TLS (Port 853)**: Unbound stellt DoT auf der Abhöradresse, Port 853, bereit.
- **DNS over HTTPS**: Traefik stellt `https://dns.example.org/dns-query` auf Port 443 bereit und
  leitet es an Unbound. Kein anderes Modul darf diesen Hostnamen bereits routen
  (`domain_already_used_in_traefik`).

Beide folgen **Anfragen aus jedem Netzwerk beantworten**. Im privaten Modus erreichen sie nur
private Quellen. Bei DoH teilen sich alle Clients das Ratenlimit von "jedem Netzwerk", siehe
[Zugelassene Netzwerke](#zugelassene-netzwerke).

Eine Änderung des Hostnamens fordert bei Traefik ein neues Zertifikat an. Eine Erneuerung setzt
das neue Zertifikat mit einem Neuladen ein, ohne Neustart. Wenn Sie Let's Encrypt ausschalten,
werden DoT und DoH mit ausgeschaltet. Die Seite warnt Sie, bevor Sie speichern.

Die Seite Status zeigt den DoT-Hostnamen, die DoH-URL mit einer Schaltfläche zum Kopieren und eine
Zeile **Zertifikat**. Sie sagt, ob das ausgelieferte Zertifikat ein gültiges
Let's-Encrypt-Zertifikat ist, wer es ausgestellt hat und wann es abläuft. Geprüft wird das
Zertifikat, das DoT ausliefert, oder DoH, wenn DoT aus ist. Ein Zertifikat, das in weniger als 14
Tagen abläuft, wird gekennzeichnet.

Bei einer Wiederherstellung oder einem Klon sind Let's Encrypt, DoT und DoH wieder aus. Der
Hostname bleibt. Schalten Sie zuerst wieder **Let's-Encrypt-Zertifikat anfordern** ein, dann DoT
und DoH. Nur DoT oder DoH einzuschalten schlägt mit `dot_requires_lets_encrypt` oder
`doh_requires_lets_encrypt` fehl.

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

## Weiterleitung über TLS

Manche Netzwerke sperren ausgehenden Port 53. Mit **Weiterleitung über TLS** sendet das Modul jeden
Namen, der nicht lokal, im Cluster oder weitergeleitet ist, über TLS auf Port 853 an Server, die
Sie wählen.

Schalten Sie die Option in den Einstellungen unter Erweitert ein und fügen Sie die **TLS-Upstreams**
hinzu. Schreiben Sie jeden als `IPv4#name`, zum Beispiel `203.0.113.53#dns.example.net`. Hier ist
`#name` der TLS-Name des Servers, den Unbound gegen sein Zertifikat prüft. Er ist kein Port wie
in Weiterleitung. Der Port ist immer 853. Es gibt keine Standardliste.

Das CA-Bundle des Images unbound-server prüft die Zertifikate. Unbound prüft den Upstream beim
Verbinden, nicht beim Speichern.

Es ist ein manueller Schalter. Es gibt keinen automatischen Rückgriff auf Port 53, wenn alle
Upstreams ausfallen, weil ein stiller Rückgriff die Anfragen preisgeben würde, die dieser Modus
schützt. Die Seite Status zeigt eine Zeile pro Upstream, **TLS-Upstream** mit **Erreichbar,
Zertifikat gültig**, **Nicht erreichbar** oder **Zertifikat ungültig**, und eine
Zustandsübersicht zeigt an, wann Sie umschalten sollten.

Regeln:

- `forward_tls_servers_required`: fügen Sie mindestens einen Upstream hinzu, oder schalten Sie den
  Modus aus.
- `tls_name_required`: fügen Sie den TLS-Namen nach `#` hinzu.
- `invalid_tls_name`: verwenden Sie den Hostnamen des Zertifikats, keinen Port.
- `invalid_server`: verwenden Sie eine IPv4-Adresse, gefolgt von `#name`.
- `ipv6_server_refused` und `loopback_server_refused`: wie bei Weiterleitungen.
- `own_address_refused`: die Adresse führt zu diesem Server zurück. Die Abhöradresse wird auf
  jedem Port abgelehnt, weil Port 853 das DoT dieses Moduls sein kann. Eine Adresse auf einer
  anderen Schnittstelle des Knotens, etwa eine VPN-Adresse, wird akzeptiert.
- `duplicate_server`: der Server ist bereits in der Liste.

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

## Werkzeuge

Die Seite Werkzeuge funktioniert nur, solange der Resolver läuft.

**Einen Namen abfragen** fragt diesen Server nach einem Namen und einem Typ (`A`, `AAAA`,
`CNAME`, `MX`, `NS`, `PTR`, `SOA`, `SRV`, `TXT`, `CAA`), so wie ein Gerät Ihres Netzwerks es tun
würde. Die Antwort kann aus dem Cache kommen. Das Ergebnis zeigt:

- Die Antwort und die Antworteinträge mit ihrer TTL.
- Den DNSSEC-Zustand: **Sicher** (signiert und validiert), **Unsicher** (nicht signiert),
  **Ungültig** (die Signaturprüfung ist fehlgeschlagen, Geräte erhalten keine Antwort) oder
  **Unbekannt**.
- Die Quelle: Lokale Namen, Cluster, Weiterleitung oder Internet (Rekursion). Das ist eine
  Schätzung aus den gespeicherten Einstellungen. Bei eingeschalteter Weiterleitung über TLS
  bedeutet Internet (Rekursion) die TLS-Upstreams.
- Die Abfragezeit.

**Cache leeren** entfernt einen Namen aus dem Cache, sodass die nächste Anfrage ihn neu holt.
**Alles leeren** verwirft die zwischengespeicherten Antworten, die noch nicht abgelaufen sind.
Unbound läuft weiter, und die Statistiken bleiben erhalten.

Wenn keine frische Antwort kommt, liefert Unbound die letzte bekannte, bis zu einen Tag nach
ihrem Ablauf. Vermeiden Sie daher **Alles leeren** während eines Ausfalls. Eine alte Antwort kann
auch eine Domain verdecken, deren DNSSEC fehlerhaft ist: leeren Sie den Cache für ihren Namen, um
den Fehler zu sehen.

Beide Werkzeuge schlagen mit `server_not_running` fehl, wenn der Resolver aus ist. Auf der
Befehlszeile:

```sh
api-cli run module/unbound1/lookup --data '{"name": "www.iana.org", "type": "A"}'
api-cli run module/unbound1/flush-cache --data '{"name": "example.com"}'
api-cli run module/unbound1/flush-cache --data '{"all": true}'
```

Die Seite Status zeigt die Statistiken seit dem letzten Neuladen: Abfragen, Cache-Trefferquote
und durch Ratenbegrenzung abgewiesene Abfragen.

## Abfrageprotokoll

**Abfrageprotokoll** steht in den Einstellungen unter Erweitert. Es ist standardmäßig aus.
Schalten Sie es nur zur Fehlersuche bei einem Client ein.

Datenschutzhinweis, wie ihn die Seite anzeigt:

> Jede Abfrage wird mit der Client-Adresse und dem angefragten Namen in das Cluster-Protokoll
> geschrieben. Wer die Cluster-Protokolle lesen kann, kann sie sehen. Schalten Sie es nur zur
> Fehlersuche ein.

Das Protokoll geht in das Journal des Knotens und in das Cluster-Protokoll mit der
Aufbewahrungsdauer des Clusters. Im Container wird nichts gespeichert, und das Modul hat keine
Protokollanzeige.

Fehlschläge werden immer protokolliert, auch bei ausgeschaltetem Abfrageprotokoll. Wenn ein Name
keine Antwort erhält, steht der Grund im Journal, zum Beispiel eine DNSSEC-Signatur, die nicht
validiert:

```sh
journalctl -t unbound-server | grep -E 'SERVFAIL|validation failure' | grep example.org
```

## IPv6-Rekursion

**IPv6-Rekursion** lässt den Resolver die Upstream-DNS-Server über IPv6 erreichen. Clients
verbinden sich weiterhin über IPv4, weil die Abhöradresse nur IPv4 ist. Die Option ist
standardmäßig aus.

Das Speichern wird mit `ipv6_unavailable` abgelehnt, wenn der Knoten keine globale IPv6-Adresse
oder keine IPv6-Standardroute hat. War die Einstellung bereits eingeschaltet, zum Beispiel nach
einer Wiederherstellung auf einen Knoten ohne IPv6, bleibt sie erhalten, wird als deaktiviert
angezeigt und nicht angewendet.

## Backup und Wiederherstellung

Das Modul ist im NS8-Backup enthalten. Das Backup sichert die Einstellungen sowie Ihre Domains,
Einträge, Weiterleitungen, Ausschlüsse, Knotenüberschreibungen und TLS-Upstreams. Es sichert
weder die Cluster-Namen, die neu erstellt werden, noch den Vertrauensanker, der aus dem Image neu
erzeugt wird, noch die Zertifikate.

Nach einer Wiederherstellung oder einem Klon:

- Let's Encrypt, DoT und DoH sind aus. Schalten Sie zuerst wieder Let's Encrypt ein, dann DoT und
  DoH.
- Wenn die gespeicherte Abhöradresse nicht auf dem neuen Knoten ist oder Port 53 dort belegt
  ist, ist das Modul deaktiviert, bis Sie eine Adresse wählen.
- Die Cluster-Namen kommen nach der ersten Aktualisierung zurück.

## Update

```sh
update-module ghcr.io/stephdl/unbound:latest unbound1 --force
```

`--force` lädt das Image erneut herunter. Ohne diese Option wird eine aus `latest` installierte
Instanz nicht aktualisiert.

Ein Update startet den Resolver neu. DNS setzt für kurze Zeit aus, und der Cache wird geleert.
Die Einstellungen und die lokalen Namen bleiben erhalten.

Eine Instanz, die vor dem Update nicht lief, bleibt gestoppt:

- Wenn sie deaktiviert ist, aktivieren Sie sie in den Einstellungen, wenn Sie sie brauchen.
- Wenn sie fehlgeschlagen war oder von Hand gestoppt wurde, beheben Sie die Ursache und speichern
  Sie dann in den Einstellungen.

## Die Seite Status

Die Seite Status zeigt den Zustand des Moduls, die Abhöradresse mit einer Schaltfläche zum
Kopieren, die Gesundheit und die Statistiken.

- **Gesundheit** zeigt **Alles in Ordnung** oder die Anzahl der Probleme. Geprüft werden die
  Container, **DNSSEC-Validierung**, **Ausgehendes DNS (Port 53)**, das Datum unter **Trust Anchor
  aktualisiert** und das Zertifikat. **Internet blockiert** bedeutet, dass kein Root-Server auf
  Port 53 antwortet. **DNSSEC-Fehler** bedeutet, dass die Validierung eines signierten Namens
  fehlgeschlagen ist.
- Bei eingeschalteter Weiterleitung über TLS wird die Prüfung des ausgehenden Ports 53 durch eine
  Zeile pro TLS-Upstream ersetzt.
- **Geräte konfigurieren** gibt die Adresse an, die Sie in Ihren DHCP-Server eintragen, siehe die
  [Client-Anleitung](client-guide.md).

## Deinstallation

```sh
remove-module --no-preserve unbound1
```

Dies entfernt die Firewall-Regeln, die DoH-Route und, wenn keine andere Route den Namen verwendet,
die Let's-Encrypt-Anforderung.
