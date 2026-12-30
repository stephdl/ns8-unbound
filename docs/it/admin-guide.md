# Guida per l'amministratore

[English](../admin-guide.md) · [Français](../fr/admin-guide.md) · [Español](../es/admin-guide.md) · **Italiano** · [Deutsch](../de/admin-guide.md)

Questa guida è per l'amministratore NS8 che gestisce il modulo. La configurazione dei
dispositivi è nella [guida per i client](client-guide.md). Il funzionamento interno del modulo è
descritto in [architettura](architecture.md).

Gli esempi usano l'istanza `unbound1`, il dominio `example.org` e gli indirizzi di
documentazione `192.0.2.0/24`, `198.51.100.0/24` e `203.0.113.0/24`. Sostituirli con i propri.

## Cosa fa il modulo

ns8-unbound è un resolver DNS ricorsivo privato con validazione DNSSEC e senza blocco della
pubblicità. Risponde anche per i nomi dichiarati, inoltra alcuni domini ad altri server DNS e
inserisce da sé i nomi del cluster. DNS over TLS (DoT) e DNS over HTTPS (DoH) sono facoltativi.

Il menu ha sei pagine: Stato, Nomi locali, Inoltro, Strumenti, Impostazioni e Informazioni.

## Prima di installare

Il modulo pubblica la porta 53, TCP e UDP, su un indirizzo del nodo. La porta 53 di
quell'indirizzo deve essere libera. Altri server DNS del nodo possono occuparla, vedere
[Conflitti di porta](#conflitti-di-porta).

Su un nodo può funzionare una sola istanza.

Ogni dispositivo interroga il resolver a questo indirizzo. Assegnare al nodo un indirizzo fisso,
o una prenotazione DHCP sul router.

## Installazione

```sh
add-module ghcr.io/stephdl/unbound:latest 1
```

L'output del comando restituisce il nome dell'istanza, per esempio `unbound1`.

Il modulo viene installato disabilitato. Nessun servizio si avvia, e nulla di nuovo occupa la
porta 53. Attivarlo nelle Impostazioni.

## Impostazioni

Compilare la pagina Impostazioni, oppure eseguire `configure-module`:

```sh
api-cli run module/unbound1/configure-module --data - <<EOF
{
  "enabled": true,
  "listen_ip": "192.0.2.10",
  "dns_any_network": false
}
EOF
```

`enabled`, `listen_ip` e `dns_any_network` sono obbligatori. Gli altri campi sono facoltativi.
Un campo omesso conserva il valore salvato.

- `enabled`: **Abilita il resolver DNS**. Se disattivato, arresta il pod e rimuove le regole del
  firewall.
- `listen_ip`: **Indirizzo di ascolto**. Un indirizzo IPv4 del nodo. È vuoto solo quando
  `enabled` è false.
- `dns_any_network`: **Rispondi alle query da qualsiasi rete**.
- `autofill_enabled`: risponde per i nomi del cluster, vedere
  [Compilazione automatica](#compilazione-automatica-dal-cluster).
- `host`, `lets_encrypt`, `dot_enabled`, `doh_enabled`: vedere
  [DoT e DoH](#dns-over-tls-e-dns-over-https).
- `log_queries`: vedere [Log delle query](#log-delle-query).
- `ipv6_recursion`: vedere [Ricorsione IPv6](#ricorsione-ipv6).
- `forward_tls`, `forward_tls_servers`: vedere [Inoltro su TLS](#inoltro-su-tls).

Ogni indirizzo del nodo nell'elenco **Indirizzo di ascolto** mostra lo stato della porta 53:
"porta 53 libera", "porta 53 in uso" o "porta 53 usata da questa istanza".

Su un nodo con un indirizzo pubblico, per esempio un server cloud, l'elenco mostra anche gli
indirizzi dell'interfaccia pubblica. Scegliere l'indirizzo della rete privata quando i client si
trovano su di essa. Scegliere l'indirizzo pubblico solo per servire DoT a dispositivi su
Internet. La porta 53 resta chiusa alle origini pubbliche finché **Rispondi alle query da
qualsiasi rete** è disattivato. Una query inviata dal nodo stesso a un indirizzo
dell'interfaccia della route predefinita non riceve risposta, perché pasta copia quegli
indirizzi nel pod.

Un salvataggio riavvia il pod, il che svuota la cache, tranne quando sono cambiate solo le
impostazioni avanzate. Vedere [architettura](architecture.md#applicazione-a-caldo). L'interruttore della
scheda Nodi del cluster usa invece `set-cluster-names`, quindi conserva la cache.

### Errori

| Codice | Significato |
| --- | --- |
| `listen_ip_unknown` | L'indirizzo non è un indirizzo IPv4 di questo nodo |
| `port_53_in_use` | Un altro programma occupa la porta 53 su questo indirizzo |
| `port_853_in_use` | Un altro programma occupa la porta 853 su questo indirizzo, con DoT |
| `dot_requires_lets_encrypt` | DoT richiede un nome host e Let's Encrypt |
| `doh_requires_lets_encrypt` | DoH richiede un nome host e Let's Encrypt |
| `invalid_host` | Il nome host è vuoto con Let's Encrypt attivo, o non è un nome host con almeno un punto |
| `lets_encrypt_failed` | Traefik non è riuscito a richiedere il certificato |
| `domain_already_used_in_traefik` | Un'altra route di Traefik serve già questo nome host |
| `doh_route_failed` | Traefik non è riuscito a creare la route DoH |
| `ipv6_unavailable` | La ricorsione IPv6 è attiva, e il nodo non ha un IPv6 utilizzabile |

Gli errori dell'inoltro su TLS sono in [quella sezione](#inoltro-su-tls).

### Disabilitato dopo un ripristino

Un ripristino o un clone su un nodo che non ha l'indirizzo salvato, o dove la porta 53 è
occupata, risulta disabilitato. Tutti i dati vengono conservati. Quando l'indirizzo salvato
manca sul nodo, la pagina Impostazioni mostra il banner **Indirizzo di ascolto non
disponibile**. Quando la porta 53 è occupata, non compare alcun banner: il resolver è solo
spento. In entrambi i casi, scegliere un indirizzo libero e abilitare di nuovo il resolver.

## Conflitti di porta

La pagina Impostazioni e `configure-module` verificano la porta con un vero `bind()`
sull'indirizzo. Una porta occupata produce **La porta 53 è già in uso su questo indirizzo**,
codice `port_53_in_use`.

L'indirizzo di ascolto è un indirizzo globale del nodo. Lo stub di loopback di
`systemd-resolved` su `127.0.0.53` non entra mai in conflitto con esso.

| Modulo sullo stesso nodo | Come occupa la porta 53 | Può funzionare accanto a ns8-unbound? |
| --- | --- | --- |
| ns8-pihole | Tutti gli indirizzi del nodo | No, qualunque indirizzo usi ns8-unbound |
| ns8-adguard-home | Gli indirizzi scelti, o tutti | Sì su un altro indirizzo, se AdGuard Home non è in ascolto su tutti |
| Samba DC | Il proprio indirizzo dedicato | Sì su un altro indirizzo. Vedere [Active Directory](#active-directory) |
| ns8-dnsmasq con DNS attivo | Ogni indirizzo della sua interfaccia di rete | Solo su un indirizzo di un'altra interfaccia |

ns8-pihole con DoT attivo occupa anche `0.0.0.0:853`. Blocca il DoT di ns8-unbound sull'intero
nodo.

Per liberare una porta, disattivare l'altro servizio DNS, o spostarlo su un altro indirizzo.

## Reti consentite

Per impostazione predefinita solo le reti private possono interrogare il resolver:

- `10.0.0.0/8`
- `172.16.0.0/12`
- `192.168.0.0/16`
- `100.64.0.0/10`

Il modulo apre la porta 53 nel firewall solo per queste origini. Scrive anche le corrispondenti
righe `access-control` in Unbound. La route DoH di Traefik e le righe `access-control` accettano
anche gli intervalli IPv6 privati `fc00::/7` e `fe80::/10`. Le porte 53 e 853 sono su un
indirizzo IPv4, quindi si raggiungono solo tramite IPv4. Sono consentiti anche i client sul nodo
stesso, come un Samba DC o `dig`.

Attivare **Rispondi alle query da qualsiasi rete** per accettare ogni origine. La pagina mostra
allora l'avviso **Resolver aperto**:

> Qualsiasi host che raggiunge questo indirizzo può usare il resolver. Le query sono limitate
> per client, ma è consigliato limitare l'accesso con un firewall esterno per evitare abusi.

In questa modalità Unbound limita ogni indirizzo client a 1000 query al secondo
(`ip-ratelimit`). Il limite è disattivato in modalità privata. Un resolver aperto a Internet può
essere usato in attacchi di amplificazione DNS, quindi non attivare questa opzione se non
necessario, e anteporre un firewall.

La porta 853 (DoT) e la route DoH seguono la stessa impostazione. I dispositivi al di fuori delle
reti private possono usarle solo quando questa opzione è attiva. Tutti i client DoH raggiungono
Unbound dallo stesso indirizzo, quindi condividono un unico limite di frequenza.

## Nomi locali

La pagina Nomi locali ha due schede: Record e Nodi del cluster. Le modifiche si applicano
subito, senza riavvio, e la cache viene conservata. Se il resolver è spento, i nomi vengono
salvati e rispondono quando viene abilitato. Entrambe le schede hanno una casella di ricerca che
filtra la tabella sul testo mostrato, indirizzi inclusi.

### Record

Un record ha un nome, un tipo e un valore:

- `A`: un indirizzo IPv4.
- `AAAA`: un indirizzo IPv6.
- `CNAME`: un alias verso un altro nome.

Esempio: il nome `nas.home.arpa` con l'indirizzo `192.0.2.20`.

Un record non richiede un dominio. Un nome risponde da solo, e gli altri nomi del suo dominio
padre continuano ad arrivare da Internet, a meno che un dominio impostato da riga di comando non
lo copra (vedere Domini più sotto).

**Rispondi alle ricerche inverse (PTR)** aggiunge un record inverso per un record `A` o `AAAA`,
così una ricerca dell'indirizzo restituisce il nome. Un alias non ha ricerca inversa.

**Rispondi anche per tutti i sotto-domini** rende jolly un record `A` o `AAAA`. Per il nome
`apps.home.arpa`, il nome stesso e ogni nome sotto di esso rispondono con l'indirizzo. Non ha
PTR, perché un indirizzo può servire molti nomi. Un alias non può essere un jolly.

Un nome con un proprio record sotto un jolly risponde con il proprio record. La pagina lo
contrassegna con **Eccezione, verrà creata una zona dedicata**. Un nome inoltrato sotto un jolly
va al proprio inoltro.

Regole per le righe:

- Un alias è l'unico record del suo nome (`cname_not_alone`).
- Gli alias non possono puntare l'uno all'altro (`cname_loop`).
- Un alias verso un nome in un dominio chiuso richiede un record per quella destinazione
  (`cname_target_unknown`).
- Un alias che punta fuori da questo server nasconde i nomi sotto di esso
  (`name_below_cname_alias`).
- Un nome non può essere sia un dominio impostato da riga di comando sia un record che risponde
  per tutti i sotto-domini (`wildcard_is_domain`).
- Lo stesso record due volte (`duplicate_record`) o due jolly sullo stesso nome
  (`duplicate_wildcard`) vengono rifiutati.
- Un nome inoltrato non può essere un alias o un jolly (`cname_is_forwarded`,
  `wildcard_is_forwarded`). Eliminare prima il suo inoltro.

I nomi vengono controllati: lettere, cifre e trattini, separati da punti (`invalid_name`). Gli
altri controlli della pagina:

- Un tipo diverso da `A`, `AAAA` o `CNAME` (`invalid_type`).
- Un valore che non è un indirizzo IPv4 per `A` (`invalid_ipv4`), o non è un indirizzo IPv6 per
  `AAAA` (`invalid_ipv6`). Un indirizzo IPv6 con uno scope `%` viene rifiutato.
- Una destinazione di alias che non è un nome valido (`invalid_cname_target`).
- Un alias con **Rispondi anche per tutti i sotto-domini** (`subdomains_on_cname`).

### Riga di comando

`set-local-names` riceve ogni volta l'intera lista, e `get-local-names` la restituisce:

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

#### Domini

Un dominio stabilisce cosa succede ai nomi non aggiunti. Un record non ne richiede, e la maggior
parte delle installazioni non ne ha. La pagina non mostra i domini. Li conserva quando si
aggiunge, modifica o elimina un record. Scegliere una modalità:

- **closed**: esistono solo i record aggiunti. Gli altri nomi del dominio non esistono e
  rispondono NXDOMAIN, non vengono mai cercati su Internet.
- **open**: i record propri rispondono per primi. Gli altri nomi del dominio vengono cercati su
  Internet. I record semplici senza dominio fanno lo stesso e sono il metodo preferito.
- **wildcard**: ogni nome del dominio risponde con un indirizzo IPv4, e un indirizzo IPv6
  facoltativo (`address` e `address6`). Senza l'indirizzo IPv6, una ricerca IPv6 restituisce una
  risposta vuota. Un record con **Rispondi anche per tutti i sotto-domini** fa lo stesso ed è il
  metodo preferito.

Unbound risponde già NXDOMAIN per i nomi di `home.arpa` privi di record, quindi `home.arpa` non
richiede un dominio chiuso. Per un altro dominio, usare un sotto-dominio di un dominio di
proprietà, come `lan.example.org`. Vengono rifiutati:

- `.local`, riservato a mDNS (`local_domain_refused`).
- I domini inversi come `168.192.in-addr.arpa` (`reverse_domain_refused`). Le ricerche inverse
  vengono create dai record.
- Un dominio che è anche inoltrato (`domain_is_forwarded`). Eliminare prima il suo inoltro.
- Un dominio elencato due volte (`duplicate_domain`).

Per elencare i domini, eseguire `get-local-names`. Restituisce `domains` e `records`:

```sh
api-cli run module/unbound1/get-local-names --data '{}'
```

Per rimuovere un dominio, inviare di nuovo entrambe le liste complete senza di esso.
`set-local-names` sostituisce entrambe le liste, quindi copiare anche i record dall'output,
altrimenti vengono cancellati. La rimozione di un dominio conserva i suoi record. I nomi senza
record seguono allora un dominio padre, un record jolly o un alias, se ce n'è uno. Altrimenti
vengono cercati su Internet.

## Inoltro

L'inoltro invia le domande su un dominio ai server DNS indicati, invece di cercare su Internet.
Usarlo per i nomi che esistono solo nella propria rete: un dominio Active Directory, i nomi
assegnati dal DHCP del router, le ricerche inverse della LAN, una sede remota tramite VPN.
Tutti gli altri nomi vengono ancora risolti dal modulo. Una casella di ricerca filtra l'elenco
degli inoltri.

Un inoltro ha un dominio e una lista di server. Un server è `IP` o `IP#port`, per esempio
`198.51.100.10` o `198.51.100.11#5300`. Un inoltro ha da 1 a 8 server. Nella pagina, separarli
con virgole o spazi. Da riga di comando, `set-forwards` riceve un array JSON.

Il modulo imposta per il dominio le eccezioni DNSSEC e degli indirizzi privati, così le risposte
private e le zone non firmate funzionano. Le domande di un dominio inoltrato non vengono
validate con DNSSEC.

I server vengono rifiutati quando sono:

- IPv6 (`ipv6_server_refused`). Per ora i server di inoltro sono solo IPv4.
- Loopback o `0.0.0.0` (`loopback_server_refused`).
- Errati nella forma (`invalid_server`) o con una porta errata (`invalid_port`).
- Un indirizzo che riporta al modulo (`own_address_refused`): ogni indirizzo dell'interfaccia di
  rete della route predefinita del nodo, e l'indirizzo di ascolto sulla porta 53. Pasta copia
  quegli indirizzi nel pod, quindi la query non uscirebbe mai dal modulo. Per inoltrare a un
  server DNS su questo nodo, usare un indirizzo su un'altra interfaccia.

Un dominio non può essere inoltrato quando è un dominio locale, un alias o un jolly di Nomi
locali (`forward_is_local_domain`, `forward_is_cname_alias`, `forward_is_wildcard`), o quando è
già inoltrato (`duplicate_forward`).

### Zone inverse

Per inoltrare le ricerche inverse di una LAN, digitare la sua rete in **Rete**, per esempio
`192.0.2.0/24`. La pagina compila **Dominio** con la zona inversa, `2.0.192.in-addr.arpa`.
Funzionano in questo modo solo le reti `/8`, `/16` e `/24`.

### Active Directory

Un domain controller Samba del cluster aggiunge da sé un inoltro per il proprio realm. Compare
nell'elenco con l'etichetta **Active Directory**. Viene aggiunto entro un minuto dalla creazione
del DC, e segue i cambi del suo indirizzo (evento `service-ldap-changed`). Segue un DC ovunque
nel cluster, e resta quando la compilazione automatica è disattivata, così gli accessi
continuano a funzionare. Un inoltro aggiunto per lo stesso dominio lo sostituisce, e la riga
automatica mostra **Sostituito da un inoltro manuale**. Anche un dominio locale, un alias o un
jolly di Nomi locali sullo stesso nome lo sostituisce.

L'inoltro automatico non viene confrontato con gli indirizzi di questo nodo. Se il DC è in
esecuzione su questo nodo, a un indirizzo dell'interfaccia di rete della route predefinita del
nodo, l'inoltro va in loop: pasta copia quell'indirizzo nel pod, quindi la query non esce mai
dal modulo e il realm non si risolve. Mettere il DC, o l'indirizzo di ascolto del modulo, su
un'altra interfaccia. Oppure aggiungere per il realm un inoltro manuale verso un indirizzo che
il pod può raggiungere. L'inoltro manuale sostituisce quello automatico. Questo non può accadere
quando quell'interfaccia ha un indirizzo pubblico: ns8-samba non lo propone per il DC.

La configurazione consigliata è lasciare che il Samba DC inoltri le sue altre domande a
ns8-unbound.

1. Assegnare a ns8-unbound un indirizzo di ascolto diverso dall'indirizzo del DC.
2. Impostare quell'indirizzo come DNS forwarder del Samba DC.
3. Mantenere i client del dominio sul DC come loro server DNS.

Il domain controller risponde per i nomi AD. Tutto il resto va a ns8-unbound, con validazione
DNSSEC. Il DC è un client sul nodo o sulla LAN, ed entrambi sono consentiti in modalità
privata.

### Riga di comando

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

## Compilazione automatica dal cluster

Nella scheda Nodi del cluster di Nomi locali, l'interruttore **Compila i nomi dal cluster**
risponde per:

- Il nome host di ogni route di Traefik del cluster, con l'indirizzo del nodo che la serve.
- L'FQDN di ogni nodo, con l'indirizzo del nodo.
- Il nome host DoH di questo modulo, quando DoH è attivo.

La modifica si applica subito e conserva la cache. Dopo l'installazione l'interruttore è attivo.
Quando è disattivato, i nomi del cluster non ricevono risposta, ma l'inoltro Active Directory
resta.

L'indirizzo di ogni nodo viene dal cluster. La tabella mostra l'**Indirizzo del cluster**, una
**Sostituzione** e l'**Indirizzo in uso**. Un nodo senza un indirizzo utilizzabile, per esempio
a `127.0.0.1`, è mostrato come sconosciuto, e i suoi nomi non ricevono risposta. Impostare una
sostituzione con l'indirizzo IPv4 del nodo nella LAN quando l'indirizzo del cluster è errato o
sconosciuto. Una sostituzione viene rifiutata quando non è un indirizzo IPv4 (`invalid_ipv4`),
quando è loopback o `0.0.0.0` (`loopback_address_refused`), quando il nodo non esiste
(`invalid_node_id`) o quando il nodo ne ha già una (`duplicate_override`).

La scheda Record elenca anche i nomi del cluster. Filtrarli con **Origine**: Manuale o Cluster.
Per un nome del cluster è possibile:

- Usare **Escludi**, così il nome non riceve risposta. **Includi** lo ripristina.
- Aggiungere un record manuale per lo stesso nome. Il record manuale prevale, e la riga del
  cluster mostra **Sostituito da un record manuale**.

I nomi vengono aggiornati circa ogni ora, e subito quando cambia una route, un FQDN, un Samba DC
o un modulo. Se il cluster non risponde, restano gli ultimi nomi. Un nodo che ha lasciato il
cluster perde i suoi nomi.

## DNS over TLS e DNS over HTTPS

Entrambi richiedono un nome host e un certificato Let's Encrypt. Nelle Impostazioni, compilare:

- **Nome host**: un nome pubblico per questo server, per esempio `dns.example.org`. La porta 80
  deve raggiungere Traefik di questo nodo per la richiesta del certificato. Per DoH, il nome
  deve risolvere verso Traefik di questo nodo. Per DoT, il nome deve raggiungere l'indirizzo di
  ascolto sulla porta 853, direttamente o tramite un inoltro NAT. DoT è pubblicato solo
  sull'indirizzo di ascolto. Con un indirizzo di ascolto LAN e un nome pubblico, i dispositivi
  fuori dalla LAN non riescono a collegarsi, a meno che il router non inoltri la porta 853 verso
  di esso.
- **Richiedi certificato Let's Encrypt**: attivo.

Attivare poi uno o entrambi:

- **DNS over TLS (porta 853)**: Unbound serve DoT sull'indirizzo di ascolto, porta 853.
- **DNS over HTTPS**: Traefik serve `https://dns.example.org/dns-query` sulla porta 443 e lo
  invia a Unbound. Nessun altro modulo deve già instradare questo nome host
  (`domain_already_used_in_traefik`).

Entrambi seguono **Rispondi alle query da qualsiasi rete**. In modalità privata li raggiungono
solo le origini private. Con DoH, tutti i client condividono il limite di frequenza di
"qualsiasi rete", vedere [Reti consentite](#reti-consentite).

Un cambio del nome host richiede a Traefik un nuovo certificato. Un rinnovo mette in uso il
nuovo certificato con un reload, senza riavvio. Se si disattiva Let's Encrypt, DoT e DoH si
disattivano con esso. La pagina avvisa prima del salvataggio.

La pagina Stato mostra il nome host DoT, l'URL DoH con un pulsante di copia e una riga
**Certificato**. Indica se il certificato servito è un certificato Let's Encrypt valido, chi lo
ha emesso e quando scade. Controlla il certificato servito da DoT, o da DoH quando DoT è
disattivato. Un certificato che scade in meno di 14 giorni viene segnalato.

Dopo un ripristino o un clone, Let's Encrypt, DoT e DoH sono disattivati. Il nome host resta.
Riattivare prima **Richiedi certificato Let's Encrypt**, poi DoT e DoH. Attivare DoT o DoH da
soli fallisce con `dot_requires_lets_encrypt` o `doh_requires_lets_encrypt`.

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

## Inoltro su TLS

Alcune reti bloccano la porta 53 in uscita. Con **Inoltro su TLS** il modulo invia ogni nome che
non è locale, del cluster o inoltrato ai server scelti, su TLS sulla porta 853.

Attivarlo nelle Impostazioni, sotto Avanzate, e aggiungere i **Server upstream TLS**. Scrivere
ciascuno come `IPv4#name`, per esempio `203.0.113.53#dns.example.net`. Qui `#name` è il nome
TLS del server, che Unbound verifica sul suo certificato. Non è una porta come in Inoltro. La
porta è sempre 853. Non esiste un elenco predefinito.

I certificati vengono controllati con il bundle CA dell'immagine unbound-server. Unbound
verifica l'upstream quando si collega, non al salvataggio.

È un interruttore manuale. Non c'è alcun ripiego automatico sulla porta 53 quando tutti gli
upstream falliscono, perché un ripiego silenzioso farebbe trapelare le query che questa
modalità protegge. La pagina Stato mostra una riga per upstream, **Upstream TLS** con
**Raggiungibile, certificato valido**, **Non raggiungibile** o **Certificato non valido**, e un
riepilogo dello stato di salute indica quando passare all'altra modalità.

Regole:

- `forward_tls_servers_required`: aggiungere almeno un upstream, o disattivare la modalità.
- `tls_name_required`: aggiungere il nome TLS dopo `#`.
- `invalid_tls_name`: usare il nome host del certificato, non una porta.
- `invalid_server`: usare un indirizzo IPv4 seguito da `#name`.
- `ipv6_server_refused` e `loopback_server_refused`: come per gli inoltri.
- `own_address_refused`: l'indirizzo riporta a questo server. L'indirizzo di ascolto viene
  rifiutato su qualsiasi porta, perché la porta 853 può essere il DoT di questo modulo. Un
  indirizzo su un'altra interfaccia del nodo, come un indirizzo VPN, è accettato.
- `duplicate_server`: il server è già nella lista.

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

## Strumenti

La pagina Strumenti funziona solo mentre il resolver è in esecuzione.

**Cerca un nome** chiede a questo server un nome e un tipo (`A`, `AAAA`, `CNAME`, `MX`, `NS`,
`PTR`, `SOA`, `SRV`, `TXT`, `CAA`), come farebbe un dispositivo della rete. La risposta può
arrivare dalla cache. Il risultato mostra:

- La risposta, e i record di risposta con il loro TTL.
- Lo stato DNSSEC: **Sicuro** (firmato e validato), **Non sicuro** (non firmato), **Non valido**
  (la verifica della firma è fallita, i dispositivi non ricevono risposta) o **Sconosciuto**.
- L'origine: Nomi locali, Cluster, Inoltro o Internet (ricorsione). È una stima basata sulle
  impostazioni salvate. Con l'inoltro su TLS attivo, Internet (ricorsione) indica gli upstream
  TLS.
- Il tempo di risposta.

**Svuota la cache** elimina un nome dalla cache, così la query successiva lo richiede di nuovo.
**Svuota tutto** elimina le risposte in cache non ancora scadute. Unbound resta in esecuzione e
le statistiche vengono mantenute.

Quando non arriva una risposta fresca, Unbound serve l'ultima nota, fino a un giorno dopo la sua
scadenza. Evitare quindi **Svuota tutto** durante un'interruzione. Una risposta vecchia può
anche nascondere un dominio con DNSSEC non funzionante: svuotare il suo nome per vedere
l'errore.

Entrambi gli strumenti falliscono con `server_not_running` quando il resolver è spento. Da riga
di comando:

```sh
api-cli run module/unbound1/lookup --data '{"name": "www.iana.org", "type": "A"}'
api-cli run module/unbound1/flush-cache --data '{"name": "example.com"}'
api-cli run module/unbound1/flush-cache --data '{"all": true}'
```

La pagina Stato mostra le statistiche dall'ultimo ricaricamento: query, percentuale di hit della
cache e query limitate.

## Log delle query

**Log delle query** è nelle Impostazioni, sotto Avanzate. È disattivato per impostazione
predefinita. Attivarlo solo per diagnosticare un client.

Nota sulla privacy, come la mostra la pagina:

> Ogni query viene scritta nel log del cluster con l'indirizzo del client e il nome richiesto.
> Chiunque possa leggere i log del cluster può vederle. Attivalo solo per la diagnosi dei
> problemi.

Il log va nel journal del nodo e nel log del cluster con la conservazione del cluster. Nulla
viene memorizzato nel container, e il modulo non ha un visualizzatore di log.

Gli errori vengono sempre registrati, anche con il log delle query disattivato. Quando un nome
non riceve risposta, il motivo compare nel journal, per esempio una firma DNSSEC non valida:

```sh
journalctl -t unbound-server | grep -E 'SERVFAIL|validation failure' | grep example.org
```

## Ricorsione IPv6

**Ricorsione IPv6** permette al resolver di raggiungere i server DNS upstream tramite IPv6. I
client si connettono comunque in IPv4, perché l'indirizzo di ascolto è solo IPv4. È
disattivata per impostazione predefinita.

Il salvataggio viene rifiutato con `ipv6_unavailable` quando il nodo non ha un indirizzo IPv6
globale o una route IPv6 predefinita. Se l'impostazione era già attiva, per esempio dopo un
ripristino su un nodo senza IPv6, viene conservata, mostrata disabilitata e non applicata.

## Backup e ripristino

Il modulo è incluso nel backup di NS8. Il backup conserva le impostazioni, i domini, i record,
gli inoltri, le esclusioni, le sostituzioni dei nodi e gli upstream TLS. Non conserva i nomi del
cluster, che vengono ricostruiti, il trust anchor, che viene ricreato dall'immagine, e i
certificati.

Dopo un ripristino o un clone:

- Let's Encrypt, DoT e DoH sono disattivati. Riattivare prima Let's Encrypt, poi DoT e DoH.
- Se l'indirizzo di ascolto salvato non è sul nuovo nodo, o lì la porta 53 è occupata, il modulo
  resta disabilitato finché non si sceglie un indirizzo.
- I nomi del cluster tornano dopo il primo aggiornamento.

## Aggiornamento

```sh
update-module ghcr.io/stephdl/unbound:latest unbound1 --force
```

`--force` scarica di nuovo l'immagine. Senza di esso, un'istanza installata da `latest` non
viene aggiornata.

Un aggiornamento riavvia il resolver. Il DNS si interrompe per breve tempo, e la cache viene
svuotata. Le impostazioni e i nomi locali vengono conservati.

Un'istanza che era ferma prima dell'aggiornamento resta ferma:

- Se è disabilitata, abilitarla nelle Impostazioni quando serve.
- Se era in errore o arrestata a mano, correggere la causa, poi salvare nelle Impostazioni.

## Pagina Stato

La pagina Stato mostra lo stato del modulo, l'indirizzo di ascolto con un pulsante di copia, lo
stato di salute e le statistiche.

- **Salute** mostra **Tutto a posto** o il numero di problemi. Controlla i container,
  **Validazione DNSSEC**, **DNS in uscita (porta 53)**, la data di **Trust anchor aggiornato** e
  il certificato. **Internet bloccato** significa che nessun root server risponde sulla
  porta 53. **Errore DNSSEC** significa che la validazione di un nome firmato è fallita.
- Con l'inoltro su TLS attivo, il controllo della porta 53 in uscita è sostituito da una riga
  per upstream TLS.
- **Configura i tuoi dispositivi** fornisce l'indirizzo da inserire nel server DHCP, vedere la
  [guida per i client](client-guide.md).

## Disinstallazione

```sh
remove-module --no-preserve unbound1
```

Il comando rimuove le regole del firewall, la route DoH e, quando nessun'altra route usa il nome, la
richiesta Let's Encrypt.
