# Architecture

[English](../architecture.md) · **Français** · [Español](../es/architecture.md) · [Italiano](../it/architecture.md) · [Deutsch](../de/architecture.md)

Le fonctionnement interne de ns8-unbound. Pour l'utilisation courante du module, voir le
[guide de l'administrateur](admin-guide.md). Pour les appareils, voir le
[guide des clients](client-guide.md).

Les choix de conception et les réponses du propriétaire sont dans le journal des décisions de
[stephdl/dev#24](https://github.com/stephdl/dev/issues/24).

## Images

Le module a deux images, toutes deux construites par `build-images.sh`.

| Image | Contenu |
| --- | --- |
| `unbound` | Le module lui-même : `imageroot` et l'interface. Il n'a aucun conteneur à l'exécution. |
| `unbound-server` | Alpine avec Unbound, `drill` et `ca-certificates`. Les versions d'Alpine et d'Unbound sont figées dans `build-images.sh` et mises à jour par Renovate. |

L'image `unbound` porte ces labels :

- `org.nethserver.max-per-node=1`. Le port 53 permet une seule instance par nœud. Le core
  n'applique ce label que dans la boîte de dialogue d'installation du Software Center, pas dans
  l'action `add-module`.
- `org.nethserver.tcp-ports-demand=1`. Le port TCP sert à la route DoH.
- `org.nethserver.rootfull=0`. Le module est rootless.
- `org.nethserver.authorizations`, voir [Autorisations](#autorisations).
- `org.nethserver.min-core=3.16.0`.

Le point d'entrée de `unbound-server` fait trois choses avant de démarrer Unbound :

1. Il copie l'ancre de confiance racine de l'image vers `/var/lib/unbound/root.key` si le fichier
   est absent, puis exécute `unbound-anchor`. Sans Internet, l'ancre enregistrée est utilisée.
2. Il exécute `install-tls`, qui écrit `/run/unbound-dot/dot.conf`. Le fichier est vide quand DoT
   est désactivé ou que le certificat est absent, le port 53 ne dépend donc jamais de DoT.
3. Il démarre `unbound -d`.

`unbound/unbound.conf` et `unbound/entrypoint.sh` suivent les fichiers de ns8-pihole. La liste de
contrôle de publication du README les compare et énumère les parties qui diffèrent
volontairement : l'adresse et le port d'écoute, le bundle TLS, les inclusions et `install-tls`.
Ces parties existent parce que ce module sert le LAN et le DoT, alors que l'Unbound de Pi-hole
n'écoute qu'à l'intérieur de son pod.

## Le pod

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

Deux unités utilisateur systemd l'exécutent :

- `unbound.service` crée le pod `unbound`. Les arguments de publication viennent de trois
  variables de `state/environment` : `DNS_PUBLISH`, `DOT_PUBLISH` et `DOH_PUBLISH`. Une
  `ExecCondition` empêche le démarrage tant que `ENABLED` n'est pas `True`.
- `unbound-server.service` exécute le conteneur dans le pod. Il est lié à `unbound.service`. Il
  monte le volume `unbound` sur `/var/lib/unbound`, ainsi que `state/unbound.d` et
  `state/tls-certs` en lecture seule.
  - Un contrôle de santé `drill` demande la version, `version.bind`, toutes les 30 secondes.
    Unbound y répond lui-même par un refus, sans Internet. Toute réponse est acceptée, et aucun
    nom local ni aucune redirection ne peut la changer.
  - Après trois échecs, podman redémarre le conteneur, en 2 à 3 minutes environ. Ce mécanisme vise
    un Unbound figé. Le pod reste.
  - Une panne ne redémarre pas le conteneur. `get-health` la signale.
  - Le conteneur redémarre tout de même après un plantage (`Restart=always`), un enregistrement
    qui l'exige, une mise à jour, ou un rechargement de certificat qui échoue.
  - `unbound-anchor` ne s'exécute qu'au démarrage, une ancre de confiance ancienne peut donc
    nécessiter un redémarrage à la main.

Deux autres unités aident :

- `get-certificate.service` récupère le certificat DoT avant le démarrage du serveur. Il est
  ignoré quand DoT est désactivé.
- `cluster-names.timer` actualise les noms du cluster, voir [Noms du cluster](#noms-du-cluster).

Le pod publie :

- `LISTEN_IP:53`, TCP et UDP, toujours.
- `LISTEN_IP:853`, TCP uniquement, avec DoT.
- `127.0.0.1:TCP_PORT` vers le port 5380 du conteneur, avec DoH. Seul Traefik l'utilise.

Le pod ne rejoint aucun réseau Podman dédié. Il utilise pasta, un port publié conserve donc la
véritable adresse du client.

## Adresses sources avec pasta

Unbound filtre les clients avec `access-control`, il doit donc savoir quelle adresse source pasta
présente. Deux cas ont été mesurés sur un nœud.

Un client sur le nœud lui-même, comme un Samba DC ou `dig`, qui interroge une adresse d'écoute
IPv4 de l'interface réseau de la route par défaut. Pasta copie cette adresse dans le pod, il ne
peut donc pas la conserver comme source. Podman 5.3 et les versions suivantes démarrent pasta avec
`--map-guest-addr 169.254.1.2`, et Unbound voit la requête venir de `169.254.1.2`. En mode privé,
`network.conf` contient la ligne `access-control: 169.254.1.2/32 allow`. L'adresse n'est pas dans
la liste des sources privées, les règles de pare-feu et la liste d'autorisation de Traefik ne
changent donc pas. Un paquet distant avec cette source est rejeté par le pare-feu.

Pour toute autre adresse d'écoute, comme une adresse IPv6 ou une adresse d'une autre interface,
une requête du nœud atteint Unbound avec l'adresse du nœud comme source. Une adresse privée est
autorisée comme tout client privé. Une adresse publique est refusée.

La publication DoH sur `127.0.0.1` est elle aussi délivrée par pasta à l'adresse `eth0` du pod,
avec une adresse du nœud comme source. Un service en écoute sur le loopback du pod ne reçoit rien.
Pour cette raison, `doh.conf` écoute sur `0.0.0.0@5380` et lui applique `interface-action allow`.
C'est sûr, car le pod publie le port uniquement sur le loopback du nœud. Le port 53 conserve les
`access-control` de `network.conf`. Tous les clients DoH atteignent Unbound depuis la même
adresse, ils partagent donc une seule limite de débit quand « tous les réseaux » est activé.

## Fichiers de configuration

L'image contient `unbound.conf` avec les paramètres fixes : durcissement DNSSEC, ancre de
confiance, socket de contrôle et magasin de certificats d'autorités (CA bundle). Le module écrit
le reste dans `state/unbound.d`, monté en lecture seule dans le conteneur.

| Fichier | Écrit par | Contenu |
| --- | --- | --- |
| `network.conf` | `10configure` | les lignes `access-control`, et `ip-ratelimit: 1000` uniquement avec « tous les réseaux » |
| `doh.conf` | `10configure` | L'écoute DoH, vide tant que DoH est désactivé |
| `advanced.conf` | `10configure` | `log-queries`, `do-ip6` et, avec la redirection via TLS, la `forward-zone` racine |
| `local.conf` | le compilateur de zones | Noms locaux, redirections, noms du cluster |

Unbound lit la socket de contrôle `/run/unbound.ctl` à l'intérieur du conteneur. Le module
l'atteint avec `podman exec`. Rien n'écoute sur le nœud pour elle.

`tls-cert-bundle` reste dans `unbound.conf` et non dans `advanced.conf`. Unbound construit son
contexte TLS sortant uniquement au démarrage, et un rechargement ne charge pas cette ligne.

## Compilateur de zones

`imageroot/pypkg/unbound_zones.py` a une fonction pure, `compile(state)`. Elle lit l'état,
construit un modèle et écrit le texte de `local.conf` une seule fois. Elle ne fait aucune
entrée-sortie, `unit-tests/` l'exécute donc sous pytest.

Le modèle est rempli par des contributeurs qui s'exécutent dans cet ordre :

1. `_domains`. Chaque domaine déclaré reçoit une zone : `static` pour un domaine fermé,
   `transparent` pour un domaine ouvert, `redirect` pour un domaine joker.
2. `_wildcards`. L'adresse d'un domaine joker, et les enregistrements avec « tous les
   sous-domaines », deviennent des zones `redirect` avec `local-data`. Une valeur joker a une
   adresse IPv4 et une adresse IPv6 facultative, écrites en deux lignes `local-data`. Un joker n'a
   pas de PTR.
3. `_records`. Un enregistrement d'un domaine déclaré est un `local-data` de cette zone. Un
   enregistrement hors de tout domaine reçoit sa propre zone `transparent`, seul ce nom est donc
   local et le reste de son parent vient toujours d'Internet.
4. `_cnames`. Un alias vers un nom qui a une adresse, dans les enregistrements, dans les noms du
   cluster ou sous un joker, est remplacé directement par l'adresse. Unbound ne suit pas une cible
   locale. Sans ce remplacement, les clients glibc n'obtiendraient aucune réponse. Un alias vers un nom externe
   reçoit une zone `redirect` avec le CNAME.
5. `_cluster`. Chaque nom du cluster est un `local-data`, sauf si une ligne manuelle ou une
   exclusion le prend, ou si le remplissage automatique est désactivé. Un nom situé dans un
   domaine déclaré va dans cette zone. Un nom situé hors reçoit sa propre zone `transparent`. Un
   nom du cluster n'a pas de PTR.
6. `_ptrs`. Un enregistrement avec PTR reçoit une zone inverse, `transparent`, il l'emporte ainsi
   sur les zones RFC 1918 vides qu'Unbound a par défaut.
7. `_forwards`. Chaque redirection écrit `domain-insecure` et `private-domain` pour son domaine,
   une zone `transparent` et un bloc `forward-zone`. Les redirections de realm d'Active Directory
   rejoignent ici les redirections manuelles, sauf si une redirection manuelle ou un nom local
   prend le domaine.
8. `_exceptions`. Un nom sous un joker sans zone propre répondrait l'adresse du joker. Il reçoit
   une zone `static`.

La zone la plus spécifique l'emporte dans Unbound, c'est pourquoi les redirections et les zones
PTR sont des zones `transparent` à leur propre nom.

Chaque valeur passe par une dernière protection (`_safe`) avant d'atteindre le fichier. Une valeur
contenant un caractère autre que des lettres, des chiffres, un point, un deux-points et un tiret
déclenche une erreur, un `dns.json` modifié à la main ne peut donc pas injecter une ligne de
configuration.

`validate` renvoie les erreurs de champ NS8, comme `cname_not_alone` ou `duplicate_wildcard`. Les
actions l'appellent à l'étape de saisie. Un `dns.json` restauré ou modifié à la main n'a passé
aucune vérification de saisie, `drop_invalid` écarte donc chaque ligne incorrecte avec un
avertissement, et une restauration n'échoue jamais à cause d'elle.

## Réponses expirées

`serve-expired: yes` garde une réponse utilisable pendant 86400 secondes après son TTL
(`serve-expired-ttl`). Unbound essaie d'abord d'en obtenir une fraîche pendant 1800 ms
(`serve-expired-client-timeout`), puis envoie l'ancienne avec un TTL de 30 au maximum
(`serve-expired-reply-ttl`). Un délai de 0 enverrait d'anciennes réponses tous les jours, même
avec les serveurs en ligne. `reload_keep_cache` conserve les anciennes réponses, un redémarrage ou
un `reload` complet les supprime. « Tout vider » (`flush_zone .`) ne supprime que les réponses
dont le TTL court encore. `get-health` vide d'abord `iana.org`, une ancienne réponse ne peut donc
pas prouver le DNSSEC.

## Application à chaud

`set-local-names`, `set-forwards`, `set-cluster-names`, l'actualisation horaire et les événements
du cluster s'appliquent sans redémarrage, le cache est donc conservé. `unbound_local.apply` fait
ceci :

1. Il écrit `local.conf`.
2. Il exécute `unbound-checkconf` sur toute la configuration. Quand le pod est arrêté, il
   l'exécute dans un conteneur à usage unique de la même image. Un fichier refusé est remis en
   place et l'action échoue.
3. Il écrit `dns.json`.
4. Il attend la socket de contrôle pendant 30 secondes au maximum, puis exécute
   `reload_keep_cache`. En cas d'échec, il exécute `reload`, qui supprime le cache. Si la socket
   ne répond toujours pas après 30 secondes, il conserve les nouveaux fichiers, saute le
   rechargement et renvoie un succès. Unbound les lit à son prochain démarrage.
5. Si le rechargement échoue, les deux fichiers sont remis en place, l'état enregistré correspond
   ainsi à ce qu'Unbound exécute.

`apply_if_changed` saute tout cela quand le texte compilé n'a pas changé. Un fichier de
verrouillage sérialise les écritures de `dns.json`, `cluster-names.json` et `local.conf`.

`configure-module` redémarre les deux unités, ce qui supprime le cache, avec ces exceptions :

- Seul `advanced.conf` a changé : journal des requêtes, récursion IPv6, redirection via TLS. Un
  rechargement suffit alors. L'enregistrement se replie sur un redémarrage quand le rechargement
  échoue.
- Un redémarrage reste nécessaire quand l'une des variables `ENABLED`, `LISTEN_IP`,
  `DNS_ANY_NETWORK`, `TRAEFIK_HOST`, `TRAEFIK_LETS_ENCRYPT`, `DOT_ENABLED`, `DOH_ENABLED` ou
  `AUTOFILL_ENABLED` a changé, car les arguments de publication du pod ou les écoutes changent.
- Activer la récursion IPv6 nécessite un pod qui a déjà IPv6. Un pod démarré avant que le nœud
  obtienne IPv6 doit être redémarré.
- Activer la redirection via TLS nécessite un Unbound en marche qui a chargé `tls-cert-bundle` au
  démarrage.
- Désactiver le module arrête et désactive les deux unités.

Un certificat DoT renouvelé est mis en service par le gestionnaire `certificate-changed`. Il
récupère les fichiers, exécute `install-tls` dans le conteneur et recharge. En cas d'échec, il
redémarre `unbound-server.service`.

## Mise à jour

L'action core `update-module` fait ceci, dans l'ordre :

1. Elle télécharge les nouvelles images, installe le nouvel `imageroot`, recharge les unités
   systemd et met à jour `state/environment`.
2. Elle exécute les scripts de `imageroot/update-module.d/` par ordre alphabétique. Un script en
   échec donne un avertissement dans le journal, et le suivant s'exécute. Un script non exécutable
   est ignoré.
3. Elle supprime l'image `unbound-server` de la version remplacée.

`20restart` exécute `try-restart` sur `unbound.service` et `unbound-server.service`. Une instance
en marche passe à la nouvelle image, et son cache est perdu. Une instance arrêtée reste arrêtée,
qu'elle soit désactivée, arrêtée à la main ou en échec.

Une mise à jour n'écrit pas à nouveau les fichiers générés. Il s'agit de `network.conf`,
`doh.conf`, `advanced.conf` et des variables `DNS_PUBLISH`, `DOT_PUBLISH` et `DOH_PUBLISH`. Un
changement de leur modèle doit livrer un script dans `imageroot/update-module.d/` qui les écrit à
nouveau, avec un numéro inférieur à `20restart`. `local.conf` n'a pas besoin de script, car
l'actualisation horaire le compile à nouveau.

## Noms du cluster

La fonction de remplissage automatique garde un instantané du cluster dans
`state/cluster-names.json`. L'instantané contient des données brutes :

- Les nœuds, issus de l'action cluster `list-nodes` : identifiant, nom, FQDN et `main_ip`.
- Les noms d'hôte des routes Traefik, issus de `list-routes` du Traefik par défaut de chaque nœud.
  Seul `module-removed` écarte les routes du module supprimé. La route DoH de ce module est aussi
  un nom du cluster.
- Les realms Active Directory et l'adresse de chaque Samba DC, issus de `get-configuration` de
  chaque DC que le cluster liste comme fournisseur `ldap` avec `schema=ad`.

`unbound_zones` résout les adresses au moment de la compilation : le remplacement du nœud, sinon
son `main_ip`. Un nœud dont le `main_ip` est en loopback ou vide est inconnu, et ses noms ne
reçoivent pas de réponse.

L'instantané est reconstruit :

- Par `cluster-names.timer`, 2 minutes après le démarrage puis toutes les heures, avec un délai
  aléatoire de 5 minutes au maximum.
- Par les événements `hosts-changed` et `fqdn-changed`. Le premier actualise une seconde fois
  après 10 secondes, car Traefik envoie l'événement avant que son API ne liste la nouvelle route.
- Par `module-removed`, qui écarte les routes et le DC du module supprimé.
- Par `service-ldap-changed` d'un module Samba, quand un DC est créé ou change d'adresse. OpenLDAP
  envoie le même événement, et il est ignoré.
- Par `configure-module` et `set-cluster-names`.

L'actualisation se fait au mieux. Si un appel au cluster échoue, le dernier instantané reste et
l'action continue. Un nœud qui n'a momentanément pas de métriques, que `list-nodes` affiche comme
`127.0.0.1` sans FQDN, conserve son dernier FQDN et sa dernière adresse. Un nœud qui a quitté le
cluster n'est plus listé, il perd donc ses noms. Deux actualisations peuvent s'exécuter en
parallèle, et un instantané plus ancien que celui enregistré est abandonné.

La redirection de realm d'Active Directory suit un DC où qu'il soit dans le cluster. Elle reste
quand le remplissage automatique est désactivé. Elle n'est pas comparée aux adresses que pasta
copie dans le pod : un DC sur ce nœud à une adresse de l'interface de la route par défaut reçoit
une redirection qui boucle. Le guide de l'administrateur indique quoi faire.

## État

`state/environment` contient les paramètres qui ont chacun une seule valeur :

| Variable | Signification |
| --- | --- |
| `ENABLED` | Le résolveur est activé |
| `LISTEN_IP` | Adresse IPv4 sur laquelle le port 53 est publié |
| `DNS_ANY_NETWORK` | Tous les réseaux peuvent interroger |
| `AUTOFILL_ENABLED` | Répondre pour les noms du cluster, activé par défaut |
| `TRAEFIK_HOST`, `TRAEFIK_LETS_ENCRYPT` | Nom d'hôte et demande de certificat |
| `DOT_ENABLED`, `DOH_ENABLED` | Interrupteurs DoT et DoH |
| `LOG_QUERIES`, `IPV6_RECURSION`, `FORWARD_TLS` | Interrupteurs avancés |
| `DNS_PUBLISH`, `DOT_PUBLISH`, `DOH_PUBLISH` | Arguments de publication Podman, calculés |
| `DNS_FW_ADDRESS` | L'adresse pour laquelle les règles de pare-feu ont été appliquées |

Le core définit aussi `TCP_PORT`, le port local de la route DoH, et `UNBOUND_SERVER_IMAGE`,
l'image que les unités exécutent.

`state/dns.json` contient les listes, avec `"version": 1` : `domains`, `records`, `forwards`,
`cluster_exclusions`, `node_overrides` et `forward_tls_servers`. Une version qu'il ne connaît pas
fait échouer les actions au lieu d'écraser le fichier. Un futur changement de schéma va dans
`imageroot/update-module.d/`, jamais dans la restauration.

`state/cluster-names.json` contient l'instantané du cluster décrit plus haut.

La sauvegarde conserve `state/dns.json`, listé dans `imageroot/etc/state-include.conf`, et les
valeurs de `state/environment` que la restauration lit. Elle ne conserve pas :

- `cluster-names.json`. La restauration exécute `configure-module`, qui le reconstruit.
- Le volume `unbound`. L'ancre de confiance revient de l'image.
- Les certificats de `state/tls-certs`, et les fichiers générés de `state/unbound.d`.

La restauration et le clonage exécutent `configure-module` avec tous les champs sauf
`forward_tls_servers`, qui revient dans `dns.json`, et avec `lets_encrypt`, `dot_enabled` et
`doh_enabled` à `false`, car aucune demande de certificat ne doit avoir lieu pendant une
restauration. DoT et DoH reviennent désactivés, et le nom d'hôte reste. Si `LISTEN_IP` n'est pas
sur le nœud de destination, ou si le port 53 y est occupé, le module revient avec `enabled` à
false et toutes les données conservées. L'interface affiche le bandeau « Adresse d'écoute
indisponible » uniquement quand l'adresse est absente du nœud. Un port 53 occupé ne donne aucun
bandeau. Le drapeau IPv6 et la liste de redirection via TLS sont conservés même sur un nœud sans
IPv6, et les lignes de serveurs amont incorrectes sont écartées avec un avertissement, une
restauration n'échoue donc jamais à cause d'elles.

## Pare-feu

`bin/apply-dns-firewall` gère les règles enrichies (rich rules) du module dans la zone par défaut.
Chaque règle indique l'adresse d'écoute comme destination, les règles de ns8-pihole sur le même
nœud ne sont donc pas touchées.

- Mode privé : 53/tcp et 53/udp, plus 853/tcp avec DoT, depuis `10.0.0.0/8`, `172.16.0.0/12`,
  `192.168.0.0/16` et `100.64.0.0/10`. Une adresse d'écoute IPv6 utiliserait `fc00::/7` et
  `fe80::/10`, mais l'adresse d'écoute est uniquement IPv4 pour l'instant.
- « Tous les réseaux » : les mêmes ports depuis toutes les sources.

L'utilitaire ajoute les nouvelles règles avant de supprimer les anciennes, le LAN conserve donc le
port 53 pendant un changement. `DNS_FW_ADDRESS` mémorise l'adresse de la dernière exécution, et
une suppression en échec est retentée. L'utilitaire prend l'adresse en paramètre, sans supposer
qu'elle est en IPv4. La désactivation du module et `destroy-module` suppriment toutes les règles.

La route DoH suit la même politique. Traefik reçoit `ip_allowlist` avec toutes les sources
privées, IPv6 comprise, ou une liste vide avec « tous les réseaux ».

## Autorisations

`org.nethserver.authorizations` vaut
`node:fwadm cluster:reader traefik@any:fulladm samba@any:reader`.

- `node:fwadm` : les règles de pare-feu.
- `cluster:reader` : `list-nodes`, pour le FQDN et l'adresse des nœuds.
- `samba@any:reader` : `get-configuration` des Samba DC, pour le realm et son adresse.
- `traefik@any:fulladm` : `set-certificate`, `set-route`, `get-route`, `delete-route` du Traefik
  de ce nœud, et `list-routes` sur le Traefik de chaque nœud.

La dernière est volontairement large. Le core conserve un seul rôle par agent, la paire
`traefik@any:reader` et `traefik@node:fulladm` n'est donc pas fiable : l'un ou l'autre label
pouvait l'emporter, et `set-certificate` recevait un 403. Le coût est l'administration des routes
et des certificats sur chaque Traefik.

## Actions et événements

| Action | Rôle |
| --- | --- |
| `configure-module` | Paramètres. Étapes : `05validate`, `07certificate`, `08route`, `10configure`, `12cluster_names`, `15local_names`, `20firewall`, `80start_services` |
| `get-configuration` | Paramètres, adresses du nœud avec l'état des ports 53 et 853 |
| `get-local-names`, `set-local-names` | Domaines et enregistrements, la liste complète à chaque fois |
| `get-forwards`, `set-forwards` | Redirections, la liste complète à chaque fois |
| `get-cluster-names`, `set-cluster-names` | Lignes du cluster, exclusions, remplacements de nœuds, interrupteur de remplissage automatique |
| `get-health` | Santé du conteneur, DNSSEC, port 53 sortant, serveurs TLS en amont, certificat |
| `get-statistics` | Compteurs de `unbound-control stats_noreset` |
| `lookup`, `flush-cache` | Page Outils |
| `restore-module`, `clone-module` | Voir [État](#état) |

Événements : `hosts-changed`, `fqdn-changed`, `module-removed`, `service-ldap-changed`
actualisent les noms du cluster.
`certificate-changed` recharge le certificat DoT.

La première version n'a pas de migration : `dns.json` commence à la version 1.

## Tests

- `unit-tests/` contient les tests pytest de `imageroot/pypkg`, le compilateur en premier, et de
  `unbound/unbound.conf`. `AGENTS.md` donne la commande.
- `tests/` contient la suite Robot Framework, découpée par domaine, exécutée sur un nœud par
  l'infrastructure de test NS8.
  La CI l'exécute dans deux scénarios : `install` installe l'image testée, et `update` installe la
  dernière version publiée, puis la met à jour vers cette image.
