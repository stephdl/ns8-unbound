# Architektur

[English](../architecture.md) · [Français](../fr/architecture.md) · [Español](../es/architecture.md) · [Italiano](../it/architecture.md) · **Deutsch**

Wie ns8-unbound intern funktioniert. Zur täglichen Nutzung des Moduls siehe das
[Administratorhandbuch](admin-guide.md). Zu den Geräten siehe die
[Client-Anleitung](client-guide.md).

Die Designentscheidungen und die Antworten des Eigentümers stehen im Entscheidungsprotokoll von
[stephdl/dev#24](https://github.com/stephdl/dev/issues/24).

## Images

Das Modul hat zwei Images, beide von `build-images.sh` gebaut.

| Image | Inhalt |
| --- | --- |
| `unbound` | Das Modul selbst: `imageroot` und die UI. Zur Laufzeit hat es keinen Container. |
| `unbound-server` | Alpine mit Unbound, `drill` und `ca-certificates`. Die Versionen von Alpine und Unbound sind in `build-images.sh` festgelegt und werden von Renovate angehoben. |

Das Image `unbound` trägt diese Labels:

- `org.nethserver.max-per-node=1`. Port 53 erlaubt eine Instanz pro Knoten. Der Core setzt dieses
  Label nur im Installationsdialog des Software Center durch, nicht in der Aktion `add-module`.
- `org.nethserver.tcp-ports-demand=1`. Der TCP-Port wird für die DoH-Route verwendet.
- `org.nethserver.rootfull=0`. Das Modul ist rootless.
- `org.nethserver.authorizations`, siehe [Berechtigungen](#berechtigungen).
- `org.nethserver.min-core=3.16.0`.

Der Entrypoint von `unbound-server` macht drei Dinge, bevor er Unbound startet:

1. Er kopiert den Root-Vertrauensanker aus dem Image nach `/var/lib/unbound/root.key`, falls die
   Datei fehlt, und führt dann `unbound-anchor` aus. Ohne Internet wird der gespeicherte Anker
   verwendet.
2. Er führt `install-tls` aus, das `/run/unbound-dot/dot.conf` schreibt. Die Datei ist leer, wenn
   DoT aus ist oder das Zertifikat fehlt, sodass Port 53 nie von DoT abhängt.
3. Er startet `unbound -d`.

`unbound/unbound.conf` und `unbound/entrypoint.sh` folgen den Dateien von ns8-pihole. Die
Release-Checkliste in der README vergleicht sie und listet die Teile auf, die sich absichtlich
unterscheiden: die Abhöradresse und den Port, das TLS-Bundle, die Includes und `install-tls`.
Diese Teile gibt es, weil dieses Modul dem LAN dient und DoT bereitstellt, während das Unbound
von Pi-hole nur innerhalb seines Pods lauscht.

## Der Pod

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

Zwei systemd-User-Units betreiben ihn:

- `unbound.service` erstellt den Pod `unbound`. Die Publish-Argumente stammen aus drei Variablen
  von `state/environment`: `DNS_PUBLISH`, `DOT_PUBLISH` und `DOH_PUBLISH`. Eine `ExecCondition`
  überspringt den Start, solange `ENABLED` nicht `True` ist.
- `unbound-server.service` führt den Container im Pod aus. Die Unit ist an `unbound.service`
  gebunden. Sie bindet das Volume `unbound` auf `/var/lib/unbound` ein und `state/unbound.d` und
  `state/tls-certs` nur lesend.
  - Eine `drill`-Zustandsprüfung fragt alle 30 Sekunden nach der Version, `version.bind`. Unbound
    beantwortet sie selbst mit einer Ablehnung, auch ohne Internet. Jede Antwort gilt als
    bestanden, und kein lokaler Name und keine Weiterleitung kann sie ändern.
  - Nach drei Fehlschlägen startet podman den Container neu, in etwa 2 bis 3 Minuten. Das ist für
    ein eingefrorenes Unbound gedacht. Der Pod bleibt.
  - Ein Ausfall startet den Container nicht neu. `get-health` meldet ihn.
  - Der Container wird trotzdem neu gestartet nach einem Absturz (`Restart=always`), bei einem
    Speichern, das dies erfordert, bei einem Update oder bei einem fehlgeschlagenen Neuladen des
    Zertifikats.
  - `unbound-anchor` läuft nur beim Start, daher kann bei einem alten Vertrauensanker ein
    Neustart von Hand nötig sein.

Zwei weitere Units helfen:

- `get-certificate.service` holt das DoT-Zertifikat, bevor der Server startet. Die Unit wird
  übersprungen, wenn DoT aus ist.
- `cluster-names.timer` aktualisiert die Namen des Clusters, siehe [Cluster-Namen](#cluster-namen).

Der Pod veröffentlicht:

- `LISTEN_IP:53`, TCP und UDP, immer.
- `LISTEN_IP:853`, nur TCP, mit DoT.
- `127.0.0.1:TCP_PORT` auf den Container-Port 5380, mit DoH. Nur Traefik verwendet ihn.

Der Pod tritt keinem eigenen Podman-Netzwerk bei. Er verwendet pasta, daher behält ein
veröffentlichter Port die echte Adresse des Clients.

## Quelladressen mit pasta

Unbound filtert Clients mit `access-control`, es muss also wissen, welche Quelladresse pasta
zeigt. Zwei Fälle wurden auf einem Knoten gemessen.

Ein Client auf dem Knoten selbst, etwa ein Samba DC oder `dig`, der eine IPv4-Abhöradresse auf
der Netzwerkschnittstelle der Standardroute abfragt. Pasta kopiert diese Adresse in den Pod, kann
sie also nicht als Quelle beibehalten. Podman 5.3 und neuer starten pasta mit
`--map-guest-addr 169.254.1.2`, und Unbound sieht die Anfrage als von `169.254.1.2` kommend. Im
privaten Modus hat `network.conf` die Zeile `access-control: 169.254.1.2/32 allow`. Die Adresse
steht nicht in der Liste der privaten Quellen, daher ändern sich die Firewall-Regeln und die
Zulassungsliste von Traefik nicht. Ein Paket von außen mit dieser Quelle wird von der Firewall
verworfen.

Bei jeder anderen Abhöradresse, etwa einer IPv6-Adresse oder einer Adresse auf einer anderen
Schnittstelle, erreicht eine Anfrage vom Knoten Unbound mit der Knotenadresse als Quelle. Eine
private Adresse wird wie jeder private Client zugelassen. Eine öffentliche Adresse wird abgelehnt.

Auch die DoH-Veröffentlichung auf `127.0.0.1` wird von pasta an die `eth0`-Adresse des Pods
zugestellt, mit einer Knotenadresse als Quelle. Ein Listener auf dem Loopback des Pods erhält
nichts. Aus diesem Grund bindet `doh.conf` `0.0.0.0@5380` und setzt darauf
`interface-action allow`. Das ist sicher, weil der Pod den Port nur auf dem Loopback des Knotens
veröffentlicht. Port 53 behält die `access-control` aus `network.conf`. Alle DoH-Clients
erreichen Unbound von derselben Adresse, daher teilen sie sich ein Ratenlimit, wenn "jedes
Netzwerk" eingeschaltet ist.

## Konfigurationsdateien

Das Image enthält `unbound.conf` mit den festen Einstellungen: DNSSEC-Härtung, den
Vertrauensanker, den Control-Socket und das CA-Bundle. Das Modul schreibt den Rest in
`state/unbound.d`, das im Container nur lesend eingebunden ist.

| Datei | Geschrieben von | Inhalt |
| --- | --- | --- |
| `network.conf` | `10configure` | `access-control`-Zeilen und `ip-ratelimit: 1000` nur bei "jedem Netzwerk" |
| `doh.conf` | `10configure` | Der DoH-Listener, leer, solange DoH aus ist |
| `advanced.conf` | `10configure` | `log-queries`, `do-ip6` und, bei Weiterleitung über TLS, die Root-`forward-zone` |
| `local.conf` | dem Zonen-Compiler | Lokale Namen, Weiterleitungen, Cluster-Namen |

Unbound liest den Control-Socket `/run/unbound.ctl` innerhalb des Containers. Das Modul erreicht
ihn mit `podman exec`. Auf dem Knoten lauscht nichts dafür.

`tls-cert-bundle` bleibt in `unbound.conf` und nicht in `advanced.conf`. Unbound baut seinen
ausgehenden TLS-Kontext nur beim Start, und ein Neuladen lädt diese Zeile nicht.

## Zonen-Compiler

`imageroot/pypkg/unbound_zones.py` hat eine reine Funktion, `compile(state)`. Sie liest den
Zustand, baut ein Modell und schreibt den Text von `local.conf` einmal. Sie macht kein I/O,
sodass `unit-tests/` sie unter pytest ausführen.

Das Modell wird von mehreren Funktionen gefüllt, die in dieser Reihenfolge laufen:

1. `_domains`. Jede eingetragene Domain erhält eine Zone: `static` für eine geschlossene Domain,
   `transparent` für eine offene, `redirect` für eine Wildcard-Domain.
2. `_wildcards`. Die Adresse einer Wildcard-Domain und die Einträge mit "allen Subdomains" werden
   zu `redirect`-Zonen mit `local-data`. Ein Wildcard-Wert hat eine IPv4-Adresse und eine
   optionale IPv6-Adresse, geschrieben als zwei `local-data`-Zeilen. Eine Wildcard hat keinen PTR.
3. `_records`. Ein Eintrag in einer eingetragenen Domain ist `local-data` dieser Zone. Ein Eintrag
   außerhalb jeder Domain erhält seine eigene `transparent`-Zone, sodass nur dieser Name lokal ist
   und der Rest seiner übergeordneten Domain weiterhin aus dem Internet kommt.
4. `_cnames`. Ein Alias auf einen Namen, der eine Adresse hat, in den Einträgen, in den
   Cluster-Namen oder unter einer Wildcard, wird auf die Adresse reduziert. Unbound folgt einem
   lokalen Ziel nicht, daher bekämen glibc-Clients sonst keine Antwort. Ein Alias auf einen
   externen Namen erhält eine `redirect`-Zone mit dem CNAME.
5. `_cluster`. Jeder Cluster-Name ist `local-data`, sofern ihn keine manuelle Zeile und kein
   Ausschluss übernimmt und das automatische Ausfüllen nicht aus ist. Ein Name innerhalb einer
   eingetragenen Domain kommt in diese Zone. Ein Name außerhalb erhält seine eigene
   `transparent`-Zone. Ein Cluster-Name hat keinen PTR.
6. `_ptrs`. Ein Eintrag mit PTR erhält eine Reverse-Zone, `transparent`, sodass sie Vorrang vor
   den leeren RFC-1918-Zonen hat, die Unbound standardmäßig hat.
7. `_forwards`. Jede Weiterleitung schreibt `domain-insecure` und `private-domain` für ihre
   Domain, eine `transparent`-Zone und einen `forward-zone`-Block. Die Realm-Weiterleitungen von
   Active Directory kommen hier zu den manuellen hinzu, sofern keine manuelle Weiterleitung und
   kein lokaler Name die Domain belegt.
8. `_exceptions`. Ein Name unterhalb einer Wildcard ohne eigene Zone würde mit der
   Wildcard-Adresse antworten. Er erhält eine `static`-Zone.

In Unbound gewinnt die spezifischste Zone, deshalb sind die Weiterleitungen und die PTR-Zonen
`transparent`-Zonen ihres eigenen Namens.

Jeder Wert läuft durch eine letzte Sicherung (`_safe`), bevor er die Datei erreicht. Ein Wert mit
einem Zeichen außerhalb von Buchstaben, Ziffern, Punkt, Doppelpunkt und Bindestrich löst einen
Fehler aus, sodass eine von Hand bearbeitete `dns.json` keine Konfigurationszeile einschleusen
kann.

`validate` liefert NS8-Feldfehler, etwa `cname_not_alone` oder `duplicate_wildcard`. Die Aktionen
rufen es im Eingabeschritt auf. Eine wiederhergestellte oder von Hand bearbeitete `dns.json` hat
keine Eingabeprüfung durchlaufen, daher überspringt `drop_invalid` jede fehlerhafte Zeile mit
einer Warnung, und eine Wiederherstellung scheitert nie daran.

## Abgelaufene Antworten

`serve-expired: yes` hält eine Antwort noch 86400 Sekunden nach Ablauf ihrer TTL nutzbar
(`serve-expired-ttl`). Unbound versucht zuerst 1800 ms lang, eine frische zu bekommen
(`serve-expired-client-timeout`), und sendet dann die alte mit einer TTL von höchstens 30
(`serve-expired-reply-ttl`). Ein Timeout von 0 würde jeden Tag alte Antworten senden, selbst wenn
die Server erreichbar sind. `reload_keep_cache` behält die alten Antworten, ein Neustart oder ein
vollständiges `reload` verwirft sie. "Alles leeren" (`flush_zone .`) verwirft nur die Antworten,
deren TTL noch läuft. `get-health` leert zuerst `iana.org`, damit eine alte Antwort kein DNSSEC
belegen kann.

## Anwenden im laufenden Betrieb

`set-local-names`, `set-forwards`, `set-cluster-names`, die stündliche Aktualisierung und die
Cluster-Ereignisse werden ohne Neustart angewendet, sodass der Cache erhalten bleibt.
`unbound_local.apply` macht Folgendes:

1. Es schreibt `local.conf`.
2. Es führt `unbound-checkconf` für die gesamte Konfiguration aus. Bei gestopptem Pod läuft es in
   einem Einmal-Container desselben Images. Eine abgelehnte Datei wird zurückgesetzt, und die
   Aktion schlägt fehl.
3. Es schreibt `dns.json`.
4. Es wartet bis zu 30 Sekunden auf den Control-Socket und führt dann `reload_keep_cache` aus.
   Wenn das fehlschlägt, führt es `reload` aus, was den Cache verwirft. Wenn der Socket nach 30
   Sekunden immer noch nicht antwortet, behält es die neuen Dateien, überspringt das Neuladen und
   meldet Erfolg. Unbound liest sie beim nächsten Start.
5. Wenn das Neuladen fehlschlägt, werden beide Dateien zurückgesetzt, sodass der gespeicherte
   Zustand dem entspricht, was Unbound ausführt.

`apply_if_changed` überspringt das alles, wenn sich der kompilierte Text nicht geändert hat. Eine
Lock-Datei serialisiert die Schreiber von `dns.json`, `cluster-names.json` und `local.conf`.

`configure-module` startet beide Units neu, was den Cache verwirft, mit diesen Ausnahmen:

- Nur `advanced.conf` hat sich geändert: das Abfrageprotokoll, die IPv6-Rekursion, die
  Weiterleitung über TLS. Dann genügt ein Neuladen. Das Speichern greift auf einen Neustart
  zurück, wenn das Neuladen fehlschlägt.
- Ein Neustart ist weiterhin nötig, wenn sich `ENABLED`, `LISTEN_IP`, `DNS_ANY_NETWORK`,
  `TRAEFIK_HOST`, `TRAEFIK_LETS_ENCRYPT`, `DOT_ENABLED`, `DOH_ENABLED` oder `AUTOFILL_ENABLED`
  geändert hat, weil sich die Publish-Argumente des Pods oder die Listener ändern.
- Das Einschalten der IPv6-Rekursion benötigt einen Pod, der bereits IPv6 hat. Ein Pod, der
  gestartet wurde, bevor der Knoten IPv6 erhielt, muss neu gestartet werden.
- Das Einschalten der Weiterleitung über TLS benötigt ein laufendes Unbound, das beim Start
  `tls-cert-bundle` geladen hat.
- Das Deaktivieren des Moduls stoppt und deaktiviert beide Units.

Ein erneuertes DoT-Zertifikat wird vom Handler `certificate-changed` eingesetzt. Er holt die
Dateien, führt `install-tls` im Container aus und lädt neu. Wenn das fehlschlägt, startet er
`unbound-server.service` neu.

## Update

Die Core-Aktion `update-module` macht Folgendes, in dieser Reihenfolge:

1. Sie lädt die neuen Images, installiert das neue `imageroot`, lädt die systemd-Units neu und
   aktualisiert `state/environment`.
2. Sie führt die Skripte von `imageroot/update-module.d/` in alphabetischer Reihenfolge aus. Ein
   fehlschlagendes Skript ergibt eine Warnung im Journal, und das nächste läuft. Ein nicht
   ausführbares Skript wird übersprungen.
3. Sie entfernt das Image `unbound-server` der ersetzten Version.

`20restart` führt `try-restart` für `unbound.service` und `unbound-server.service` aus. Eine
laufende Instanz wechselt auf das neue Image, und ihr Cache geht verloren. Eine Instanz, die nicht
läuft, bleibt gestoppt, wenn sie deaktiviert, von Hand gestoppt oder fehlgeschlagen ist.

Ein Update schreibt die generierten Dateien nicht neu. Das sind `network.conf`, `doh.conf`,
`advanced.conf` und die Variablen `DNS_PUBLISH`, `DOT_PUBLISH` und `DOH_PUBLISH`. Eine Änderung
ihrer Vorlage muss ein Skript in `imageroot/update-module.d/` mitliefern, das sie neu schreibt,
mit einer Nummer kleiner als `20restart`. `local.conf` benötigt kein Skript, weil die stündliche
Aktualisierung sie neu kompiliert.

## Cluster-Namen

Das automatische Ausfüllen hält einen Snapshot des Clusters in `state/cluster-names.json`. Der
Snapshot enthält Rohdaten:

- Die Knoten, aus der Cluster-Aktion `list-nodes`: ID, Name, FQDN und `main_ip`.
- Die Hostnamen der Traefik-Routen, aus `list-routes` des Standard-Traefik jedes Knotens. Nur
  `module-removed` lässt die Routen des entfernten Moduls weg. Die DoH-Route dieses Moduls ist
  ebenfalls ein Cluster-Name.
- Die Active-Directory-Realms und die Adresse jedes Samba DC, aus `get-configuration` jedes DC,
  den der Cluster als `ldap`-Provider mit `schema=ad` führt.

`unbound_zones` löst die Adressen beim Kompilieren auf: die Überschreibung des Knotens, sonst
seine `main_ip`. Ein Knoten, dessen `main_ip` Loopback oder leer ist, gilt als unbekannt, und
seine Namen werden nicht beantwortet.

Der Snapshot wird neu erstellt:

- Durch `cluster-names.timer`, 2 Minuten nach dem Start und dann jede Stunde, mit einer
  zufälligen Verzögerung von bis zu 5 Minuten.
- Durch die Ereignisse `hosts-changed` und `fqdn-changed`. Das erste aktualisiert nach 10 Sekunden
  ein zweites Mal, weil Traefik das Ereignis sendet, bevor seine API die neue Route aufführt.
- Durch `module-removed`, das die Routen und den DC des entfernten Moduls weglässt.
- Durch `service-ldap-changed` eines Samba-Moduls, wenn ein DC erstellt wird oder seine Adresse
  ändert. OpenLDAP sendet dasselbe Ereignis, und es wird ignoriert.
- Durch `configure-module` und `set-cluster-names`.

Eine Aktualisierung erfolgt nach bestem Bemühen. Wenn ein Aufruf an den Cluster fehlschlägt,
bleibt der letzte Snapshot, und die Aktion läuft weiter. Ein Knoten, der für einen Moment keine
Metriken hat, was `list-nodes` als `127.0.0.1` ohne FQDN anzeigt, behält seinen letzten FQDN und
seine letzte Adresse. Ein Knoten, der den Cluster verlassen hat, wird nicht mehr aufgeführt und
verliert daher seine Namen. Zwei Aktualisierungen können parallel laufen, und ein Snapshot, der
älter als der gespeicherte ist, wird verworfen.

Die Realm-Weiterleitung von Active Directory folgt einem DC überall im Cluster. Sie bleibt, wenn
das automatische Ausfüllen aus ist. Sie wird nicht gegen die Adressen geprüft, die pasta in den
Pod kopiert: ein DC auf diesem Knoten unter einer Adresse der Schnittstelle der Standardroute
erhält eine Weiterleitung, die eine Schleife bildet. Das Administratorhandbuch sagt, was zu tun
ist.

## Zustand

`state/environment` enthält die Einstellungen, die jeweils aus einem Wert bestehen:

| Variable | Bedeutung |
| --- | --- |
| `ENABLED` | Der Resolver ist eingeschaltet |
| `LISTEN_IP` | IPv4-Adresse, auf der Port 53 veröffentlicht wird |
| `DNS_ANY_NETWORK` | Jedes Netzwerk darf anfragen |
| `AUTOFILL_ENABLED` | Die Namen des Clusters beantworten, standardmäßig ein |
| `TRAEFIK_HOST`, `TRAEFIK_LETS_ENCRYPT` | Hostname und Zertifikatsanforderung |
| `DOT_ENABLED`, `DOH_ENABLED` | Schalter für DoT und DoH |
| `LOG_QUERIES`, `IPV6_RECURSION`, `FORWARD_TLS` | Erweiterte Schalter |
| `DNS_PUBLISH`, `DOT_PUBLISH`, `DOH_PUBLISH` | Publish-Argumente für Podman, berechnet |
| `DNS_FW_ADDRESS` | Die Adresse, für die die Firewall-Regeln angewendet wurden |

Der Core setzt außerdem `TCP_PORT`, den lokalen Port der DoH-Route, und `UNBOUND_SERVER_IMAGE`,
das Image, das die Units ausführen.

`state/dns.json` enthält die Listen, mit `"version": 1`: `domains`, `records`, `forwards`,
`cluster_exclusions`, `node_overrides` und `forward_tls_servers`. Bei einer unbekannten Version
schlagen die Aktionen fehl, statt die Datei zu überschreiben. Eine künftige Schemaänderung gehört
in `imageroot/update-module.d/`, nie in die Wiederherstellung.

`state/cluster-names.json` enthält den oben beschriebenen Cluster-Snapshot.

Das Backup sichert `state/dns.json`, aufgeführt in `imageroot/etc/state-include.conf`, und die
Werte von `state/environment`, die die Wiederherstellung liest. Es sichert nicht:

- `cluster-names.json`. Die Wiederherstellung führt `configure-module` aus, das die Datei neu
  erstellt.
- Das Volume `unbound`. Der Vertrauensanker kommt aus dem Image zurück.
- Die Zertifikate in `state/tls-certs` und die generierten Dateien von `state/unbound.d`.

Wiederherstellung und Klon führen `configure-module` mit allen Feldern aus, außer
`forward_tls_servers`, das mit `dns.json` zurückkommt, und mit `lets_encrypt`, `dot_enabled` und
`doh_enabled` auf `false`, da während einer Wiederherstellung keine Zertifikatsanforderung
erfolgen darf. DoT und DoH kommen ausgeschaltet zurück, und der Hostname bleibt. Wenn
`LISTEN_IP` nicht auf dem Zielknoten ist oder Port 53 dort belegt ist, kommt das Modul mit
`enabled` false und allen Daten zurück. Die UI zeigt den Hinweis "Abhöradresse nicht verfügbar"
nur, wenn die Adresse auf dem Knoten fehlt. Ein belegter Port 53 ergibt keinen Hinweis. Das
IPv6-Flag und die Liste der Weiterleitung über TLS bleiben auch auf einem Knoten ohne IPv6
erhalten, und fehlerhafte Upstream-Zeilen werden mit einer Warnung übersprungen, sodass eine
Wiederherstellung nie daran scheitert.

## Firewall

`bin/apply-dns-firewall` verwaltet die Rich Rules des Moduls in der Standardzone. Jede Regel
nennt die Abhöradresse als Ziel, sodass Regeln von ns8-pihole auf demselben Knoten nicht
angetastet werden.

- Privater Modus: 53/tcp und 53/udp, bei DoT zusätzlich 853/tcp, aus `10.0.0.0/8`,
  `172.16.0.0/12`, `192.168.0.0/16` und `100.64.0.0/10`. Eine IPv6-Abhöradresse würde `fc00::/7`
  und `fe80::/10` verwenden, aber die Abhöradresse ist vorerst nur IPv4.
- "Jedes Netzwerk": dieselben Ports aus jeder Quelle.

Der Helfer fügt die neuen Regeln hinzu, bevor er die alten entfernt, sodass das LAN Port 53 beim
Umschalten behält. `DNS_FW_ADDRESS` merkt sich die Adresse des letzten Laufs, und ein
fehlgeschlagenes Entfernen wird erneut versucht. Der Helfer nimmt die Adresse als Parameter,
ohne IPv4-Annahme. Das Deaktivieren des Moduls und `destroy-module` entfernen alle Regeln.

Die DoH-Route folgt derselben Richtlinie. Traefik erhält `ip_allowlist` mit allen privaten
Quellen, IPv6 eingeschlossen, oder eine leere Liste bei "jedem Netzwerk".

## Berechtigungen

`org.nethserver.authorizations` ist `node:fwadm cluster:reader traefik@any:fulladm samba@any:reader`.

- `node:fwadm`: die Firewall-Regeln.
- `cluster:reader`: `list-nodes`, für FQDN und Adresse der Knoten.
- `samba@any:reader`: `get-configuration` der Samba DCs, für den Realm und seine Adresse.
- `traefik@any:fulladm`: `set-certificate`, `set-route`, `get-route`, `delete-route` des Traefik
  dieses Knotens und `list-routes` auf dem Traefik jedes Knotens.

Die letzte ist bewusst weit gefasst. Der Core behält eine Rolle pro Agent, daher ist das Paar
`traefik@any:reader` und `traefik@node:fulladm` nicht zuverlässig: jedes der beiden Labels könnte
gewinnen, und `set-certificate` erhielt einen 403. Der Preis ist die Verwaltung von Routen und
Zertifikaten auf jedem Traefik.

## Aktionen und Ereignisse

| Aktion | Aufgabe |
| --- | --- |
| `configure-module` | Einstellungen. Schritte: `05validate`, `07certificate`, `08route`, `10configure`, `12cluster_names`, `15local_names`, `20firewall`, `80start_services` |
| `get-configuration` | Einstellungen, Knotenadressen mit dem Zustand der Ports 53 und 853 |
| `get-local-names`, `set-local-names` | Domains und Einträge, jedes Mal die ganze Liste |
| `get-forwards`, `set-forwards` | Weiterleitungen, jedes Mal die ganze Liste |
| `get-cluster-names`, `set-cluster-names` | Cluster-Zeilen, Ausschlüsse, Knotenüberschreibungen, Schalter für automatisches Ausfüllen |
| `get-health` | Zustand der Container, DNSSEC, ausgehender Port 53, TLS-Upstreams, Zertifikat |
| `get-statistics` | Zähler von `unbound-control stats_noreset` |
| `lookup`, `flush-cache` | Seite Werkzeuge |
| `restore-module`, `clone-module` | Siehe [Zustand](#zustand) |

Ereignisse: `hosts-changed`, `fqdn-changed`, `module-removed`, `service-ldap-changed`
aktualisieren die Cluster-Namen.
`certificate-changed` lädt das DoT-Zertifikat neu.

Das erste Release hat keine Migration: `dns.json` beginnt mit Version 1.

## Tests

- `unit-tests/` enthält pytest-Tests von `imageroot/pypkg`, zuerst des Compilers, und von
  `unbound/unbound.conf`. `AGENTS.md` nennt den Befehl.
- `tests/` enthält die Robot-Framework-Suite, nach Bereichen aufgeteilt, die auf einem Knoten von
  der NS8-Testinfrastruktur ausgeführt wird.
  Die CI führt sie in zwei Szenarien aus: `install` installiert das zu testende Image, und
  `update` installiert das letzte Release und aktualisiert es dann auf dieses Image.
