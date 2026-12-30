# ns8-unbound

[English](README.md) · **Français** · [Español](README.es.md) · [Italiano](README.it.md) · [Deutsch](README.de.md)

Résolveur DNS récursif privé avec validation DNSSEC pour [NethServer 8](https://github.com/NethServer/ns8-core).

Le module exécute [Unbound](https://nlnetlabs.nl/projects/unbound/) dans un pod Podman rootless. Il ne bloque pas la publicité. Il répond pour vos noms locaux, redirige les domaines de votre choix vers d'autres serveurs DNS, ajoute les noms du cluster, et peut servir le DNS over TLS et le DNS over HTTPS.

## Documentation

- [Guide de l'administrateur](docs/fr/admin-guide.md) : installation, paramètres, noms locaux, redirection, DoT et DoH, outils, sauvegarde.
- [Guide des clients](docs/fr/client-guide.md) : configurer les appareils, DHCP, DoT et DoH.
- [Architecture](docs/fr/architecture.md) : le fonctionnement interne du module.

## Installation

Exécutez une seule instance par nœud. `add-module` n'en bloque pas une seconde, mais le port 53
l'empêchera. Instanciez le module avec :

    add-module ghcr.io/stephdl/unbound:latest 1

La commande renvoie le nom de l'instance. Exemple :

    {"module_id": "unbound1", "image_name": "unbound", "image_url": "ghcr.io/stephdl/unbound:latest"}

Le module est installé désactivé. Ouvrez sa page Paramètres, choisissez l'adresse d'écoute et activez le résolveur. Voir le [guide de l'administrateur](docs/fr/admin-guide.md#paramètres).

## Désinstallation

    remove-module --no-preserve unbound1

## Liste de contrôle de publication

- Comparez `unbound/unbound.conf`, `unbound/entrypoint.sh` et le contrôle de santé `drill` de `imageroot/systemd/user/unbound-server.service` avec [stephdl/ns8-pihole](https://github.com/stephdl/ns8-pihole). Ils doivent correspondre, sauf pour les parties propres à chaque module : le commentaire d'en-tête, la ligne `interface` (`0.0.0.0@53` ici, `127.0.0.1@5335` dans Pi-hole), `tls-cert-bundle`, les deux lignes `include:`, la ligne `install-tls` de `entrypoint.sh` et le port du contrôle de santé.

## Exécuter les tests en local

Ce module utilise l'infrastructure de test standard de NS8. Pour savoir comment exécuter la suite de tests en local, consultez la section [Running tests locally](https://github.com/NethServer/ns8-github-actions/blob/v1/README.md#running-tests-locally) (en anglais) du README de ns8-github-actions.

## Traductions

L'interface est traduite en anglais, français, italien, allemand, espagnol, portugais, portugais
du Brésil, basque, arabe, tamoul et ukrainien, dans `ui/public/i18n/<lang>/translation.json`.
Ce README et les pages de `docs/` sont traduits en français, espagnol, italien et allemand, dans
`README.<lang>.md` et `docs/<lang>/`.
