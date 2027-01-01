<div align="center">

[English](README.md) · **Français**

<picture>
<source media="(prefers-color-scheme: dark)" srcset="docs/fr/hero-dark.png">
<img src="docs/fr/hero.png" width="860" alt="Vela : l’encoche d’un Mac, ouverte sur les dernières copies en cartes">
</picture>

### Ton presse-papiers, tes fichiers et tes outils,<br>réunis dans l’encoche de ton Mac.

Survole l’encoche pour retrouver ce que tu as copié, capturé ou mis de côté.<br>
Éloigne le pointeur, et elle redevient une simple encoche.

[![Télécharger pour macOS](https://img.shields.io/badge/T%C3%A9l%C3%A9charger%20pour%20macOS-343943?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/ysslgg/Vela/releases/latest)

[![Dernière version](https://img.shields.io/github/v/release/ysslgg/Vela?label=version&color=343943)](https://github.com/ysslgg/Vela/releases/latest)
![Nécessite macOS 14 ou plus récent](https://img.shields.io/badge/macOS-14%2B-343943)
![Compatible avec les puces Apple et Intel](https://img.shields.io/badge/puces%20Apple%20%7C%20Intel-343943)

<sub>Gratuit pour un usage personnel · Sans compte · Marche aussi sur un Mac sans encoche</sub>

</div>

> [!NOTE]
> **Vela est le nouveau nom de NotchLoft**, et la [mise à jour](#passer-de-notchloft-à-vela) gardera toutes tes données. Jusqu’à la première version sous ce nom, le téléchargement contient **NotchLoft 4.0.0** : la même app, avec l’ancien nom et l’ancienne icône. [Guide de la 4.0.0](https://github.com/ysslgg/Vela/blob/v4.0.0/README.fr.md)

## Ce que fait Vela

**Tu as copié quelque chose il y a une heure ?** Appuie sur **⌃⌘V** dans n’importe quelle app, tape un mot, puis Retour pour le coller. Vela garde tes textes, liens, images, couleurs et fichiers, et [retrouve même le texte d’une image](docs/guide.fr.md#historique-du-presse-papiers).

<table>
<tr>
<td width="50%" valign="top">
<h4><a href="docs/guide.fr.md#étendoir-à-captures">Tes captures, prêtes à glisser</a></h4>
<p>Tes dernières captures t’attendent dans l’encoche. Glisse-en une dans un message et continue.</p>
<img src="docs/fr/shelf.png" alt="L’étendoir avec les captures du jour sous forme de cartes">
</td>
<td width="50%" valign="top">
<h4><a href="docs/guide.fr.md#dépôt-de-fichiers">Un endroit où poser tes fichiers</a></h4>
<p>Dépose des fichiers dans l’encoche, change d’app, puis ressors-les tous ensemble.</p>
<img src="docs/fr/files.png" alt="Le dépôt de fichiers contenant un PDF, deux images et un fichier texte">
</td>
</tr>
<tr>
<td width="50%" valign="top">
<h4><a href="docs/guide.fr.md#agents-ia">Tes agents IA d’un coup d’œil</a></h4>
<p>Vois quand Claude Code ou Codex travaille, a besoin de toi ou a fini.</p>
<img src="docs/fr/agents.png" alt="La page Agents IA : Claude Code travaille, Codex attend une autorisation">
</td>
<td width="50%" valign="top">
<h4><a href="docs/guide.fr.md#batterie-et-système">L’état de ton Mac</a></h4>
<p>Batterie, vitesse de charge, processeur, mémoire et disque, en un survol.</p>
<img src="docs/fr/system.png" alt="La batterie en grand, au-dessus du processeur, de la mémoire, de la pression mémoire et du disque">
</td>
</tr>
</table>

Vela a aussi un [convertisseur de fichiers](docs/guide.fr.md#convertisseur-de-fichiers), un [minuteur Pomodoro](docs/guide.fr.md#minuteur-pomodoro), une [bibliothèque](docs/guide.fr.md#bibliothèque) pour tout ton historique et de [brèves annonces](docs/guide.fr.md#annonces-dans-lencoche) quand un téléchargement se termine ou que la batterie faiblit. Tu peux désactiver ce qui ne te sert pas.

**[Lire le guide complet →](docs/guide.fr.md)**

## Deux styles, deux icônes

Choisis **Premium Minimal** ou **Liquid Glass** pour l’interface, et l’icône que tu préfères pour aller avec.

<table>
<tr>
<td align="center"><img src="docs/icon-premium-minimal.png" width="128" alt="Icône noire avec un V argenté"><br><strong>Premium&nbsp;Minimal</strong></td>
<td align="center"><img src="docs/icon-liquid-glass.png" width="128" alt="Icône claire et translucide avec un V en verre"><br><strong>Liquid Glass</strong></td>
</tr>
</table>

## Installation

Il te faut macOS 14 Sonoma ou plus récent, sur puce Apple ou Intel.

1. Télécharge le DMG de la [dernière version](https://github.com/ysslgg/Vela/releases/latest).
2. Ouvre-le et glisse **Vela** (**NotchLoft** dans la 4.0.0) dans **Applications**.
3. Ouvre Vela. Si macOS le bloque, consulte [Premier lancement](#premier-lancement).
4. Suis le tutoriel d’une minute, puis survole l’encoche.

Les réglages de Vela sont dans la barre des menus, sous son icône. L’interface est en anglais par défaut : pour la passer en français, ouvre **Opening & appearance → Language**. Vela ne demande que les [autorisations](docs/guide.fr.md#autorisations) utiles aux fonctions que tu utilises.

### Premier lancement

Vela n’est pas notarisé : Apple n’a pas soumis l’app à ses contrôles automatiques contre les logiciels malveillants. Les versions publiées ont une signature ad hoc, qui permet à l’app de s’exécuter, mais n’identifie pas son développeur.

macOS peut donc bloquer Vela à la première ouverture. Télécharge-le uniquement depuis ce dépôt, et ne l’ouvre que si tu lui fais confiance. Pour l’autoriser sans rien changer pour les autres apps :

1. Essaie d’ouvrir Vela une fois, puis ferme l’avertissement.
2. Va dans **Réglages Système → Confidentialité et sécurité** et descends jusqu’à **Sécurité**.
3. À côté du message sur Vela, clique sur **Ouvrir quand même**, puis confirme.

Tu n’as pas besoin de désactiver Gatekeeper ni une autre protection de macOS.

## Passer de NotchLoft à Vela

Vela, c’est NotchLoft avec un nouveau nom et une nouvelle icône. Pour macOS, ce sont deux apps différentes : Vela prend donc la suite tout seul.

1. Ouvre `Vela.dmg` et glisse **Vela** dans **Applications**.
2. Ouvre Vela. Il quitte NotchLoft, puis reprend ton historique, tes favoris, tes collections, tes rappels, tes raccourcis, tes fichiers, tes statistiques et tes réglages.
3. Vela propose de mettre l’app NotchLoft à la corbeille. Tes données restent.

- macOS redemande ses autorisations, cette fois pour Vela. Si NotchLoft s’ouvrait à la connexion, réactive **Comportement → Lancer au démarrage** dans Vela.
- Les agents connectés avec la 4.0.0 le restent.
- Si tu viens de la 3.3.3 ou d’une version antérieure, l’apparence est nouvelle, dans le style **Premium Minimal**, et tout ce qui concerne les agents IA est désactivé. Tu peux changer les deux dans le menu.

Tes données passent dans `~/Library/Application Support/Vela Notch`, et un lien reste à la place de l’ancien dossier `NotchLoft`. Avant la mise à jour, tu peux copier ce dossier en lieu sûr. Pour revenir en arrière, quitte Vela et ouvre [NotchLoft 4.0.0](https://github.com/ysslgg/Vela/releases/tag/v4.0.0) ou la [3.3.3](https://github.com/ysslgg/Vela/releases/tag/v3.3.3) : grâce au lien, les deux retrouvent le même historique. Seuls les réglages changés dans Vela ne suivent pas. Avant de revenir à la 3.3.3, déconnecte tes agents, car elle ne sait pas le faire.

## Confidentialité

Ton historique reste sur ton Mac. Vela ne demande aucun compte et ne mesure pas ton usage. La seule requête qu’il envoie lui-même sert à chercher une mise à jour sur GitHub, et tu peux la désactiver.

Il essaie de laisser hors de l’historique enregistré les mots de passe, numéros de carte et clés, mais cette détection peut en manquer. Le guide détaille [ce qui est enregistré](docs/guide.fr.md#ce-quil-enregistre), [le traitement des contenus sensibles](docs/guide.fr.md#contenus-sensibles) et [ce qui passe par le réseau](docs/guide.fr.md#réseau).

## Licence

Vela est un logiciel propriétaire, gratuit pour un usage personnel et non commercial. Son code source est public, mais pas open source : redistribuer, modifier ou vendre Vela demande l’autorisation écrite de l’auteur. Voir la [licence](LICENSE).

---

[Guide complet](docs/guide.fr.md) · [Journal des versions](CHANGELOG.fr.md) · [Limites](docs/guide.fr.md#limites)
