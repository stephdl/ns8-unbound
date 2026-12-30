# ns8-unbound

[English](README.md) · [Français](README.fr.md) · [Español](README.es.md) · **Italiano** · [Deutsch](README.de.md)

Resolver DNS ricorsivo privato con validazione DNSSEC per
[NethServer 8](https://github.com/NethServer/ns8-core).

Il modulo esegue [Unbound](https://nlnetlabs.nl/projects/unbound/) in un pod Podman rootless. Non
blocca la pubblicità. Risponde per i nomi locali, inoltra i domini scelti ad altri server DNS,
inserisce automaticamente i nomi del cluster e può servire DNS over TLS e DNS over HTTPS.

## Documentazione

- [Guida per l'amministratore](docs/it/admin-guide.md): installazione, impostazioni, nomi locali,
  inoltro, DoT e DoH, strumenti, backup.
- [Guida per i client](docs/it/client-guide.md): configurare i dispositivi, DHCP, DoT e DoH.
- [Architettura](docs/it/architecture.md): come funziona il modulo al suo interno.

## Installazione

Eseguire un'istanza per nodo. `add-module` non impedisce di crearne una seconda, ma la porta 53
sì. Creare l'istanza del modulo con:

    add-module ghcr.io/stephdl/unbound:latest 1

L'output del comando restituisce il nome dell'istanza. Esempio:

    {"module_id": "unbound1", "image_name": "unbound", "image_url": "ghcr.io/stephdl/unbound:latest"}

Il modulo viene installato disabilitato. Aprire la sua pagina Impostazioni, scegliere
l'indirizzo di ascolto e abilitare il resolver. Vedere la
[guida per l'amministratore](docs/it/admin-guide.md#impostazioni).

## Disinstallazione

    remove-module --no-preserve unbound1

## Checklist di rilascio

- Confrontare `unbound/unbound.conf`, `unbound/entrypoint.sh` e l'health check `drill` di
  `imageroot/systemd/user/unbound-server.service` con
  [stephdl/ns8-pihole](https://github.com/stephdl/ns8-pihole). Devono corrispondere, tranne le
  parti che servono a ciascun modulo: il commento di intestazione, la riga `interface`
  (`0.0.0.0@53` qui, `127.0.0.1@5335` in Pi-hole), `tls-cert-bundle`, le due righe `include:`,
  la riga `install-tls` di `entrypoint.sh` e la porta dell'health check.

## Eseguire i test in locale

Questo modulo usa l'infrastruttura di test standard di NS8. Per le istruzioni su come eseguire la
suite di test in locale, consultare la sezione
[Running tests locally](https://github.com/NethServer/ns8-github-actions/blob/v1/README.md#running-tests-locally)
del README di ns8-github-actions (in inglese).

## Traduzioni

La UI è tradotta in inglese, francese, italiano, tedesco, spagnolo, portoghese, portoghese
brasiliano, basco, arabo, tamil e ucraino, in `ui/public/i18n/<lang>/translation.json`. Questo
README e le pagine di `docs/` sono tradotti in francese, spagnolo, italiano e tedesco, in
`README.<lang>.md` e `docs/<lang>/`.
