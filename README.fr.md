<div align="center">

[English](README.md) · **Français**

<img src="docs/banner.png" width="760" alt="Vela">

**Ton presse-papiers, tes fichiers et tes outils,<br>réunis dans l’encoche de ton Mac.**

Survole l’encoche pour retrouver tes copies récentes, tes dernières captures et les fichiers mis de côté.<br>
Éloigne le pointeur, et elle redevient une simple encoche.

[![Dernière version pour macOS](https://img.shields.io/badge/T%C3%A9l%C3%A9charger%20pour%20macOS-343943?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/ysslgg/Vela/releases/latest)

[![Dernière version](https://img.shields.io/github/v/release/ysslgg/Vela?label=version&color=343943)](https://github.com/ysslgg/Vela/releases/latest)
[![Nombre de téléchargements](https://img.shields.io/github/downloads/ysslgg/Vela/total?label=t%C3%A9l%C3%A9chargements&color=343943)](https://github.com/ysslgg/Vela/releases)
![Nécessite macOS 14 ou plus récent](https://img.shields.io/badge/macOS-14%2B-343943)
![Compatible avec les puces Apple et Intel](https://img.shields.io/badge/puces%20Apple%20%7C%20Intel-343943)

<img src="docs/fr/clipboard.png" width="700" alt="Vela ouvert sous l’encoche : un champ de recherche, des filtres, et des cartes pour une couleur, un lien, une image et un texte copiés">

<sub>Vela est le nouveau nom de NotchLoft. <a href="#passer-de-notchloft-à-vela">La mise à jour garde toutes tes données</a>.</sub>

</div>

## En bref

| Fonction | Ce qu’elle apporte |
| --- | --- |
| **[Historique du presse-papiers](#historique-du-presse-papiers)** | Tout ce que tu copies, en cartes à chercher, coller et ranger |
| **[Bibliothèque](#bibliothèque)** | Tout l’historique dans une fenêtre, avec des collections et des filtres |
| **[Étendoir, dépôt et convertisseur](#étendoir-à-captures)** | Des captures et des fichiers à glisser où tu en as besoin |
| **[Batterie et système](#batterie-et-système)** | Batterie, vitesse de charge, processeur, mémoire et disque |
| **[Minuteur Pomodoro](#minuteur-pomodoro)** | Des sessions de concentration, des pauses et le bilan de ta semaine |
| **[Agents IA](#agents-ia)** | Ce que font Claude Code et Codex, et ce qu’il reste de ton quota Codex |
| **[Deux styles, deux icônes](#à-ta-façon)** | Premium Minimal ou Liquid Glass, à combiner comme tu veux |
| **[Confidentialité](#confidentialité)** | Ni compte ni mesure d’audience, et tes clips restent sur ton Mac |

## Installation

> Ce guide présente Vela. Si tu télécharges **NotchLoft 4.0.0**, suis le [guide de cette version](https://github.com/ysslgg/Vela/blob/v4.0.0/README.fr.md#installation).

**Configuration requise :** macOS 14 Sonoma ou plus récent, sur puce Apple ou Intel. Sur un Mac sans encoche, place le pointeur en haut de l’écran, au centre : Vela en dessine une, puis la masque quand il n’a rien à montrer.

1. Télécharge [le DMG de la dernière version publiée](https://github.com/ysslgg/Vela/releases/latest).
2. Ouvre-le et glisse **Vela** dans **Applications**.
3. Ouvre Vela. Si macOS le bloque, consulte [Premier lancement](#premier-lancement).
4. Suis le tutoriel d’une minute, puis survole l’encoche.

Tu utilises déjà NotchLoft ? Va à [Passer de NotchLoft à Vela](#passer-de-notchloft-à-vela).

Vela n’apparaît dans le Dock que lorsqu’une de ses fenêtres est ouverte. Accède aux réglages depuis l’icône de Vela dans la barre des menus. L’interface est en anglais par défaut : pour la passer en français, ouvre **Opening & appearance → Language**.

### Premier lancement

Vela n’est pas notarisé : Apple n’a pas soumis l’app à ses contrôles automatiques contre les logiciels malveillants. Les versions publiées ont une signature ad hoc, qui permet à l’app de s’exécuter, mais n’identifie pas son développeur.

macOS peut donc bloquer Vela à la première ouverture. Télécharge-le uniquement depuis ce dépôt, et ne l’ouvre que si tu lui fais confiance. Pour l’autoriser sans rien changer pour les autres apps :

1. Essaie d’ouvrir Vela une fois, puis ferme l’avertissement.
2. Va dans **Réglages Système → Confidentialité et sécurité** et descends jusqu’à **Sécurité**.
3. À côté du message sur Vela, clique sur **Ouvrir quand même**, puis confirme.

Tu n’as pas besoin de désactiver Gatekeeper ni une autre protection de macOS.

### Autorisations

Accorde uniquement les autorisations nécessaires aux fonctionnalités que tu utilises : les autres continuent de fonctionner. Pour vérifier les cinq premières à tout moment, clique sur l’icône de la barre des menus, puis sur **Autorisations**. Leur nom peut varier légèrement selon la version de macOS.

| Autorisation | À quoi elle sert |
| --- | --- |
| **Accessibilité** | Coller directement dans l’app en cours, utiliser les raccourcis de texte et mesurer la place libre dans la barre des menus pour le minuteur Pomodoro. Sans elle, un clic sur un clip le copie seulement, et tu fais ⌘V toi-même. |
| **Surveillance de la saisie** | Repérer le moment où tu tapes un raccourci de texte comme `;salut`. |
| **Enregistrement de l’écran** | Copier le texte d’une zone de l’écran que tu sélectionnes. |
| **Notifications** | Afficher les rappels sur les clips, et les alertes de quota si tu les actives. |
| **Dossier des captures** (Bureau par défaut) | Afficher tes captures et enregistrements d’écran dans l’étendoir. |
| **Dossier Téléchargements** | Annoncer la fin des téléchargements. |

Si Vela n’apparaît pas dans la liste Accessibilité, Surveillance de la saisie ou Enregistrement de l’écran, clique sur la loupe dans sa fenêtre **Autorisations** pour afficher l’app dans le Finder, puis glisse-la dans la liste. Certaines listes ont aussi un bouton **+**.

Une signature ad hoc change à chaque version : macOS peut donc considérer une mise à jour comme une autre app et redemander ces autorisations.

## Fonctionnalités

### Historique du presse-papiers

Vela transforme en cartes le texte, les liens, le code, les couleurs, les images et les fichiers que tu copies, avec l’heure et l’app d’origine. [Certains contenus sont exclus](#contenus-sensibles), et tu peux fixer tes propres limites.

- **Colle en un clic** dans l’app en cours, ou glisse la carte où tu veux. Si tu préfères, le clic peut seulement copier.
- **Recherche dans ton historique**, y compris dans le nom des apps et le texte trouvé dans les images.
- **Affiche un aperçu agrandi** de n’importe quel clip sous l’encoche. Les couleurs indiquent leurs valeurs HEX, RGB, CMYK et HSL.
- **Range tes clips** avec les favoris, les collections et les filtres par type ou par app.
- **Combine plusieurs clips** : ⌘-clic sur les cartes, puis colle-les d’un coup.
- **Change le format** en copiant : texte brut, MAJUSCULES, minuscules ou Majuscule À Chaque Mot.
- **Crée de nouveaux clips** : prends une couleur à l’écran, copie le texte d’une zone de l’écran ou écris une note rapide.
- **Programme un rappel** sur un clip, à une heure précise ou à ton retour dans son app d’origine.
- **Fais le ménage** clip par clip, ou efface tout l’historique, avec ou sans tes favoris. Vela te dit d’abord ce qui part et ce qui reste.

L’historique garde tes 500 clips les plus récents. Les favoris et les clips qui ont une collection, un raccourci de texte ou un rappel ne comptent pas dans cette limite. Tu peux aussi fixer une taille maximale pour les images et les fichiers, ou les ignorer complètement.

### Collage rapide et raccourcis

Appuie sur **⌃⌘V** dans n’importe quelle app pour ouvrir l’encoche, prête pour une recherche, sans quitter le clavier.

| Raccourci | Action |
| --- | --- |
| ← → | Choisir un clip |
| Espace | Afficher l’aperçu, tant que la recherche est vide |
| ↩ | Coller |
| ⇧↩ | Coller en texte brut |
| ⌘⌫ | Supprimer |
| Échap | Fermer |
| ⌃⌘1 à ⌃⌘9, puis ⌃⌘0 | Coller l’un de tes 10 clips les plus récents, sans ouvrir l’encoche |

Tu peux choisir un autre raccourci de collage rapide dans le menu. Avec les **raccourcis de texte**, tu associes à un clip un mot comme `;salut` : il te suffit de le taper pour insérer le clip.

### Bibliothèque

Parcours tout ton historique dans une fenêtre, classé par jour, avec les collections, les types et les apps dans la barre latérale. Sélectionne un clip pour modifier son texte, lui donner un nom ou régler son raccourci de texte, ses collections et son rappel.

### Étendoir à captures

Garde tes 30 captures et enregistrements d’écran les plus récents prêts à être glissés dans n’importe quelle app. L’étendoir récupère aussi les captures copiées dans le presse-papiers (⌃⇧⌘3 et ⌃⇧⌘4).

<img src="docs/fr/shelf.png" width="640" alt="L’étendoir à captures, avec les captures du jour sous forme de cartes">

- Les nouvelles captures s’envolent vers l’encoche, qui s’ouvre un instant pour les montrer.
- Clique sur une capture pour l’ouvrir. Fais un clic droit pour copier l’image, afficher le fichier dans le Finder ou le retirer de l’étendoir seulement.
- Le bouton corbeille d’une capture met le fichier lui-même à la corbeille : il disparaît donc aussi de son dossier d’origine.
- Le bouton corbeille en haut vide l’étendoir. Tes captures restent dans leur dossier ; seules les copies faites par Vela des captures copiées dans le presse-papiers vont à la corbeille.

Effacer l’historique du presse-papiers ne touche pas à l’étendoir, et inversement. Pour effacer les deux d’un coup, utilise **Presse-papiers → Effacer l’historique et l’étendoir…**, qui garde tes favoris.

#### Captures instantanées

Normalement, macOS affiche une vignette flottante pendant quelques secondes avant d’enregistrer une capture, et l’étendoir doit attendre. Active **Captures instantanées** (icône de la barre des menus → **Outils**) pour te passer de la vignette et envoyer chaque capture directement dans l’étendoir.

> [!IMPORTANT]
> Cette option modifie un réglage global de macOS. La vignette est masquée pour toutes tes captures, et peut le rester après la fermeture ou la suppression de Vela.

L’étendoir doit être activé pour activer les **captures instantanées**. Tu peux toutefois les désactiver à tout moment, même lorsque l’étendoir est désactivé.

Pour rétablir la vignette flottante, désactive cette option ou utilise ⇧⌘5 → **Options → Afficher la vignette flottante**.

### Dépôt de fichiers

Glisse des fichiers ou des dossiers sur l’encoche pour les garder sous la main, puis récupère-les quand tu en as besoin. Le dépôt accepte jusqu’à 30 éléments. Il retient seulement leur emplacement : les fichiers eux-mêmes ne sont ni copiés ni déplacés.

### Convertisseur de fichiers

Dépose des fichiers sur l’encoche, choisis **Convertir**, puis sélectionne un format. Survole un format pour savoir à quoi il convient le mieux. Le résultat est enregistré à côté de l’original, ou dans Téléchargements si ce dossier est en lecture seule. Si le nom est déjà pris, Vela en choisit un autre.

<details>
<summary><strong>Formats pris en charge</strong></summary>

<br>

| Convertir depuis | Convertir vers |
| --- | --- |
| **Images** : PNG, JPEG, HEIC, TIFF, GIF, BMP, JPEG 2000, AVIF, WebP, ICO, ICNS, PSD, RAW d’appareil photo… | Un autre format d’image, un PDF (un par image ou un seul pour toutes) ou du texte par OCR |
| **PDF** | Une image de chaque page, du texte brut, le texte des pages numérisées par OCR ou un seul PDF qui en réunit plusieurs |
| **Audio** : WAV, AIFF, MP3, M4A, FLAC… | M4A (AAC ou Apple Lossless), WAV, AIFF, CAF, FLAC ou AAC |
| **Vidéo** : MP4, MOV, M4V… | MP4 (1080p, 720p, 480p ou HEVC), MOV, M4V, un GIF animé des 15 premières secondes, une image fixe ou la piste audio |
| **GIF animé** | MP4 |
| **Documents** : DOCX, DOC, ODT, RTF, HTML, TXT, Markdown… | DOCX, DOC, ODT, RTF, HTML, TXT ou un PDF contenant uniquement le texte |
| **Données** : JSON, plist, CSV, TSV | JSON, plist, CSV, TSV, YAML ou un tableau Markdown ou HTML, selon le fichier |
| **Fichiers, dossiers et archives** | Une archive ZIP, TAR, TAR.GZ ou TAR.BZ2, le contenu extrait d’une archive ou du texte en Base64 (fichiers seulement) |

Les formats proposés dépendent du fichier et de ta version de macOS.

Avec [ffmpeg](https://ffmpeg.org) installé (`brew install ffmpeg`), Vela peut aussi créer des fichiers MP3, OGG, OPUS, WMA, AC3, MKV, AVI, WebM, WMV, FLV, MPEG-2 et WebP. Il a également besoin de ffmpeg pour lire les fichiers OGG, MKV, AVI et WebM.

</details>

### Batterie et système

Consulte le niveau de la batterie, le temps restant, sa santé et son nombre de cycles, ainsi que l’utilisation du processeur, de la mémoire et du disque, et la pression mémoire. Choisis ce qui s’affiche en grand. Le processeur et la mémoire ont une courbe en direct sur environ 80 secondes.

<img src="docs/fr/system.png" width="640" alt="La batterie en grand, au-dessus des tuiles processeur, mémoire, pression mémoire et disque">

Quand ton Mac est branché, Vela affiche la puissance du chargeur. Pendant la charge, tu vois aussi la puissance qui entre dans la batterie, en watts, et la vitesse de charge, en pour cent par heure.

### Minuteur Pomodoro

Concentre-toi 25 minutes, puis fais une pause de 5 minutes, avec une pause de 15 minutes toutes les quatre sessions. Tu peux changer toutes ces durées et couper le son.

<img src="docs/fr/pomodoro.png" width="640" alt="Le minuteur Pomodoro, prêt à démarrer une session de concentration de 25 minutes">

- **À la fin d’une session**, une carte propose la suite : lancer la pause, prolonger de 5 minutes ou passer la pause. Si tu l’ignores, elle se réduit à une petite pastille **Prête** à côté de l’encoche, si la barre des menus a de la place.
- **Les sessions peuvent s’enchaîner automatiquement**, après un compte à rebours de 5 secondes que tu peux arrêter avec **Pas maintenant**.
- **Suis tes progrès** avec les minutes du jour, ta série de jours et un graphique des sept derniers jours.

Pendant une session, l’encoche fermée s’adapte à la place disponible dans la barre des menus pour laisser ses icônes visibles :

- **De la place des deux côtés :** la phase en cours est à gauche, le temps à droite.
- **De la place d’un seul côté :** les deux passent de ce côté.
- **Pas assez de place :** le minuteur reste masqué, mais continue. Ouvre l’encoche ou le menu pour le voir.

Vela mesure cette place grâce à l’autorisation Accessibilité. Sans elle, le minuteur peut cacher des icônes.

### Agents IA

Vois où en sont [Claude Code](https://claude.com/product/claude-code) et [Codex](https://openai.com/codex/) sans changer de fenêtre. Tout est facultatif, et rien n’est actif tant que tu ne l’as pas choisi.

<img src="docs/fr/agents.png" width="640" alt="La page Agents IA : Claude Code travaille, et Codex attend un accord. La carte de Codex montre aussi ses limites restantes et leur heure de remise à zéro">

#### Activité

Pendant qu’un agent travaille, un petit anneau tourne à côté de l’encoche fermée. Il change de forme quand l’agent attend ton accord ou une réponse, quand il a fini et quand il rencontre une erreur. La page **Agents IA** montre chaque session et depuis combien de temps elle travaille ou t’attend. Si la barre des menus n’a pas de place, l’indicateur reste masqué.

Pour connecter un agent, clique sur l’icône de la barre des menus, puis sur **Agents IA → Claude Code** ou **Codex → Connecter** :

- **Claude Code :** Vela ajoute un petit plugin dans `~/.claude/skills/notchloft`. Il ne change pas tes réglages. Ouvre une nouvelle session pour qu’il prenne effet.
- **Codex :** Vela ajoute un plugin avec la commande `codex plugin` de Codex, qui l’inscrit dans `~/.codex/config.toml`. Relance Codex, puis approuve le plugin `notchloft` quand il propose de vérifier ses hooks.

Pour déconnecter un agent, retourne au même endroit et clique sur **Déconnecter**. Vela retire ses propres fichiers et laisse le reste en place. **Réparer** apparaît si certains de ses fichiers manquent ou ont changé.

#### Quotas

Vela peut montrer ce qu’il te reste sur tes quotas Codex, et quand ils repartent. Codex n’a pas besoin d’être connecté ni ouvert.

- Active **Quota ChatGPT (Codex)** dans **Agents IA**. Il te faut Codex sur ton Mac, connecté à ton abonnement ChatGPT.
- Vela affiche les périodes que Codex renvoie, quelles qu’elles soient. Si un chiffre manque ou date, il le dit au lieu de deviner.
- OpenAI ne confirme pas comment cette limite est partagée avec le reste de ChatGPT : Vela la présente donc comme une limite Codex seulement.
- Il peut actualiser les chiffres toutes les 15, 30 ou 60 minutes, et te prévenir quand il reste 20 %, 10 %, 5 % et 0 %, dans l’encoche ou par une notification macOS. Chaque niveau est annoncé une seule fois par période.
- Vela n’affiche pas les quotas Claude. Le suivi de l’activité de Claude Code fonctionne sans eux.

La page d’utilisation d’OpenAI fait toujours foi. Tu peux l’ouvrir depuis la page **Agents IA**.

### Annonces dans l’encoche

L’encoche s’agrandit un instant quand :

- un téléchargement se termine, avec un bouton pour afficher le fichier ;
- un disque est branché, avec un bouton pour l’éjecter ;
- ton Mac se met en charge, passe sur batterie, atteint le niveau de charge choisi ou n’a presque plus de batterie ;
- des écouteurs se connectent, avec leur niveau de batterie quand macOS le fournit ;
- Verr. Maj est activé ou désactivé ;
- ta connexion est perdue ou rétablie ;
- une session Pomodoro se termine ;
- un de tes quotas Codex est bientôt épuisé, si tu as activé ces alertes.

Survole une annonce pour la garder à l’écran. Dans les apps en plein écran, seules les annonces de batterie faible et du Pomodoro apparaissent ; les alertes de quota attendent que tu en sortes. Tu peux désactiver chaque type séparément.

### À ta façon

Vela démarre en **Premium Minimal**, aux surfaces mates et aux lignes fines, comme sur la plupart des images de cette page. Si tu préfères des commandes translucides et des reflets discrets, passe à **Liquid Glass** dans **Ouverture et apparence**. Les deux suivent les réglages de macOS qui réduisent les animations, réduisent la transparence et augmentent le contraste.

<img src="docs/fr/styles.png" width="640" alt="La même page Batterie et système dans les deux styles : Premium Minimal en haut, Liquid Glass en bas">

L’icône se choisit à part, dans **Ouverture et apparence → Icône de Vela** :

<table>
<tr>
<td align="center"><img src="docs/icon-premium-minimal.png" width="128" alt="Icône noire avec un V argenté"><br><strong>Premium Minimal</strong><br><sub>Par défaut</sub></td>
<td align="center"><img src="docs/icon-liquid-glass.png" width="128" alt="Icône claire et translucide avec un V en verre"><br><strong>Liquid Glass</strong></td>
</tr>
</table>

Elle change tout de suite dans les fenêtres de Vela, et dans le Dock tant que l’une d’elles est ouverte. Le Finder montre toujours l’icône noire : la changer à cet endroit casserait la signature de l’app.

Depuis l’icône de la barre des menus, choisis aussi les outils à utiliser, la page affichée à l’ouverture de l’encoche, la taille des cartes, la couleur de sélection, les animations, le retour haptique et le lancement de Vela au démarrage. L’interface est disponible en anglais et en français.

## Galerie

<details>
<summary><strong>Presse-papiers</strong> : collage rapide, aperçu, bibliothèque</summary>

<div align="center">
<br>

<img src="docs/fr/quickpaste.png" width="640" alt="Le collage rapide : la recherche « appl » trouve deux liens, dont un sélectionné au clavier">

<sub>Collage rapide</sub>

<img src="docs/fr/preview.png" width="640" alt="L’aperçu d’une couleur violette sous l’encoche, avec ses valeurs HEX, RGB, CMYK et HSL">

<sub>Aperçu</sub>

<img src="docs/fr/library.png" width="640" alt="La fenêtre de la bibliothèque : collections, types et apps à gauche, clips au centre, détail du clip sélectionné à droite">

<sub>Bibliothèque</sub>

</div>
</details>

<details>
<summary><strong>Fichiers</strong> : dépôt, convertisseur</summary>

<div align="center">
<br>

<img src="docs/fr/files.png" width="640" alt="Le dépôt de fichiers contenant un PDF, deux images et un fichier texte">

<sub>Dépôt de fichiers</sub>

<img src="docs/fr/converter.png" width="640" alt="Le convertisseur de fichiers avec une image PNG et les formats de sortie proposés">

<sub>Convertisseur de fichiers</sub>

</div>
</details>

<details>
<summary><strong>Annonces</strong> : mise en charge</summary>

<div align="center">
<br>

<img src="docs/fr/announcements.png" width="640" alt="Une annonce sous l’encoche : le Mac est en charge, à 54 pour cent">

<sub>Annonce dans l’encoche</sub>

</div>
</details>

<details>
<summary><strong>Prise en main</strong> : tutoriel, autorisations</summary>

<div align="center">
<br>

<img src="docs/fr/welcome.png" width="640" alt="Une page du tutoriel qui explique comment survoler l’encoche et utiliser les cartes">

<sub>Tutoriel</sub>

<img src="docs/fr/permissions.png" width="640" alt="La fenêtre des autorisations : à quoi sert chaque accès macOS, et s’il est accordé">

<sub>Autorisations</sub>

</div>
</details>

## Confidentialité

Vela ne demande pas de compte, et son code source n’intègre aucun service de mesure d’audience. La reconnaissance de texte et les conversions de fichiers s’effectuent sur ton Mac.

### Ce qu’il enregistre

Vela garde ses données dans `~/Library/Application Support/NotchLoft` :

- ton historique du presse-papiers, avec la date et l’app d’origine de chaque clip, le texte trouvé dans les images, et les noms et rappels que tu ajoutes. Pour les fichiers copiés, seul leur emplacement est enregistré ;
- jusqu’à 30 images copiées dans le presse-papiers que l’étendoir a reconnues comme des captures. Elles peuvent aussi être dans l’historique : supprimer un exemplaire ne supprime pas l’autre ;
- l’emplacement des fichiers du dépôt, et celui des captures que tu as retirées de l’étendoir ;
- si tu suis tes quotas : des pourcentages, des périodes, des heures de remise à zéro et les alertes déjà affichées. Ni compte, ni adresse mail, ni réponse brute ;
- si tu connectes un agent : le petit programme qu’il lance et, pour Codex, une copie privée de ton `config.toml` d’avant la modification. Vela la supprime quand tu déconnectes Codex.

L’activité des agents reste en mémoire : Vela reçoit le type d’événement, son heure et un numéro de session qu’il remplace par le sien. Il ne reçoit jamais tes messages, ton code, tes commandes ni tes noms de fichiers. Si son historique ou sa liste de fichiers est abîmé, Vela garde ce qu’il peut lire et met l’original de côté, dans un fichier dont le nom finit par `-unreadable.json`.

Les réglages et les statistiques Pomodoro sont dans les préférences macOS de l’app. Vela ne chiffre pas lui-même ces données.

### Contenus sensibles

Vela essaie de ne pas enregistrer les contenus sensibles dans ton historique. C’est une précaution, pas une garantie.

- **Les contenus marqués comme confidentiels** par l’app d’où tu copies, comme le font de nombreux gestionnaires de mots de passe, ne sont pas enregistrés.
- **Un texte copié qui semble sensible**, comme un numéro de carte, un IBAN, une clé d’API ou un mot de passe, est masqué sur sa carte et exclu de l’historique enregistré sur le disque. Vela l’oublie au bout de deux minutes.
- **Un clip combiné qui contient un élément détecté comme sensible** est lui aussi considéré comme sensible. Il est masqué, n’est pas ajouté automatiquement aux favoris, est exclu de l’historique enregistré sur le disque et est oublié au bout de deux minutes au maximum.
- **Si tu mets un contenu sensible en favori**, il n’est pas oublié au bout de deux minutes, mais il n’est toujours pas enregistré : il disparaît quand tu quittes Vela.

Cette détection repose sur des motifs courants et peut laisser passer un texte sensible. Elle ne vérifie pas les images ni le texte qu’elles contiennent, le texte capturé à l’écran, les notes et les textes que tu modifies.

> [!WARNING]
> **Les clips combinés créés avec la version 3.3.2 ou une version antérieure peuvent contenir un texte sensible enregistré sur le disque.** Vela les recherche désormais, avec la même détection. Il masque ceux qu’il trouve, nom compris, et tu ne peux ni les copier ni les coller tant que tu ne les as pas vérifiés. Il ne les supprime jamais automatiquement : leur texte reste sur le disque jusqu’à ce que tu supprimes le clip.
>
> Pour les vérifier, clique sur l’icône de la barre des menus, puis sur **Multi-clips sensibles à vérifier**. Cette ligne n’apparaît que s’il y en a. Pour chacun, choisis **Supprimer…** ou, si c’est une fausse alerte, **Pas sensible…** pour l’afficher de nouveau.
>
> La détection peut manquer un texte sensible ou signaler un clip ordinaire : vérifie aussi tes autres clips combinés dans la bibliothèque, sous **Multi-clips**. Même après une suppression, tes sauvegardes peuvent encore contenir l’ancien historique. Si tu reviens à la version 3.3.2 ou à une version antérieure, les clips masqués redeviennent lisibles.

Deux autres points à connaître :

- Retirer un clip de Vela ne vide pas le presse-papiers de macOS. Le contenu peut encore être collé tant que tu n’as rien copié d’autre.
- Un rappel peut afficher le début d’un clip, ou son image, dans une notification que macOS peut garder dans le Centre de notifications.

### Réseau

La seule requête réseau que Vela fait lui-même est la recherche de mise à jour :

- **Quand :** au lancement, puis toutes les 24 heures tant que l’app reste ouverte, si **Comportement → Rechercher les mises à jour automatiquement** est activé, comme c’est le cas par défaut. Tu peux aussi lancer la recherche toi-même.
- **Où :** l’API publique de GitHub, pour lire la dernière version de ce dépôt.
- **Ce qui est envoyé :** la version de Vela que tu utilises et les informations habituelles d’une requête web. GitHub voit aussi ton adresse IP. Vela n’ajoute ni tes clips ni tes fichiers à cette requête.

Vela n’installe pas lui-même les mises à jour : le téléchargement s’ouvre dans ton navigateur.

**Si tu suis tes quotas Codex**, Vela ouvre un instant le programme officiel Codex d’OpenAI à chaque actualisation. Codex utilise sa propre connexion et contacte OpenAI par Internet, comme lorsque tu l’utilises toi-même. Vela vérifie d’abord que le programme est signé par OpenAI, lui demande seulement tes quotas, puis le ferme. Il ne lit jamais tes mots de passe, tes cookies, tes jetons ni ton trousseau, n’ouvre aucune conversation et ne consomme pas volontairement de quota. Codex peut tenir ses propres journaux.

Cette section ne couvre pas les connexions de macOS, de ton navigateur ou d’outils comme ffmpeg.

### Ce que tu peux désactiver

| Pour arrêter | Fais ceci |
| --- | --- |
| L’enregistrement de l’historique du presse-papiers | Clique sur **Mettre en pause** dans le menu. L’étendoir cesse alors aussi de garder les captures copiées dans le presse-papiers, mais montre toujours celles de ton dossier de captures. Tu peux aussi désactiver **Outils → Presse-papiers**, ce qui ne change rien pour l’étendoir |
| La surveillance du dossier des captures et l’enregistrement des captures copiées dans le presse-papiers | Désactive **Outils → Étendoir à captures** |
| La détection des raccourcis de texte | Désactive **Presse-papiers → Raccourcis de texte** |
| La reconnaissance du texte des images copiées | Désactive **Presse-papiers → Reconnaître le texte des images (OCR)** |
| L’accès au dossier Téléchargements | Retire l’accès dans **Réglages Système → Confidentialité et sécurité → Fichiers et dossiers**. Désactiver les annonces ne fait que les masquer |
| Le suivi de l’activité d’un agent | Désactive **Agents IA → Suivre l’activité**, ou déconnecte l’agent |
| L’ouverture de Codex pour lire tes quotas | Désactive **Agents IA → Quota ChatGPT (Codex)**. Pour effacer les chiffres enregistrés, clique d’abord sur **Effacer les données de quotas** |
| La recherche automatique de mises à jour | Désactive **Comportement → Rechercher les mises à jour automatiquement** |
| Le masquage de la vignette de capture de macOS | Désactive les [captures instantanées](#captures-instantanées) |

### Désinstallation

1. Si tu les utilises, désactive **Captures instantanées** et **Comportement → Lancer au démarrage**, et déconnecte tes agents dans **Agents IA**. Sinon, leur plugin reste en place, sans effet.
2. Quitte Vela et mets-le à la corbeille. Ses données restent sur ton Mac.
3. Pour les effacer aussi, supprime ces éléments de ton dossier Bibliothèque :

   - `~/Library/Application Support/NotchLoft` : historique du presse-papiers, captures copiées dans le presse-papiers, dépôt de fichiers et quotas ;
   - `~/Library/Preferences/com.notchloft.app.plist` : réglages et statistiques Pomodoro ;
   - `~/Library/Caches/com.notchloft.app` et `~/Library/HTTPStorages/com.notchloft.app` : fichiers que macOS peut créer pour la recherche de mise à jour.

macOS peut garder les préférences en mémoire. Pour les effacer de façon fiable, exécute `defaults delete com.notchloft.app` dans le Terminal après avoir quitté Vela.

Ces étapes ne suppriment pas les autorisations listées dans les Réglages Système, les notifications déjà reçues, tes sauvegardes, ni les captures et fichiers convertis enregistrés dans tes propres dossiers.

## Passer de NotchLoft à Vela

Vela, c’est NotchLoft avec un nouveau nom et une nouvelle icône. Quitte NotchLoft, ouvre `Vela.dmg`, glisse **Vela** dans **Applications** et choisis **Remplacer**. Inutile de supprimer NotchLoft avant.

En coulisses, le fichier de l’app s’appelle toujours `NotchLoft.app`, et ses données restent dans le dossier `NotchLoft`. C’est ce qui permet à Vela de prendre la place de l’ancienne version et de tout retrouver. Il garde ton historique, tes favoris, tes collections, tes rappels, tes raccourcis, tes fichiers, tes statistiques et tes réglages. Il n’y a rien à convertir, et les agents connectés avec la 4.0.0 le restent.

- macOS peut redemander ses autorisations, comme après chaque mise à jour. Elles peuvent encore apparaître sous le nom NotchLoft.
- Si tu viens de la 3.3.3 ou d’une version antérieure, l’apparence est nouvelle, dans le style **Premium Minimal**, et tout ce qui concerne les agents IA est désactivé. Tu peux changer les deux dans le menu.

Avant la mise à jour, tu peux copier `~/Library/Application Support/NotchLoft` en lieu sûr. Pour revenir en arrière, quitte Vela et réinstalle la [version 4.0.0](https://github.com/ysslgg/Vela/releases/tag/v4.0.0) ou la [3.3.3](https://github.com/ysslgg/Vela/releases/tag/v3.3.3) : les deux lisent les mêmes fichiers et ignorent ce qu’elles ne connaissent pas. Avant de revenir à la 3.3.3, déconnecte tes agents, car elle ne sait pas le faire.

## Limites

- **Pas de notarisation par Apple :** macOS peut bloquer le [premier lancement](#premier-lancement), et redemander les autorisations après une mise à jour.
- **macOS uniquement :** Vela est actuellement disponible sur macOS et ne prend pas en charge la synchronisation iCloud.
- **Accessibilité nécessaire** pour le collage automatique et les raccourcis de texte.
- **Agents IA :** seulement Claude Code et Codex. Les sessions déjà ouvertes au moment de la connexion, ou qui tournent sur un autre ordinateur, peuvent ne pas apparaître. Un agent arrêté brutalement peut rester indiqué comme actif un moment.
- **Les quotas concernent seulement Codex et dépendent d’OpenAI :** un changement dans Codex peut les rendre indisponibles jusqu’à une mise à jour de Vela.
- **Certaines captures ne peuvent pas arriver dans l’étendoir :** celles envoyées directement à une app comme Mail ou Messages ne sont ni enregistrées dans un fichier, ni copiées dans le presse-papiers.
- **L’étendoir reconnaît les captures à leur nom de fichier :** les noms par défaut de macOS en français, anglais, allemand, espagnol et italien, et ceux de CleanShot.

## Licence

Vela est un logiciel propriétaire, gratuit pour un usage personnel et non commercial. Son code source est public, mais pas open source : redistribuer, modifier ou vendre Vela demande l’autorisation écrite de l’auteur. Voir la [licence](LICENSE).
