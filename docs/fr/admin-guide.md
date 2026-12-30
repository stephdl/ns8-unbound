# Guide de l'administrateur

[English](../admin-guide.md) · **Français** · [Español](../es/admin-guide.md) · [Italiano](../it/admin-guide.md) · [Deutsch](../de/admin-guide.md)

Ce guide s'adresse à l'administrateur NS8 qui exploite le module. La configuration des appareils
est décrite dans le [guide des clients](client-guide.md). Le fonctionnement interne du module est
décrit dans [architecture](architecture.md).

Les exemples utilisent l'instance `unbound1`, le domaine `example.org` et les adresses de
documentation `192.0.2.0/24`, `198.51.100.0/24` et `203.0.113.0/24`. Remplacez-les par les
vôtres.

## Ce que fait le module

ns8-unbound est un résolveur DNS récursif privé avec validation DNSSEC et sans blocage de la
publicité. Il répond aussi pour les noms que vous déclarez, redirige certains domaines vers
d'autres serveurs DNS, et ajoute lui-même les noms du cluster. Le DNS over TLS (DoT) et le DNS
over HTTPS (DoH) sont facultatifs.

Le menu comporte six pages : État, Noms locaux, Redirection, Outils, Paramètres et À propos.

## Avant d'installer

Le module publie le port 53, TCP et UDP, sur une adresse du nœud. Le port 53 doit être libre sur
cette adresse. D'autres serveurs DNS du nœud peuvent l'occuper, voir
[Conflits de port](#conflits-de-port).

Une seule instance peut fonctionner sur un nœud.

Chaque appareil interroge le résolveur à cette adresse. Donnez au nœud une adresse fixe, ou une
réservation DHCP sur votre routeur.

## Installation

```sh
add-module ghcr.io/stephdl/unbound:latest 1
```

La commande renvoie le nom de l'instance, par exemple `unbound1`.

Le module est installé désactivé. Aucun service ne démarre, et rien de nouveau n'occupe le
port 53. Activez-le dans les Paramètres.

## Paramètres

Remplissez la page Paramètres, ou exécutez `configure-module` :

```sh
api-cli run module/unbound1/configure-module --data - <<EOF
{
  "enabled": true,
  "listen_ip": "192.0.2.10",
  "dns_any_network": false
}
EOF
```

`enabled`, `listen_ip` et `dns_any_network` sont obligatoires. Les autres champs sont facultatifs.
Un champ omis conserve sa valeur enregistrée.

- `enabled` : **Activer le résolveur DNS**. Désactivé, ce choix arrête le pod et supprime les
  règles de pare-feu.
- `listen_ip` : **Adresse d'écoute**. Une adresse IPv4 du nœud. Elle n'est vide que lorsque
  `enabled` vaut false.
- `dns_any_network` : **Répondre aux requêtes de tous les réseaux**.
- `autofill_enabled` : répondre pour les noms du cluster, voir
  [Remplissage automatique](#remplissage-automatique-à-partir-du-cluster).
- `host`, `lets_encrypt`, `dot_enabled`, `doh_enabled` : voir
  [DoT et DoH](#dns-over-tls-et-dns-over-https).
- `log_queries` : voir [Journal des requêtes](#journal-des-requêtes).
- `ipv6_recursion` : voir [Récursion IPv6](#récursion-ipv6).
- `forward_tls`, `forward_tls_servers` : voir [Redirection via TLS](#redirection-via-tls).

Chaque adresse du nœud dans la liste **Adresse d'écoute** affiche l'état du port 53 : « port 53
libre », « port 53 occupé » ou « port 53 utilisé par cette instance ».

Sur un nœud avec une adresse publique, comme un serveur dans le cloud, la liste affiche aussi les
adresses de l'interface publique. Choisissez l'adresse du réseau privé quand les clients sont sur
ce réseau. Choisissez l'adresse publique uniquement pour servir le DoT à des appareils sur
Internet. Le port 53 reste fermé aux sources publiques tant que
**Répondre aux requêtes de tous les réseaux** est désactivé. Une requête envoyée depuis le nœud
lui-même à une adresse de l'interface de la route par défaut n'obtient aucune réponse, car pasta
copie ces adresses dans le pod.

Un enregistrement redémarre le pod, ce qui vide le cache, sauf quand seuls les paramètres avancés
ont changé. Voir [architecture](architecture.md#application-à-chaud). L'interrupteur de l'onglet Nœuds du
cluster utilise `set-cluster-names` à la place, il conserve donc le cache.

### Erreurs

| Code | Signification |
| --- | --- |
| `listen_ip_unknown` | L'adresse n'est pas une adresse IPv4 de ce nœud |
| `port_53_in_use` | Un autre programme occupe le port 53 sur cette adresse |
| `port_853_in_use` | Un autre programme occupe le port 853 sur cette adresse, avec DoT |
| `dot_requires_lets_encrypt` | DoT a besoin d'un nom d'hôte et de Let's Encrypt |
| `doh_requires_lets_encrypt` | DoH a besoin d'un nom d'hôte et de Let's Encrypt |
| `invalid_host` | Le nom d'hôte est vide alors que Let's Encrypt est activé, ou n'est pas un nom d'hôte avec au moins un point |
| `lets_encrypt_failed` | Traefik n'a pas pu demander le certificat |
| `domain_already_used_in_traefik` | Une autre route de Traefik sert déjà ce nom d'hôte |
| `doh_route_failed` | Traefik n'a pas pu créer la route DoH |
| `ipv6_unavailable` | La récursion IPv6 est activée, et le nœud n'a pas d'IPv6 utilisable |

Les erreurs de la redirection via TLS sont décrites dans [cette section](#redirection-via-tls).

### Désactivé après une restauration

Après une restauration ou un clonage vers un nœud qui ne possède pas l'adresse enregistrée, ou sur
lequel le port 53 est occupé, le module revient désactivé. Toutes les données sont conservées. Quand
l'adresse enregistrée est absente du nœud, la page Paramètres affiche le bandeau
**Adresse d'écoute indisponible**. Quand le port 53 est occupé, aucun bandeau n'apparaît : le
résolveur est simplement désactivé. Dans les deux cas, choisissez une adresse libre et activez à
nouveau le résolveur.

## Conflits de port

La page Paramètres et `configure-module` testent le port avec un véritable `bind()` sur
l'adresse. Un port occupé donne **Le port 53 est déjà utilisé sur cette adresse**, code
`port_53_in_use`.

L'adresse d'écoute est une adresse globale du nœud. Le résolveur local de `systemd-resolved` sur
`127.0.0.53` n'entre jamais en conflit avec elle.

| Module sur le même nœud | Comment il occupe le port 53 | Peut-il fonctionner à côté de ns8-unbound ? |
| --- | --- | --- |
| ns8-pihole | Toutes les adresses du nœud | Non, quelle que soit l'adresse utilisée par ns8-unbound |
| ns8-adguard-home | Les adresses que vous choisissez, ou toutes | Oui sur une autre adresse, si AdGuard Home n'écoute pas sur toutes |
| Samba DC | Sa propre adresse dédiée | Oui sur une autre adresse. Voir [Active Directory](#active-directory) |
| ns8-dnsmasq avec le DNS activé | Toutes les adresses de son interface réseau | Uniquement sur une adresse d'une autre interface |

ns8-pihole avec DoT activé occupe aussi `0.0.0.0:853`. Il bloque le DoT de ns8-unbound sur tout
le nœud.

Pour libérer un port, désactivez l'autre service DNS, ou déplacez-le sur une autre adresse.

## Réseaux autorisés

Par défaut, seuls les réseaux privés peuvent interroger le résolveur :

- `10.0.0.0/8`
- `172.16.0.0/12`
- `192.168.0.0/16`
- `100.64.0.0/10`

Le module ouvre le port 53 dans le pare-feu pour ces sources uniquement. Il écrit aussi les lignes
`access-control` correspondantes dans Unbound. La route DoH de Traefik et les lignes
`access-control` acceptent aussi les plages IPv6 privées `fc00::/7` et `fe80::/10`. Les ports 53
et 853 sont sur une adresse IPv4, ils ne sont donc atteints qu'en IPv4. Les clients situés sur le
nœud lui-même, comme un Samba DC ou `dig`, sont aussi autorisés.

Activez **Répondre aux requêtes de tous les réseaux** pour accepter toutes les sources. La page
affiche alors l'avertissement **Résolveur ouvert** :

> Tout hôte qui atteint cette adresse peut utiliser le résolveur. Les requêtes sont limitées en
> débit par client, mais vous devriez restreindre l'accès avec un pare-feu externe pour éviter les
> abus.

Dans ce mode, Unbound limite chaque adresse cliente à 1000 requêtes par seconde
(`ip-ratelimit`). La limite est désactivée en mode privé. Un résolveur ouvert à Internet peut être
utilisé dans des attaques par amplification DNS, ne l'activez donc que si vous en avez besoin, et
placez un pare-feu devant.

Le port 853 (DoT) et la route DoH suivent le même paramètre. Les appareils hors des réseaux
privés ne peuvent les utiliser que lorsque cette option est activée. Tous les clients DoH
atteignent Unbound depuis la même adresse, ils partagent donc une seule limite de débit.

## Noms locaux

La page Noms locaux comporte deux onglets : Enregistrements et Nœuds du cluster. Les changements
s'appliquent immédiatement, sans redémarrage, et le cache est conservé. Si le résolveur est
désactivé, les noms sont enregistrés et répondront quand vous l'activerez. Les deux onglets ont un
champ de recherche qui filtre le tableau sur le texte affiché, adresses comprises.

### Enregistrements

Un enregistrement a un nom, un type et une valeur :

- `A` : une adresse IPv4.
- `AAAA` : une adresse IPv6.
- `CNAME` : un alias vers un autre nom.

Exemple : le nom `nas.home.arpa` avec l'adresse `192.0.2.20`.

Un enregistrement n'a pas besoin de domaine. Un nom répond seul, et les autres noms de son parent
viennent toujours d'Internet, sauf si un domaine défini en ligne de commande le couvre (voir
Domaines ci-dessous).

**Répondre aux résolutions inverses (PTR)** ajoute un enregistrement inverse pour un
enregistrement `A` ou `AAAA`, une résolution de l'adresse renvoie ainsi le nom. Un alias n'a pas
de résolution inverse.

**Répondre aussi pour tous les sous-domaines** transforme un enregistrement `A` ou `AAAA` en
joker. Pour le nom `apps.home.arpa`, le nom lui-même et tous les noms en dessous répondent
l'adresse. Il n'a pas de PTR, car une adresse peut servir de nombreux noms. Un alias ne peut pas
être un joker.

Un nom qui a son propre enregistrement sous un joker répond avec son propre enregistrement. La
page le marque **Exception, une zone dédiée sera créée**. Un nom redirigé sous un joker suit sa
redirection.

Règles pour les lignes :

- Un alias est seul sur son nom (`cname_not_alone`).
- Les alias ne peuvent pas pointer les uns vers les autres (`cname_loop`).
- Un alias vers un nom d'un domaine fermé a besoin d'un enregistrement pour cette cible
  (`cname_target_unknown`).
- Un alias qui pointe hors de ce serveur masque les noms situés en dessous de lui
  (`name_below_cname_alias`).
- Un nom ne peut pas être à la fois un domaine défini en ligne de commande et un enregistrement
  qui répond pour tous les sous-domaines (`wildcard_is_domain`).
- Le même enregistrement en double (`duplicate_record`) ou deux jokers sur un même nom
  (`duplicate_wildcard`) sont refusés.
- Un nom redirigé ne peut pas être un alias ou un joker (`cname_is_forwarded`,
  `wildcard_is_forwarded`). Supprimez d'abord sa redirection.

Les noms sont vérifiés : lettres, chiffres et tirets, séparés par des points (`invalid_name`). Les
autres vérifications de la page :

- Un type autre que `A`, `AAAA` ou `CNAME` (`invalid_type`).
- Une valeur qui n'est pas une adresse IPv4 pour `A` (`invalid_ipv4`), ou pas une adresse IPv6
  pour `AAAA` (`invalid_ipv6`). Une adresse IPv6 avec une portée `%` est refusée.
- Une cible d'alias qui n'est pas un nom valide (`invalid_cname_target`).
- Un alias avec **Répondre aussi pour tous les sous-domaines** (`subdomains_on_cname`).

### Ligne de commande

`set-local-names` prend la liste complète à chaque fois, et `get-local-names` la renvoie :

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

#### Domaines

Un domaine indique ce qu'il advient des noms que vous n'avez pas ajoutés. Un enregistrement n'en a
pas besoin, et la plupart des installations n'en ont aucun. La page n'affiche pas les domaines.
Elle les conserve quand vous ajoutez, modifiez ou supprimez un enregistrement. Choisissez un
mode :

- **closed** : seuls les enregistrements que vous ajoutez existent. Les autres noms du domaine
  n'existent pas et répondent NXDOMAIN, ils ne sont jamais recherchés sur Internet.
- **open** : vos enregistrements répondent d'abord. Les autres noms du domaine sont recherchés sur
  Internet. Les enregistrements simples sans domaine font de même et sont la méthode recommandée.
- **wildcard** : tous les noms du domaine répondent une adresse IPv4, et une adresse IPv6
  facultative (`address` et `address6`). Sans l'adresse IPv6, une requête IPv6 renvoie une réponse
  vide. Un enregistrement avec **Répondre aussi pour tous les sous-domaines** fait de même et est
  la méthode recommandée.

Unbound répond déjà NXDOMAIN pour les noms de `home.arpa` qui n'ont pas d'enregistrement,
`home.arpa` n'a donc pas besoin d'un domaine fermé. Utilisez un sous-domaine d'un domaine qui
vous appartient, comme `lan.example.org`, pour en créer un autre. Sont refusés :

- `.local`, qui est réservé à mDNS (`local_domain_refused`).
- Les domaines inverses comme `168.192.in-addr.arpa` (`reverse_domain_refused`). Les résolutions
  inverses sont créées à partir de vos enregistrements.
- Un domaine qui est aussi redirigé (`domain_is_forwarded`). Supprimez d'abord sa redirection.
- Un domaine listé deux fois (`duplicate_domain`).

Pour lister les domaines, exécutez `get-local-names`. La commande renvoie les `domains` et les
`records` :

```sh
api-cli run module/unbound1/get-local-names --data '{}'
```

Pour retirer un domaine, renvoyez les deux listes complètes sans lui. `set-local-names` remplace
les deux listes, copiez donc aussi les enregistrements depuis la sortie, sinon ils sont effacés.
Retirer un domaine conserve ses enregistrements. Les noms sans enregistrement suivent alors un
domaine parent, un enregistrement joker ou un alias s'il y en a un. Sinon, ils sont recherchés sur
Internet.

## Redirection

La redirection envoie les questions sur un domaine aux serveurs DNS que vous indiquez, au lieu de
chercher sur Internet. Utilisez-la pour les noms qui n'existent que dans votre réseau : un domaine
Active Directory, les noms donnés par le DHCP de votre routeur, les résolutions inverses de votre
LAN, un site distant via VPN. Tous les autres noms sont toujours résolus par le module. Un champ
de recherche filtre la liste des redirections.

Une redirection a un domaine et une liste de serveurs. Un serveur s'écrit `IP` ou `IP#port`, par
exemple `198.51.100.10` ou `198.51.100.11#5300`. Une redirection a de 1 à 8 serveurs. Dans la
page, séparez-les par des virgules ou des espaces. En ligne de commande, `set-forwards` prend un
tableau JSON.

Le module définit pour le domaine les exceptions DNSSEC et d'adresses privées, les réponses
privées et les zones non signées fonctionnent ainsi. Les questions d'un domaine redirigé ne sont
pas validées avec DNSSEC.

Les serveurs sont refusés quand ils sont :

- En IPv6 (`ipv6_server_refused`). Les serveurs de redirection sont en IPv4 uniquement pour
  l'instant.
- En loopback ou `0.0.0.0` (`loopback_server_refused`).
- Mal formés (`invalid_server`) ou avec un mauvais port (`invalid_port`).
- Une adresse qui ramène au module (`own_address_refused`) : toute adresse de l'interface réseau
  de la route par défaut du nœud, et l'adresse d'écoute sur le port 53. Pasta copie ces adresses
  dans le pod, la requête ne sortirait donc jamais du module. Pour rediriger vers un serveur DNS
  de ce nœud, utilisez une adresse sur une autre interface.

Un domaine ne peut pas être redirigé quand il est un domaine local, un alias ou un joker des Noms
locaux (`forward_is_local_domain`, `forward_is_cname_alias`, `forward_is_wildcard`), ou quand il
est déjà redirigé (`duplicate_forward`).

### Zones inverses

Pour rediriger les résolutions inverses d'un LAN, saisissez son réseau dans **Réseau**, par
exemple `192.0.2.0/24`. La page remplit **Domaine** avec la zone inverse,
`2.0.192.in-addr.arpa`. Seuls les réseaux en `/8`, `/16` et `/24` fonctionnent ainsi.

### Active Directory

Un contrôleur de domaine Samba du cluster ajoute lui-même une redirection pour son domaine
Kerberos (realm). Elle apparaît dans la liste avec l'étiquette **Active Directory**. Elle est
ajoutée en moins d'une minute à la création du DC, et suit un changement de son adresse (événement
`service-ldap-changed`). Elle suit un DC où qu'il soit dans le cluster, et elle reste quand le
remplissage automatique est désactivé, pour que les ouvertures de session continuent de
fonctionner. Une redirection que vous ajoutez pour le même domaine la remplace, et la ligne
automatique affiche **Remplacée par une redirection manuelle**. Un domaine local, un alias ou un
joker des Noms locaux sur le même nom la remplace aussi.

La redirection automatique n'est pas comparée aux adresses de ce nœud. Si le DC s'exécute sur ce
nœud, à une adresse de l'interface réseau de la route par défaut du nœud, la redirection boucle :
pasta copie cette adresse dans le pod, la requête ne sort donc jamais du module et le realm n'est
pas résolu. Placez le DC, ou l'adresse d'écoute du module, sur une autre interface. Ou ajoutez
une redirection manuelle pour le realm vers une adresse que le pod peut atteindre. La redirection
manuelle remplace l'automatique. Ce cas ne peut pas se produire quand cette interface a une
adresse publique : ns8-samba ne la propose pas pour le DC.

La configuration recommandée consiste à laisser le Samba DC rediriger ses autres questions vers
ns8-unbound.

1. Donnez à ns8-unbound une adresse d'écoute qui n'est pas l'adresse du DC.
2. Définissez cette adresse comme redirecteur DNS du Samba DC.
3. Gardez les clients du domaine avec le DC comme serveur DNS.

Le contrôleur de domaine répond pour les noms AD. Tout le reste va vers ns8-unbound, avec la
validation DNSSEC. Le DC est un client sur le nœud ou sur votre LAN, et les deux sont autorisés
en mode privé.

### Ligne de commande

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

## Remplissage automatique à partir du cluster

Dans l'onglet Nœuds du cluster des Noms locaux, l'interrupteur
**Remplir les noms à partir du cluster** fait répondre :

- Le nom d'hôte de chaque route Traefik du cluster, avec l'adresse du nœud qui la sert.
- Le FQDN de chaque nœud, avec l'adresse du nœud.
- Le nom d'hôte DoH de ce module, quand DoH est activé.

Le changement s'applique immédiatement et conserve le cache. L'interrupteur est activé après
l'installation. Quand il est désactivé, les noms du cluster ne reçoivent pas de réponse, mais la
redirection Active Directory est conservée.

L'adresse de chaque nœud vient du cluster. Le tableau affiche l'**Adresse du cluster**, un
**Remplacement** et l'**Adresse utilisée**. Un nœud sans adresse utilisable, par exemple à
`127.0.0.1`, est affiché comme inconnu, et ses noms ne reçoivent pas de réponse. Définissez un
remplacement avec l'adresse IPv4 du nœud dans votre LAN quand l'adresse du cluster est fausse ou
inconnue. Un remplacement est refusé quand ce n'est pas une adresse IPv4 (`invalid_ipv4`), quand
il est en loopback ou `0.0.0.0` (`loopback_address_refused`), quand le nœud n'existe pas
(`invalid_node_id`) ou quand le nœud en a déjà un (`duplicate_override`).

L'onglet Enregistrements liste aussi les noms du cluster. Filtrez-les avec **Source** : Manuel ou
Cluster. Pour un nom du cluster, vous pouvez :

- L'**Exclure**, pour qu'il ne reçoive pas de réponse. **Inclure** le rétablit.
- Ajouter un enregistrement manuel pour le même nom. L'enregistrement manuel l'emporte, et la
  ligne du cluster affiche **Remplacé par un enregistrement manuel**.

Les noms sont actualisés environ toutes les heures, et immédiatement quand une route, un FQDN, un
Samba DC ou un module change. Si le cluster ne répond pas, les derniers noms restent. Un nœud qui
a quitté le cluster perd ses noms.

## DNS over TLS et DNS over HTTPS

Les deux ont besoin d'un nom d'hôte et d'un certificat Let's Encrypt. Dans les Paramètres,
remplissez :

- **Nom d'hôte** : un nom public pour ce serveur, par exemple `dns.example.org`. Le port 80 doit
  atteindre le Traefik de ce nœud pour la demande de certificat. Pour DoH, le nom doit pointer
  vers le Traefik de ce nœud. Pour DoT, le nom doit atteindre l'adresse d'écoute sur le port 853,
  directement ou via une redirection NAT. DoT est publié sur l'adresse d'écoute uniquement. Avec
  une adresse d'écoute du LAN et un nom public, les appareils hors du LAN échouent, sauf si le
  routeur lui redirige le port 853.
- **Demander un certificat Let's Encrypt** : activé.

Activez ensuite l'un ou les deux :

- **DNS over TLS (port 853)** : Unbound sert le DoT sur l'adresse d'écoute, port 853.
- **DNS over HTTPS** : Traefik sert `https://dns.example.org/dns-query` sur le port 443 et
  l'envoie à Unbound. Aucun autre module ne doit déjà router ce nom d'hôte
  (`domain_already_used_in_traefik`).

Les deux suivent **Répondre aux requêtes de tous les réseaux**. En mode privé, seules les sources
privées les atteignent. Avec DoH, tous les clients partagent la limite de débit du mode « tous les
réseaux », voir [Réseaux autorisés](#réseaux-autorisés).

Un changement du nom d'hôte demande un nouveau certificat à Traefik. Un renouvellement met le
nouveau certificat en service avec un rechargement, sans redémarrage. Si vous désactivez
Let's Encrypt, DoT et DoH sont désactivés avec lui. La page vous avertit avant l'enregistrement.

La page État affiche le nom d'hôte DoT, l'URL DoH avec un bouton de copie, et une ligne
**Certificat**. Elle indique si le certificat présenté est un certificat Let's Encrypt valide, qui
l'a émis et quand il expire. Elle vérifie le certificat présenté par DoT, ou par DoH quand DoT est
désactivé. Un certificat qui expire dans moins de 14 jours est signalé.

Une restauration ou un clonage ramène Let's Encrypt, DoT et DoH à l'état désactivé. Le nom d'hôte
reste. Activez d'abord à nouveau **Demander un certificat Let's Encrypt**, puis DoT et DoH.
Activer DoT ou DoH seul échoue avec `dot_requires_lets_encrypt` ou `doh_requires_lets_encrypt`.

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

## Redirection via TLS

Certains réseaux bloquent le port 53 sortant. Avec **Redirection via TLS**, le module envoie tous
les noms qui ne sont ni locaux, ni du cluster, ni redirigés aux serveurs que vous choisissez, via
TLS sur le port 853.

Activez-la dans les Paramètres, sous Avancé, et ajoutez les **Serveurs TLS en amont**. Écrivez
chacun sous la forme `IPv4#name`, par exemple `203.0.113.53#dns.example.net`. Ici, `#name` est le
nom TLS du serveur, qu'Unbound compare à son certificat. Ce n'est pas un port comme dans
Redirection. Le port est toujours 853. Il n'y a pas de liste par défaut.

Le magasin de certificats d'autorités (CA bundle) de l'image unbound-server vérifie les
certificats. Unbound vérifie le serveur amont quand il se connecte, pas quand vous enregistrez.

C'est un interrupteur manuel. Il n'y a pas de repli automatique vers le port 53 quand tous les
serveurs amont échouent, car un repli silencieux divulguerait les requêtes que ce mode protège.
La page État affiche une ligne par serveur amont, **Serveur TLS en amont** avec
**Accessible, certificat valide**, **Inaccessible** ou **Certificat non valide**, et un résumé de
santé indique quand basculer.

Règles :

- `forward_tls_servers_required` : ajoutez au moins un serveur amont, ou désactivez le mode.
- `tls_name_required` : ajoutez le nom TLS après `#`.
- `invalid_tls_name` : utilisez le nom d'hôte du certificat, pas un port.
- `invalid_server` : utilisez une adresse IPv4 suivie de `#name`.
- `ipv6_server_refused` et `loopback_server_refused` : comme pour les redirections.
- `own_address_refused` : l'adresse ramène à ce serveur. L'adresse d'écoute est refusée sur
  n'importe quel port, car le port 853 peut être le DoT de ce module. Une adresse sur une autre
  interface du nœud, comme une adresse VPN, est acceptée.
- `duplicate_server` : le serveur est déjà dans la liste.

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

## Outils

La page Outils ne fonctionne que lorsque le résolveur est en marche.

**Rechercher un nom** demande à ce serveur un nom et un type (`A`, `AAAA`, `CNAME`, `MX`, `NS`,
`PTR`, `SOA`, `SRV`, `TXT`, `CAA`), comme le ferait un appareil de votre réseau. La réponse peut
venir du cache. Le résultat affiche :

- La réponse, et les enregistrements de réponse avec leur TTL.
- L'état DNSSEC : **Sécurisé** (signé et validé), **Non sécurisé** (non signé), **Falsifié** (la
  vérification de la signature a échoué, les appareils n'obtiennent pas de réponse) ou
  **Inconnu**.
- La source : Noms locaux, Cluster, Redirection ou Internet (récursion). C'est une estimation à
  partir des paramètres enregistrés. Quand la redirection via TLS est activée, Internet
  (récursion) désigne les serveurs TLS en amont.
- Le temps de réponse.

**Vider le cache** retire un nom du cache, la requête suivante le récupère donc à nouveau.
**Tout vider** retire les réponses en cache qui n'ont pas expiré. Unbound continue de fonctionner
et les statistiques sont conservées.

Quand aucune réponse fraîche n'arrive, Unbound sert la dernière connue, pendant un jour au maximum
après son expiration. Évitez donc **Tout vider** pendant une panne. Une ancienne réponse peut
aussi masquer un domaine dont le DNSSEC est cassé : videz son nom pour voir l'échec.

Les deux outils échouent avec `server_not_running` quand le résolveur est désactivé. En ligne de
commande :

```sh
api-cli run module/unbound1/lookup --data '{"name": "www.iana.org", "type": "A"}'
api-cli run module/unbound1/flush-cache --data '{"name": "example.com"}'
api-cli run module/unbound1/flush-cache --data '{"all": true}'
```

La page État affiche les statistiques depuis le dernier rechargement : requêtes, taux de réponses
depuis le cache et requêtes limitées en débit.

## Journal des requêtes

**Journal des requêtes** se trouve dans les Paramètres, sous Avancé. Il est désactivé par défaut.
Activez-le uniquement pour dépanner un client.

Note de confidentialité, telle que la page l'affiche :

> Chaque requête est écrite dans le journal du cluster avec l'adresse du client et le nom demandé.
> Toute personne pouvant lire les journaux du cluster peut les voir. Activez cette option
> uniquement pour un dépannage.

Le journal va dans le journal du nœud et dans le journal du cluster avec la rétention du cluster.
Rien n'est stocké dans le conteneur, et le module n'a pas de visionneuse de journaux.

Les échecs sont toujours journalisés, même quand le journal des requêtes est désactivé. Quand un
nom n'obtient pas de réponse, la raison apparaît dans le journal, par exemple une signature DNSSEC
qui n'est pas valide :

```sh
journalctl -t unbound-server | grep -E 'SERVFAIL|validation failure' | grep example.org
```

## Récursion IPv6

**Récursion IPv6** permet au résolveur d'atteindre les serveurs DNS amont en IPv6. Les clients se
connectent toujours en IPv4, car l'adresse d'écoute est uniquement IPv4. Elle est désactivée par
défaut.

L'enregistrement est refusé avec `ipv6_unavailable` quand le nœud n'a pas d'adresse IPv6 globale
ou pas de route IPv6 par défaut. Si le paramètre était déjà activé, par exemple après une
restauration sur un nœud sans IPv6, il est conservé, affiché comme désactivé, et non appliqué.

## Sauvegarde et restauration

Le module est inclus dans la sauvegarde NS8. La sauvegarde conserve les paramètres, ainsi que vos
domaines, enregistrements, redirections, exclusions, remplacements de nœuds et serveurs TLS en
amont. Elle ne conserve pas les noms du cluster, qui sont reconstruits, l'ancre de confiance, qui
est recréée à partir de l'image, ni les certificats.

Après une restauration ou un clonage :

- Let's Encrypt, DoT et DoH sont désactivés. Activez d'abord à nouveau Let's Encrypt, puis DoT et
  DoH.
- Si l'adresse d'écoute enregistrée n'est pas sur le nouveau nœud, ou si le port 53 y est occupé,
  le module est désactivé jusqu'à ce que vous choisissiez une adresse.
- Les noms du cluster reviennent après la première actualisation.

## Mise à jour

```sh
update-module ghcr.io/stephdl/unbound:latest unbound1 --force
```

`--force` télécharge à nouveau l'image. Sans cette option, une instance installée depuis `latest`
n'est pas mise à jour.

Une mise à jour redémarre le résolveur. Le DNS s'interrompt un court instant, et le cache est
vidé. Les paramètres et les noms locaux sont conservés.

Une instance qui était arrêtée avant la mise à jour reste arrêtée :

- Si elle est désactivée, activez-la dans les Paramètres quand vous en avez besoin.
- Si elle était en échec ou avait été arrêtée à la main, corrigez la cause, puis enregistrez dans
  les Paramètres.

## Page État

La page État affiche l'état du module, l'adresse d'écoute avec un bouton de copie, la santé et les
statistiques.

- **Santé** affiche **Tout va bien** ou le nombre de problèmes. Elle vérifie les conteneurs, la
  **Validation DNSSEC**, le **DNS sortant (port 53)**, la date de l'**Ancre de confiance mise à
  jour** et le certificat. **Internet bloqué** signifie qu'aucun serveur racine ne répond sur le
  port 53. **Échec DNSSEC** signifie que la validation d'un nom signé a échoué.
- Quand la redirection via TLS est activée, la vérification du port 53 sortant est remplacée par
  une ligne par serveur TLS en amont.
- **Configurez vos appareils** donne l'adresse à saisir dans votre serveur DHCP, voir le
  [guide des clients](client-guide.md).

## Désinstallation

```sh
remove-module --no-preserve unbound1
```

Cette commande supprime les règles de pare-feu, la route DoH et, quand aucune autre route
n'utilise le nom, la demande Let's Encrypt.
