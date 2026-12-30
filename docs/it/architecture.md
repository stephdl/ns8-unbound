# Architettura

[English](../architecture.md) · [Français](../fr/architecture.md) · [Español](../es/architecture.md) · **Italiano** · [Deutsch](../de/architecture.md)

Come funziona ns8-unbound al suo interno. Per l'uso quotidiano del modulo, vedere la
[guida per l'amministratore](admin-guide.md). Per i dispositivi, vedere la
[guida per i client](client-guide.md).

Le scelte progettuali e le risposte del proprietario sono nel registro delle decisioni di
[stephdl/dev#24](https://github.com/stephdl/dev/issues/24).

## Immagini

Il modulo ha due immagini, entrambe costruite da `build-images.sh`.

| Immagine | Contenuto |
| --- | --- |
| `unbound` | Il modulo stesso: `imageroot` e la UI. Non ha alcun container in esecuzione. |
| `unbound-server` | Alpine con Unbound, `drill` e `ca-certificates`. Le versioni di Alpine e Unbound sono fissate in `build-images.sh` e aggiornate da Renovate. |

L'immagine `unbound` porta queste label:

- `org.nethserver.max-per-node=1`. La porta 53 consente un'istanza per nodo. Il core applica
  questa label solo nella finestra di installazione del Software center, non nell'azione
  `add-module`.
- `org.nethserver.tcp-ports-demand=1`. La porta TCP è usata per la route DoH.
- `org.nethserver.rootfull=0`. Il modulo è rootless.
- `org.nethserver.authorizations`, vedere [Autorizzazioni](#autorizzazioni).
- `org.nethserver.min-core=3.16.0`.

L'entrypoint di `unbound-server` fa tre cose prima di avviare Unbound:

1. Copia il trust anchor root dall'immagine in `/var/lib/unbound/root.key` se il file manca, poi
   esegue `unbound-anchor`. Senza Internet, viene usato l'anchor memorizzato.
2. Esegue `install-tls`, che scrive `/run/unbound-dot/dot.conf`. Il file è vuoto quando DoT è
   disattivato o il certificato manca, quindi la porta 53 non dipende mai da DoT.
3. Avvia `unbound -d`.

`unbound/unbound.conf` e `unbound/entrypoint.sh` seguono i file di ns8-pihole. La checklist di
rilascio nel README li confronta ed elenca le parti che differiscono di proposito: indirizzo e
porta di ascolto, il bundle TLS, gli include e `install-tls`. Queste parti esistono perché
questo modulo serve la LAN e DoT, mentre l'Unbound di Pi-hole è in ascolto solo all'interno del
suo pod.

## Il pod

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

Lo eseguono due unità utente di systemd:

- `unbound.service` crea il pod `unbound`. Gli argomenti di pubblicazione vengono da tre
  variabili di `state/environment`: `DNS_PUBLISH`, `DOT_PUBLISH` e `DOH_PUBLISH`. Una
  `ExecCondition` salta l'avvio finché `ENABLED` non è `True`.
- `unbound-server.service` esegue il container nel pod. È legata a `unbound.service`. Monta il
  volume `unbound` su `/var/lib/unbound`, e `state/unbound.d` e `state/tls-certs` in sola
  lettura.
  - Un health check `drill` chiede la versione, `version.bind`, ogni 30 secondi. Unbound
    risponde da sé con un rifiuto, senza bisogno di Internet. Qualsiasi risposta è valida, e nessun nome
    locale o inoltro può modificarla.
  - Dopo tre fallimenti, podman riavvia il container, in circa 2 o 3 minuti. Serve per un
    Unbound bloccato. Il pod resta.
  - Un'interruzione di rete non riavvia il container. La segnala `get-health`.
  - Il container si riavvia comunque dopo un crash (`Restart=always`), un salvataggio che lo
    richiede, un aggiornamento, o un reload del certificato fallito.
  - `unbound-anchor` viene eseguito solo all'avvio, quindi un trust anchor vecchio può
    richiedere un riavvio manuale.

Aiutano altre due unità:

- `get-certificate.service` recupera il certificato DoT prima dell'avvio del server. Viene
  saltata quando DoT è disattivato.
- `cluster-names.timer` aggiorna i nomi del cluster, vedere [Nomi del cluster](#nomi-del-cluster).

Il pod pubblica:

- `LISTEN_IP:53`, TCP e UDP, sempre.
- `LISTEN_IP:853`, solo TCP, con DoT.
- `127.0.0.1:TCP_PORT` verso la porta 5380 del container, con DoH. La usa solo Traefik.

Il pod non si collega a una rete Podman dedicata. Usa pasta, quindi una porta pubblicata
conserva l'indirizzo reale del client.

## Indirizzi di origine con pasta

Unbound filtra i client con `access-control`, quindi deve sapere quale indirizzo di origine
mostra pasta. Su un nodo sono stati misurati due casi.

Un client sul nodo stesso, come un Samba DC o `dig`, che interroga un indirizzo di ascolto IPv4
sull'interfaccia di rete della route predefinita. Pasta copia quell'indirizzo nel pod, quindi
non può conservarlo come origine. Podman 5.3 e successivi avviano pasta con
`--map-guest-addr 169.254.1.2`, e Unbound vede la query arrivare da `169.254.1.2`. In modalità
privata `network.conf` ha la riga `access-control: 169.254.1.2/32 allow`. L'indirizzo non è
nell'elenco delle origini private, quindi le regole del firewall e la allow list di Traefik non
cambiano. Un pacchetto remoto con questa origine viene scartato dal firewall.

Per qualsiasi altro indirizzo di ascolto, come un indirizzo IPv6 o un indirizzo su un'altra
interfaccia, una query dal nodo raggiunge Unbound con l'indirizzo del nodo come origine. Un
indirizzo privato è consentito come qualsiasi client privato. Un indirizzo pubblico viene
rifiutato.

Anche la pubblicazione DoH su `127.0.0.1` viene consegnata da pasta all'indirizzo `eth0` del
pod, con un indirizzo del nodo come origine. Un listener sul loopback del pod non riceve nulla.
Per questo motivo, `doh.conf` effettua il bind su `0.0.0.0@5380` e vi imposta
`interface-action allow`. È sicuro perché il pod pubblica la porta solo sul loopback del nodo.
La porta 53 conserva l'`access-control` di `network.conf`. Tutti i client DoH raggiungono
Unbound dallo stesso indirizzo, quindi condividono un unico limite di frequenza quando
"qualsiasi rete" è attivo.

## File di configurazione

L'immagine contiene `unbound.conf` con le impostazioni fisse: hardening DNSSEC, il trust anchor,
il socket di controllo e il bundle CA. Il modulo scrive il resto in `state/unbound.d`, montata
in sola lettura nel container.

| File | Scritto da | Contenuto |
| --- | --- | --- |
| `network.conf` | `10configure` | righe `access-control`, e `ip-ratelimit: 1000` solo con "qualsiasi rete" |
| `doh.conf` | `10configure` | Il listener DoH, vuoto quando DoH è disattivato |
| `advanced.conf` | `10configure` | `log-queries`, `do-ip6` e, con l'inoltro su TLS, la `forward-zone` root |
| `local.conf` | il compilatore di zone | Nomi locali, inoltri, nomi del cluster |

Unbound legge il socket di controllo `/run/unbound.ctl` all'interno del container. Il modulo lo
raggiunge con `podman exec`. Sul nodo nulla è in ascolto per esso.

`tls-cert-bundle` resta in `unbound.conf` e non in `advanced.conf`. Unbound costruisce il suo
contesto TLS in uscita solo all'avvio, e un reload non carica quella riga.

## Compilatore di zone

`imageroot/pypkg/unbound_zones.py` ha una funzione pura, `compile(state)`. Legge lo stato,
costruisce un modello e scrive una sola volta il testo di `local.conf`. Non fa I/O, quindi
i test in `unit-tests/` la eseguono con pytest.

Il modello è riempito da contributori eseguiti in quest'ordine:

1. `_domains`. Ogni dominio dichiarato ottiene una zona: `static` per un dominio chiuso,
   `transparent` per uno aperto, `redirect` per un dominio jolly.
2. `_wildcards`. L'indirizzo di un dominio jolly, e i record con "tutti i sotto-domini",
   diventano zone `redirect` con `local-data`. Un valore jolly ha un indirizzo IPv4 e un
   indirizzo IPv6 facoltativo, scritti come due righe `local-data`. Un jolly non ha PTR.
3. `_records`. Un record in un dominio dichiarato è `local-data` di quella zona. Un record fuori
   da ogni dominio ottiene una propria zona `transparent`, così solo quel nome è locale e il
   resto del suo dominio padre continua ad arrivare da Internet.
4. `_cnames`. Un alias verso un nome che ha un indirizzo, nei record, nei nomi del cluster o
   sotto un jolly, viene appiattito nell'indirizzo. Unbound non insegue una destinazione locale,
   quindi senza questo passaggio i client glibc non riceverebbero risposta. Un alias verso un nome esterno
   ottiene una zona `redirect` con il CNAME.
5. `_cluster`. Ogni nome del cluster è `local-data`, a meno che non lo gestisca una riga
   manuale o un'esclusione, o la compilazione automatica sia disattivata. Un nome dentro un
   dominio dichiarato va in quella zona. Un nome esterno ottiene una propria zona
   `transparent`. Un nome del cluster non ha PTR.
6. `_ptrs`. Un record con PTR ottiene una zona inversa, `transparent`, così prevale sulle zone
   RFC 1918 vuote che Unbound ha per impostazione predefinita.
7. `_forwards`. Ogni inoltro scrive `domain-insecure` e `private-domain` per il suo dominio, una
   zona `transparent` e un blocco `forward-zone`. Gli inoltri dei realm di Active Directory si
   uniscono qui a quelli manuali, a meno che un inoltro manuale o un nome locale non occupi già il
   dominio.
8. `_exceptions`. Un nome sotto un jolly senza una zona propria risponderebbe con l'indirizzo
   jolly. Ottiene una zona `static`.

In Unbound prevale la zona più specifica, ed è per questo che gli inoltri e le zone PTR sono
zone `transparent` con il proprio nome.

Ogni valore passa per un'ultima protezione (`_safe`) prima di arrivare al file. Un valore con un
carattere diverso da lettere, cifre, punto, due punti e trattino genera un errore, quindi un
`dns.json` modificato a mano non può iniettare una riga di configurazione.

`validate` restituisce errori di campo NS8, come `cname_not_alone` o `duplicate_wildcard`. Le
azioni lo chiamano al passaggio di input. Un `dns.json` ripristinato o modificato a mano non ha
superato alcun controllo di input, quindi `drop_invalid` salta ogni riga errata con un avviso, e
un ripristino non fallisce mai per questo.

## Risposte scadute

`serve-expired: yes` mantiene utilizzabile una risposta per 86400 secondi dopo il suo TTL
(`serve-expired-ttl`). Unbound prima prova a ottenerne una fresca per 1800 ms
(`serve-expired-client-timeout`), poi invia quella vecchia con un TTL di 30 al massimo
(`serve-expired-reply-ttl`). Un timeout di 0 invierebbe risposte vecchie ogni giorno, anche con
i server attivi. `reload_keep_cache` conserva le risposte vecchie, mentre un riavvio o un
`reload` completo le eliminano. "Svuota tutto" (`flush_zone .`) elimina solo le risposte il cui TTL è
ancora in corso. `get-health` svuota prima `iana.org`, così una risposta vecchia non può
dimostrare DNSSEC.

## Applicazione a caldo

`set-local-names`, `set-forwards`, `set-cluster-names`, l'aggiornamento orario e gli eventi del
cluster si applicano senza riavvio, quindi la cache viene conservata. `unbound_local.apply` fa
questo:

1. Scrive `local.conf`.
2. Esegue `unbound-checkconf` sull'intera configurazione. Con il pod arrestato, lo esegue in un
   container usa e getta della stessa immagine. Un file rifiutato viene ripristinato e l'azione
   fallisce.
3. Scrive `dns.json`.
4. Attende fino a 30 secondi il socket di controllo, poi esegue `reload_keep_cache`. Se questo
   fallisce esegue `reload`, che elimina la cache. Se dopo 30 secondi il socket ancora non
   risponde, conserva i nuovi file, salta il reload e restituisce successo. Unbound li legge al
   suo avvio successivo.
5. Se il reload fallisce, entrambi i file vengono ripristinati, così lo stato salvato
   corrisponde a ciò che Unbound esegue.

`apply_if_changed` salta tutto questo quando il testo compilato non è cambiato. Un file di lock
serializza le scritture di `dns.json`, `cluster-names.json` e `local.conf`.

`configure-module` riavvia entrambe le unità, il che elimina la cache, con queste eccezioni:

- È cambiato solo `advanced.conf`: il log delle query, la ricorsione IPv6, l'inoltro su TLS.
  Allora basta un reload. Il salvataggio ripiega su un riavvio quando il reload fallisce.
- Serve comunque un riavvio quando è cambiato uno tra `ENABLED`, `LISTEN_IP`,
  `DNS_ANY_NETWORK`, `TRAEFIK_HOST`, `TRAEFIK_LETS_ENCRYPT`, `DOT_ENABLED`, `DOH_ENABLED` o
  `AUTOFILL_ENABLED`, perché cambiano gli argomenti di pubblicazione del pod o i listener.
- L'attivazione della ricorsione IPv6 richiede un pod che abbia già IPv6. Un pod avviato prima
  che il nodo ottenesse IPv6 deve essere riavviato.
- L'attivazione dell'inoltro su TLS richiede un Unbound in esecuzione che abbia caricato
  `tls-cert-bundle` all'avvio.
- La disabilitazione del modulo arresta e disabilita entrambe le unità.

Un certificato DoT rinnovato viene messo in uso dall'handler `certificate-changed`. Recupera i
file, esegue `install-tls` nel container e fa un reload. Se fallisce, riavvia
`unbound-server.service`.

## Aggiornamento

L'azione core `update-module` fa questo, nell'ordine:

1. Scarica le nuove immagini, installa il nuovo `imageroot`, ricarica le unità systemd e
   aggiorna `state/environment`.
2. Esegue gli script di `imageroot/update-module.d/` in ordine alfabetico. Uno script che
   fallisce genera un avviso nel journal, e viene eseguito il successivo. Uno script non
   eseguibile viene saltato.
3. Rimuove l'immagine `unbound-server` della versione sostituita.

`20restart` esegue `try-restart` su `unbound.service` e `unbound-server.service`. Un'istanza in
esecuzione passa alla nuova immagine, e la sua cache va persa. Un'istanza ferma resta ferma, se
è disabilitata, arrestata a mano o in errore.

Un aggiornamento non riscrive i file generati. Questi sono `network.conf`, `doh.conf`,
`advanced.conf` e le variabili `DNS_PUBLISH`, `DOT_PUBLISH` e `DOH_PUBLISH`. Una modifica del
loro template deve includere uno script in `imageroot/update-module.d/` che li riscriva, con un
numero inferiore a `20restart`. `local.conf` non richiede script, perché l'aggiornamento orario
lo compila di nuovo.

## Nomi del cluster

La compilazione automatica conserva un'istantanea del cluster in `state/cluster-names.json`.
L'istantanea contiene dati grezzi:

- I nodi, dall'azione del cluster `list-nodes`: id, nome, FQDN e `main_ip`.
- I nomi host delle route di Traefik, da `list-routes` del Traefik predefinito di ogni nodo.
  Solo `module-removed` esclude le route del modulo rimosso. Anche la route DoH di questo
  modulo è un nome del cluster.
- I realm di Active Directory e l'indirizzo di ogni Samba DC, da `get-configuration` di ogni DC
  che il cluster elenca come provider `ldap` con `schema=ad`.

`unbound_zones` risolve gli indirizzi al momento della compilazione: la sostituzione del nodo,
altrimenti il suo `main_ip`. Un nodo il cui `main_ip` è loopback o vuoto è sconosciuto, e i
suoi nomi non ricevono risposta.

L'istantanea viene ricostruita:

- Da `cluster-names.timer`, 2 minuti dopo l'avvio e poi ogni ora, con un ritardo casuale fino a
  5 minuti.
- Dagli eventi `hosts-changed` e `fqdn-changed`. Il primo esegue un secondo aggiornamento dopo
  10 secondi, perché Traefik invia l'evento prima che la sua API elenchi la nuova route.
- Da `module-removed`, che esclude le route e il DC del modulo rimosso.
- Da `service-ldap-changed` di un modulo Samba, quando un DC viene creato o cambia indirizzo.
  OpenLDAP invia lo stesso evento, che viene ignorato.
- Da `configure-module` e `set-cluster-names`.

Un aggiornamento è best effort. Se una chiamata al cluster fallisce, resta l'ultima istantanea e
l'azione prosegue. Un nodo che per un momento non ha metriche, che `list-nodes` mostra come
`127.0.0.1` senza FQDN, conserva il suo ultimo FQDN e indirizzo. Un nodo che ha lasciato il
cluster non è più elencato, quindi perde i suoi nomi. Due aggiornamenti possono essere eseguiti
in parallelo, e un'istantanea più vecchia di quella memorizzata viene scartata.

L'inoltro del realm di Active Directory segue un DC ovunque nel cluster. Resta quando la
compilazione automatica è disattivata. Non viene confrontato con gli indirizzi che pasta copia
nel pod: un DC su questo nodo a un indirizzo dell'interfaccia della route predefinita ottiene un
inoltro che va in loop. La guida per l'amministratore spiega cosa fare.

## Stato

`state/environment` contiene le impostazioni a valore singolo:

| Variabile | Significato |
| --- | --- |
| `ENABLED` | Il resolver è attivo |
| `LISTEN_IP` | Indirizzo IPv4 su cui è pubblicata la porta 53 |
| `DNS_ANY_NETWORK` | Qualsiasi rete può interrogare |
| `AUTOFILL_ENABLED` | Risponde per i nomi del cluster, attivo per impostazione predefinita |
| `TRAEFIK_HOST`, `TRAEFIK_LETS_ENCRYPT` | Nome host e richiesta del certificato |
| `DOT_ENABLED`, `DOH_ENABLED` | Interruttori DoT e DoH |
| `LOG_QUERIES`, `IPV6_RECURSION`, `FORWARD_TLS` | Interruttori avanzati |
| `DNS_PUBLISH`, `DOT_PUBLISH`, `DOH_PUBLISH` | Argomenti di pubblicazione di Podman, calcolati |
| `DNS_FW_ADDRESS` | L'indirizzo per cui sono state applicate le regole del firewall |

Il core imposta anche `TCP_PORT`, la porta locale della route DoH, e `UNBOUND_SERVER_IMAGE`,
l'immagine eseguita dalle unità.

`state/dns.json` contiene le liste, con `"version": 1`: `domains`, `records`, `forwards`,
`cluster_exclusions`, `node_overrides` e `forward_tls_servers`. Una versione sconosciuta fa
fallire le azioni invece di sovrascrivere il file. Una futura modifica dello schema va in
`imageroot/update-module.d/`, mai nel ripristino.

`state/cluster-names.json` contiene l'istantanea del cluster descritta sopra.

Il backup conserva `state/dns.json`, elencato in `imageroot/etc/state-include.conf`, e i valori
di `state/environment` letti dal ripristino. Non conserva:

- `cluster-names.json`. Il ripristino esegue `configure-module`, che lo ricostruisce.
- Il volume `unbound`. Il trust anchor ritorna dall'immagine.
- I certificati in `state/tls-certs`, e i file generati di `state/unbound.d`.

Ripristino e clonazione eseguono `configure-module` con ogni campo tranne `forward_tls_servers`,
che ritorna in `dns.json`, e con `lets_encrypt`, `dot_enabled` e `doh_enabled` impostati a
`false`, perché durante un ripristino non deve avvenire alcuna richiesta di certificato. DoT e
DoH ritornano disattivati, e il nome host resta. Se `LISTEN_IP` non è sul nodo di destinazione,
o lì la porta 53 è occupata, il modulo ritorna con `enabled` a false e tutti i dati conservati.
La UI mostra il banner "Indirizzo di ascolto non disponibile" solo quando l'indirizzo manca sul
nodo. Una porta 53 occupata non produce alcun banner. Il flag IPv6 e la lista dell'inoltro su
TLS vengono conservati anche su un nodo senza IPv6, e le righe di upstream errate vengono
saltate con un avviso, quindi un ripristino non fallisce mai per questi.

## Firewall

`bin/apply-dns-firewall` gestisce le rich rule del modulo nella zona predefinita. Ogni regola
indica come destinazione l'indirizzo di ascolto, quindi le regole di ns8-pihole sullo stesso
nodo non vengono toccate.

- Modalità privata: 53/tcp e 53/udp, più 853/tcp con DoT, da `10.0.0.0/8`, `172.16.0.0/12`,
  `192.168.0.0/16` e `100.64.0.0/10`. Un indirizzo di ascolto IPv6 userebbe `fc00::/7` e
  `fe80::/10`, ma per ora l'indirizzo di ascolto è solo IPv4.
- "Qualsiasi rete": le stesse porte da qualsiasi origine.

L'helper aggiunge le nuove regole prima di rimuovere le vecchie, così la LAN conserva la porta
53 durante un passaggio. `DNS_FW_ADDRESS` ricorda l'indirizzo dell'ultima esecuzione, e una
rimozione fallita viene ritentata. L'helper riceve l'indirizzo come parametro, senza presumere
che sia IPv4. La disabilitazione del modulo e `destroy-module` rimuovono tutte le regole.

La route DoH segue la stessa politica. Traefik riceve `ip_allowlist` con tutte le origini
private, IPv6 incluse, o una lista vuota con "qualsiasi rete".

## Autorizzazioni

`org.nethserver.authorizations` è `node:fwadm cluster:reader traefik@any:fulladm samba@any:reader`.

- `node:fwadm`: le regole del firewall.
- `cluster:reader`: `list-nodes`, per FQDN e indirizzo dei nodi.
- `samba@any:reader`: `get-configuration` dei Samba DC, per il realm e il suo indirizzo.
- `traefik@any:fulladm`: `set-certificate`, `set-route`, `get-route`, `delete-route` del Traefik
  di questo nodo, e `list-routes` sul Traefik di ogni nodo.

L'ultima è ampia di proposito. Il core mantiene un solo ruolo per agent, quindi la coppia
`traefik@any:reader` e `traefik@node:fulladm` non è affidabile: poteva prevalere l'una o l'altra
label, e `set-certificate` otteneva un 403. Il costo è l'amministrazione di route e certificati
su ogni Traefik.

## Azioni ed eventi

| Azione | Ruolo |
| --- | --- |
| `configure-module` | Impostazioni. Passaggi: `05validate`, `07certificate`, `08route`, `10configure`, `12cluster_names`, `15local_names`, `20firewall`, `80start_services` |
| `get-configuration` | Impostazioni, indirizzi del nodo con lo stato delle porte 53 e 853 |
| `get-local-names`, `set-local-names` | Domini e record, l'intera lista ogni volta |
| `get-forwards`, `set-forwards` | Inoltri, l'intera lista ogni volta |
| `get-cluster-names`, `set-cluster-names` | Righe del cluster, esclusioni, sostituzioni dei nodi, interruttore di compilazione automatica |
| `get-health` | Salute del container, DNSSEC, porta 53 in uscita, upstream TLS, certificato |
| `get-statistics` | Contatori di `unbound-control stats_noreset` |
| `lookup`, `flush-cache` | Pagina Strumenti |
| `restore-module`, `clone-module` | Vedere [Stato](#stato) |

Eventi: `hosts-changed`, `fqdn-changed`, `module-removed`, `service-ldap-changed` aggiornano i
nomi del cluster.
`certificate-changed` ricarica il certificato DoT.

Il primo rilascio non ha migrazioni: `dns.json` parte dalla versione 1.

## Test

- `unit-tests/` contiene i test pytest di `imageroot/pypkg`, anzitutto del compilatore, e di
  `unbound/unbound.conf`. `AGENTS.md` fornisce il comando.
- `tests/` contiene la suite Robot Framework, divisa per area, eseguita su un nodo
  dall'infrastruttura di test di NS8.
  La CI la esegue in due scenari: `install` installa l'immagine sotto test, e `update` installa
  l'ultimo rilascio, poi lo aggiorna a quell'immagine.
