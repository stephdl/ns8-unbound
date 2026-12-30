# Guide des clients

[English](../client-guide.md) · **Français** · [Español](../es/client-guide.md) · [Italiano](../it/client-guide.md) · [Deutsch](../de/client-guide.md)

Ce guide s'adresse à la personne qui configure le réseau et les appareils : le routeur, les
ordinateurs et les téléphones. L'administrateur de NS8 vous donne l'adresse du résolveur et, s'il
l'a activé, le nom d'hôte pour le DNS over TLS et le DNS over HTTPS. La page État du module
affiche ces valeurs sous **Configurez vos appareils**.

Les exemples utilisent l'adresse `192.0.2.10` et le nom d'hôte `dns.example.org`.

## Comment un appareil utilise le résolveur

Un appareil demande à son serveur DNS l'adresse de chaque nom. Si ce serveur est le résolveur, il
répond depuis son cache, à partir des noms locaux de votre réseau, ou en interrogeant lui-même
Internet. Il vérifie les signatures DNSSEC au passage. Un nom dont la signature est cassée
n'obtient pas de réponse. Il ne bloque pas la publicité.

Le résolveur connaît aussi les noms de votre réseau que l'administrateur a ajoutés, comme
`nas.home.arpa`, et les noms d'hôte du cluster NS8.

## Le routeur

Le mieux est de configurer le résolveur une seule fois dans le routeur. Chaque appareil le reçoit
alors avec son adresse, sans rien à changer sur l'appareil.

1. Ouvrez la page d'administration de votre routeur.
2. Trouvez les paramètres DHCP ou LAN.
3. Définissez le premier serveur DNS à `192.0.2.10`. Laissez le second vide si possible. Un
   appareil peut utiliser l'un ou l'autre, et un second serveur public contournerait vos noms
   locaux.
4. Enregistrez. Les appareils reçoivent le nouveau serveur DNS quand ils renouvellent leur
   adresse. Déconnectez-les puis reconnectez-les, ou redémarrez-les, pour l'appliquer tout de
   suite.

Certains routeurs de fournisseurs d'accès à Internet ne vous laissent pas changer le serveur DNS
qu'ils distribuent. Désactivez alors le serveur DHCP du routeur et utilisez un autre serveur DHCP,
ou définissez l'adresse sur chaque appareil comme ci-dessous.

Si vous utilisez un domaine Active Directory, le contrôleur de domaine est le serveur DNS des
ordinateurs du domaine. L'administrateur définit le résolveur comme redirecteur du contrôleur. Ne
modifiez pas ces ordinateurs.

### Réseaux privés uniquement

Par défaut, le résolveur ne répond qu'aux adresses privées : `10.0.0.0/8`, `172.16.0.0/12`,
`192.168.0.0/16` et `100.64.0.0/10`. DoH accepte aussi les plages IPv6 privées `fc00::/7` et
`fe80::/10`. Un appareil hors de ces plages, par exemple un téléphone en données mobiles,
n'obtient aucune réponse sur le port 53, sauf si l'administrateur a ouvert le résolveur à tous les
réseaux.

## Un seul appareil

Utilisez cette méthode quand vous ne pouvez pas modifier le routeur.

### Windows

1. Ouvrez **Settings > Network and internet** (Paramètres > Réseau et Internet), puis votre
   connexion, puis **Hardware properties** (Propriétés du matériel).
2. À côté de **DNS server assignment** (Attribution du serveur DNS), cliquez sur **Edit**
   (Modifier) et choisissez **Manual** (Manuel).
3. Activez **IPv4** et saisissez `192.0.2.10` comme **Preferred DNS** (DNS préféré). Laissez
   **Alternate DNS** (DNS auxiliaire) vide.
4. Enregistrez.

### Linux avec NetworkManager

Remplacez `"Wired connection 1"` par le nom de votre connexion, donné par
`nmcli connection show` :

```sh
nmcli connection modify "Wired connection 1" ipv4.dns 192.0.2.10 ipv4.ignore-auto-dns yes
nmcli connection up "Wired connection 1"
```

### Linux avec systemd-resolved

Définissez le serveur dans `/etc/systemd/resolved.conf` :

```ini
[Resolve]
DNS=192.0.2.10
```

Puis redémarrez le résolveur :

```sh
sudo systemctl restart systemd-resolved
```

### macOS

1. Ouvrez **System Settings > Network** (Réglages Système > Réseau), puis votre connexion, puis
   **Details** (Détails).
2. Ouvrez **DNS**, retirez les serveurs de la liste, ajoutez `192.0.2.10`, et cliquez sur **OK**.

### IPv6

Si votre réseau fournit des adresses IPv6, le routeur peut aussi distribuer un serveur DNS IPv6.
Les appareils peuvent alors l'interroger au lieu du résolveur. Désactivez le serveur DNS IPv6 du
routeur. Le résolveur ne répond que sur une adresse IPv4.

## DNS over TLS

Utilisez le DNS over TLS (DoT) pour les appareils qui quittent le réseau local, comme les
téléphones en données mobiles ou les portables sur d'autres réseaux. Les requêtes sont chiffrées
et atteignent le résolveur sur le port 853.

L'administrateur doit d'abord l'activer. Il faut un nom d'hôte avec un certificat Let's Encrypt,
et ce nom d'hôte doit atteindre le port 853 de l'adresse d'écoute, directement ou via une
redirection NAT du routeur. Pour les appareils hors de vos réseaux privés, l'administrateur doit
aussi ouvrir le résolveur à tous les réseaux. Demandez-le-lui.

Le client doit utiliser le nom d'hôte, par exemple `dns.example.org`. C'est le nom que l'appareil
vérifie dans le certificat. Une adresse IP ne fonctionne pas.

### Android

Android 9 et les versions suivantes ont un DNS privé. Ouvrez les paramètres réseau, trouvez
**Private DNS** (DNS privé), choisissez **Private DNS provider hostname** (nom d'hôte du
fournisseur DNS privé), et saisissez `dns.example.org`. Les noms des menus changent d'un
fabricant à l'autre. Sur beaucoup de téléphones, le réglage se trouve sous
**Settings > Network and internet** (Paramètres > Réseau et Internet).

Le mode par nom d'hôte est strict. Si le serveur est injoignable ou si le certificat est refusé,
le téléphone n'a pas de DNS sur ce réseau. Si les noms ne sont plus résolus, remettez Private DNS
sur **Automatic** (Automatique).

### iOS et macOS

Il faut iOS 14 ou macOS 11, ou une version plus récente. Il n'existe pas de réglage simple pour le
DoT. Utilisez un profil de configuration avec une charge utile de réglages DNS. Enregistrez ceci
sous le nom `dns-dot.mobileconfig`, et remplacez le nom d'hôte et les UUID :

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

Envoyez le fichier à l'appareil et installez-le depuis les réglages des profils. Activez ensuite le
réglage DNS sous **Settings > General > VPN & Device Management > DNS** (Réglages > Général > VPN
et gestion de l'appareil > DNS) sous iOS, ou dans **System Settings** (Réglages Système) sous
macOS.

### Linux avec systemd-resolved

Dans `/etc/systemd/resolved.conf`, ou dans un fichier complémentaire (drop-in), écrivez
l'adresse, puis `#` et le nom d'hôte :

```ini
[Resolve]
DNS=192.0.2.10#dns.example.org
DNSOverTLS=yes
```

Puis redémarrez le résolveur :

```sh
sudo systemctl restart systemd-resolved
```

En dehors du réseau local, l'adresse doit être une adresse qui atteint le port 853 du résolveur,
par exemple une adresse publique avec une redirection de port sur votre routeur. Un portable qui
passe du LAN à l'extérieur a besoin d'un routeur avec NAT loopback sur le LAN, sinon le DNS y
échoue. Une autre solution est de configurer le DoT par connexion au lieu du fichier global.

### Windows

Le DoT n'est pas fiable sous Windows. Utilisez DoH sous Windows, ou configurez le routeur.
Windows 11 propose DoH dans **Settings > Network & internet** (Paramètres > Réseau et Internet),
dans les paramètres DNS de la connexion : définissez l'adresse du résolveur comme serveur DNS,
choisissez **On (manual template)** (Activé, modèle manuel) et collez l'URL DoH. Sur les versions
plus anciennes de Windows, utilisez DoH dans le navigateur, voir
[Chrome, Edge et Brave](#chrome-edge-et-brave).

### Vérifier le DNS over TLS

Demandez un nom avec un outil qui parle DoT. `kdig` est fourni par le paquet `knot-dnsutils` :

```sh
kdig +tls-ca +tls-hostname=dns.example.org @dns.example.org example.org
```

Vous obtenez une réponse. La commande échoue si le certificat ne correspond pas au nom, ce que les
téléphones vérifient aussi.

## DNS over HTTPS

Utilisez le DNS over HTTPS (DoH) dans un navigateur ou un système qui demande une URL. Les
requêtes ressemblent à du trafic web sur le port 443. L'administrateur doit d'abord l'activer. Il
faut un nom d'hôte avec un certificat Let's Encrypt, et ce nom d'hôte doit atteindre le port 443
du nœud NS8. Pour les appareils hors de vos réseaux privés, l'administrateur doit aussi ouvrir le
résolveur à tous les réseaux. L'URL est :

```
https://dns.example.org/dns-query
```

Copiez-la depuis la page État.

### Firefox

1. Ouvrez **Paramètres > Vie privée et sécurité**.
2. Sous **DNS via HTTPS**, choisissez **Protection maximale** ou **Protection renforcée**.
3. Choisissez **Personnalisé** comme fournisseur et collez l'URL.

### Chrome, Edge et Brave

1. Ouvrez les paramètres et cherchez **Secure DNS** (DNS sécurisé). Dans Chrome, le réglage se
   trouve sous **Privacy and security > Security** (Confidentialité et sécurité > Sécurité).
2. Activez **Use secure DNS** (Utiliser un DNS sécurisé) et choisissez **With: Custom** (Avec :
   personnalisé).
3. Collez l'URL.

### iOS et macOS

Utilisez le profil de la section DoT, et changez le protocole et l'adresse :

```xml
<key>DNSProtocol</key><string>HTTPS</string>
<key>ServerURL</key><string>https://dns.example.org/dns-query</string>
```

### Vérifier le DNS over HTTPS

```sh
curl -s -o /dev/null -w '%{http_code} %{content_type}\n' -H 'accept: application/dns-message' \
  'https://dns.example.org/dns-query?dns=AAABAAABAAAAAAAAA3d3dwdleGFtcGxlA29yZwAAAQAB'
```

`200 application/dns-message` signifie que la route fonctionne. Un `403` signifie que votre
adresse n'est pas autorisée : l'administrateur doit ouvrir le résolveur à tous les réseaux pour
les clients hors des réseaux privés.

## Vérifier que cela fonctionne

Depuis l'appareil, demandez un nom :

```sh
nslookup example.org
```

La ligne du serveur en haut doit afficher `192.0.2.10`. Demandez ensuite un nom de votre réseau,
si l'administrateur en a ajouté un :

```sh
nslookup nas.home.arpa
```

La réponse est l'adresse indiquée par l'administrateur. Pour vérifier la validation DNSSEC,
demandez un nom dont la signature est cassée :

```sh
nslookup dnssec-failed.org
```

La requête doit échouer. Une adresse réelle signifie que l'appareil n'utilise pas ce résolveur.

Les navigateurs peuvent contourner le résolveur avec leur propre DNS sécurisé. Désactivez-le dans
les paramètres de confidentialité du navigateur, ou dirigez-le vers l'URL DoH ci-dessus.

## Un nom n'est pas résolu

- Un nom de votre réseau n'est pas résolu : demandez à l'administrateur de vérifier les pages
  **Noms locaux** et **Redirection**. La page **Outils** permet de rechercher le nom et montre
  d'où vient la réponse.
- Un site a changé et votre appareil affiche toujours l'ancienne adresse : videz le cache de
  l'appareil. L'administrateur peut vider le cache du résolveur dans la page Outils.

```sh
ipconfig /flushdns                  # Windows
resolvectl flush-caches             # Linux
sudo dscacheutil -flushcache        # macOS
```
