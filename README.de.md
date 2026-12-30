# ns8-unbound

[English](README.md) · [Français](README.fr.md) · [Español](README.es.md) · [Italiano](README.it.md) · **Deutsch**

Privater rekursiver DNS-Resolver mit DNSSEC-Validierung für [NethServer 8](https://github.com/NethServer/ns8-core).

Das Modul führt [Unbound](https://nlnetlabs.nl/projects/unbound/) in einem rootless Podman-Pod aus. Es blockiert keine Werbung. Es beantwortet Ihre lokalen Namen, leitet ausgewählte Domains an andere DNS-Server weiter, übernimmt die Namen des Clusters und kann DNS über TLS und DNS über HTTPS bereitstellen.

## Dokumentation

- [Administratorhandbuch](docs/de/admin-guide.md): Installation, Einstellungen, lokale Namen, Weiterleitung, DoT und DoH, Werkzeuge, Backup.
- [Client-Anleitung](docs/de/client-guide.md): Einrichtung der Geräte, DHCP, DoT und DoH.
- [Architektur](docs/de/architecture.md): wie das Modul intern funktioniert.

## Installation

Betreiben Sie eine Instanz pro Knoten. `add-module` verhindert keine zweite, Port 53 aber schon. Instanziieren
Sie das Modul mit:

    add-module ghcr.io/stephdl/unbound:latest 1

Die Ausgabe des Befehls liefert den Namen der Instanz. Beispiel:

    {"module_id": "unbound1", "image_name": "unbound", "image_url": "ghcr.io/stephdl/unbound:latest"}

Das Modul wird deaktiviert installiert. Öffnen Sie seine Seite Einstellungen, wählen Sie die Abhöradresse und aktivieren Sie den Resolver. Siehe das [Administratorhandbuch](docs/de/admin-guide.md#einstellungen).

## Deinstallation

    remove-module --no-preserve unbound1

## Checkliste für Releases

- Vergleichen Sie `unbound/unbound.conf`, `unbound/entrypoint.sh` und die `drill`-Zustandsprüfung von `imageroot/systemd/user/unbound-server.service` mit [stephdl/ns8-pihole](https://github.com/stephdl/ns8-pihole). Sie müssen übereinstimmen, abgesehen von den Teilen, die das jeweilige Modul braucht: dem Kommentar im Kopf, der Zeile `interface` (`0.0.0.0@53` hier, `127.0.0.1@5335` in Pi-hole), `tls-cert-bundle`, den beiden `include:`-Zeilen, der Zeile `install-tls` von `entrypoint.sh` und dem Port der Zustandsprüfung.

## Tests lokal ausführen

Dieses Modul nutzt die Standard-Testinfrastruktur von NS8. Wie Sie die Testsuite lokal ausführen, steht im Abschnitt [Tests lokal ausführen](https://github.com/NethServer/ns8-github-actions/blob/v1/README.md#running-tests-locally) (auf Englisch) der README von ns8-github-actions.

## Übersetzungen

Die UI ist in `ui/public/i18n/<lang>/translation.json` auf Englisch, Französisch, Italienisch,
Deutsch, Spanisch, Portugiesisch, brasilianisches Portugiesisch, Baskisch, Arabisch, Tamil und
Ukrainisch übersetzt.
Dieses README und die Seiten in `docs/` sind auf Französisch, Spanisch, Italienisch und Deutsch
übersetzt, in `README.<lang>.md` und `docs/<lang>/`.
