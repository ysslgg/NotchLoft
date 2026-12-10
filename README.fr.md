<div align="center">

**[English](README.md) · Français**

<img src="Resources/AppIcon-1024.png" width="128" alt="Icône de NotchLoft">

# NotchLoft

**Ton presse-papiers et tes outils, cachés dans l'encoche de ton MacBook.**

Historique visuel du presse-papiers, collage rapide au clavier, étendoir à captures, dépôt de fichiers, convertisseur, batterie et système, minuteur Pomodoro et annonces : survole l'encoche, tout est là.

[![Télécharger NotchLoft](https://img.shields.io/badge/%E2%AC%87%EF%B8%8E%20T%C3%A9l%C3%A9charger-NotchLoft.dmg-2F6BF2?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/ysslgg/NotchLoft/releases/latest/download/NotchLoft.dmg)

![Dernière version](https://img.shields.io/github/v/release/ysslgg/NotchLoft?color=2F6BF2&label=version)
![Téléchargements](https://img.shields.io/github/downloads/ysslgg/NotchLoft/total?color=7C5CFF&label=t%C3%A9l%C3%A9chargements)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-444?logo=apple&logoColor=white)
![Apple Silicon et Intel](https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-444)

<br>

<img src="docs/fr/clipboard.png" width="560" alt="Le presse-papiers dans l'encoche : cartes couleur, lien, image, texte">

<sub>Presse-papiers</sub>

<img src="docs/fr/quickpaste.png" width="560" alt="Le collage rapide : recherche au clavier avec ⌃⌘V">

<sub>Collage rapide (⌃⌘V)</sub>

<img src="docs/fr/preview.png" width="560" alt="L'aperçu d'une couleur sous l'encoche, avec HEX, RGB, CMYK et HSL">

<sub>Aperçu</sub>

<img src="docs/fr/library.png" width="720" alt="La bibliothèque : collections, types, apps et détail d'un clip">

<sub>Bibliothèque</sub>

<img src="docs/fr/shelf.png" width="480" alt="L'étendoir : les dernières captures d'écran accrochées à une corde à linge">

<sub>Étendoir à captures d'écran</sub>

<img src="docs/fr/files.png" width="440" alt="Le dépôt de fichiers : fichiers accrochés à la corde à linge">

<sub>Dépôt de fichiers</sub>

<img src="docs/fr/converter.png" width="480" alt="Le convertisseur de fichiers : choix du format, avec description au survol">

<sub>Convertisseur de fichiers</sub>

<img src="docs/fr/system.png" width="440" alt="Batterie et système : batterie, processeur, mémoire, pression mémoire et disque">

<sub>Batterie et système</sub>

<img src="docs/fr/pomodoro.png" width="440" alt="Le minuteur Pomodoro : anneau, phase, sessions et minutes de concentration de la semaine">

<sub>Pomodoro</sub>

<img src="docs/fr/announcements.png" width="400" alt="Une annonce dans l'encoche : le Mac est en charge, avec un remplissage animé">

<sub>Annonces dans l'encoche</sub>

<img src="docs/fr/welcome.png" width="460" alt="L'écran d'accueil et son tutoriel en une minute">

<sub>Accueil et tutoriel</sub>

<img src="docs/fr/permissions.png" width="460" alt="La vérification des autorisations : ce que chaque accès permet, et son état">

<sub>Vérification des autorisations</sub>

</div>

## Fonctionnalités

### 📋 Presse-papiers
- **Tout est gardé** : texte, liens, code, couleurs, images, fichiers. Chaque copie devient une carte qui montre son contenu (la couleur, l'image, l'aperçu du document…), avec l'app d'où elle vient et l'heure.
- **Clic pour coller** directement dans l'app en cours (ou seulement copier, au choix), **glisser-déposer** vers n'importe quelle app.
- **Collage rapide** : **⌃⌘V** ouvre l'encoche avec la recherche, tu choisis au clavier (← → choisir, Espace aperçu, ↩ coller, ⇧↩ en texte brut, Échap fermer). Le raccourci se change dans le menu.
- **⌃⌘1 à ⌃⌘0** collent les 10 dernières copies sans rien ouvrir.
- **Recherche** dans le texte, le nom de l'app… et le **texte des images** (OCR, sur ton Mac).
- **Filtres** par type, par app d'origine et par **collections** que tu crées (des idées comme Prompts, Extraits ou Inspiration sont proposées à la création), plus les **favoris**.
- **Aperçu** en grand sous l'encoche (bouton œil ou Espace). Pour une couleur : HEX, RGB, CMYK et HSL, prêts à copier.
- **Copier en** texte brut, MAJUSCULES, minuscules ou Majuscule En Début De Mot.
- **Raccourcis de texte** : donne un mot comme `;salut` à un clip, tape-le n'importe où, il est remplacé par le clip.
- **Multi-copie** : ⌘-clic sur plusieurs cartes (texte, images, fichiers) puis « Combiner » pour les coller d'un coup.
- **Supprime** un clip à l'unité (corbeille sur la carte, dans l'aperçu, ou ⌘⌫ dans le collage rapide), ou **vide tout** en deux clics (les favoris restent ; clic droit pour tout effacer).
- **Une petite animation** dans l'encoche à chaque copie : elle s'élargit un instant avec un aperçu du clip et une coche (désactivable).
- **Chaque bouton affiche son nom** au survol.
- **Rappels** sur un clip : dans 15 minutes, dans 1 heure, ce soir, demain, à la date de ton choix, ou quand tu reviens dans l'app d'où il vient.
- **Pipette** pour prendre une couleur à l'écran, **capture de texte** pour copier le texte d'une zone de l'écran, **notes** rapides.
- **Bibliothèque** dans une fenêtre : tout l'historique classé par jour, collections, types, apps, et le détail de chaque clip (modifier le texte, nom, raccourci, collections, rappel).
- **Confidentialité** : tout reste sur ton Mac. Les mots de passe des gestionnaires (1Password et autres) ne sont jamais enregistrés ; les contenus sensibles détectés (carte bancaire, IBAN, clés d'API, mots de passe) sont masqués, jamais écrits sur le disque et oubliés au bout de 2 minutes.
- **Règles** : taille maximale des images et fichiers, ignorer les images ou les fichiers, mise en pause de la capture.

### 🧷 Étendoir à captures d'écran
- Tes dernières captures (jusqu'à 30) s'accrochent à une corde à linge, avec leurs pinces. Fais défiler à gauche ou à droite pour voir les autres.
- **Tout y passe** : captures d'écran, **enregistrements d'écran** (avec leur durée), et captures copiées dans le presse-papiers (⌃⇧⌘3 / ⌃⇧⌘4).
- **Animation** : chaque nouvelle capture s'envole vers l'encoche là où disparaît la miniature de macOS, et l'encoche s'ouvre un instant pour la montrer.
- **Captures instantanées** (menu de la barre des menus → Outils) : coupe la vignette flottante de macOS, pour que chaque capture arrive dans l'étendoir dès que tu la prends, au lieu de ~5 secondes plus tard.
- Clic pour ouvrir, **glisse-dépose** vers n'importe quelle app, **croix** au survol qui met la capture à la corbeille (elle disparaît donc aussi du Bureau, et tu peux la récupérer dans la corbeille), clic droit pour copier, afficher dans le Finder, ou la retirer de l'étendoir seulement (le fichier reste intact).

### 📥 Dépôt de fichiers
- Glisse un fichier ou un dossier sur l'encoche : elle s'ouvre toute seule et il s'accroche à la corde à linge.
- Reprends-le plus tard par glisser-déposer vers n'importe quelle app. Rien n'est copié ni déplacé, ce sont des raccourcis vers tes fichiers.
- Clic pour ouvrir, croix pour retirer, clic droit pour l'afficher dans le Finder ou copier son chemin.

### 🔄 Convertisseur de fichiers
- Dépose un fichier (ou plusieurs) sur l'encoche, choisis le format voulu, c'est fait : le résultat arrive à côté de l'original, sans jamais rien écraser.
- **Survole un format pour savoir ce que c'est** (qualité, poids, compatibilité) avant de choisir.
- **Images** (PNG, JPEG, HEIC, TIFF, GIF, BMP, JPEG 2000, AVIF, WebP*, ICO, ICNS…) → autres images, PDF, ou texte (OCR). Les RAW d'appareil photo et les PSD se lisent aussi.
- **PDF** → une image par page, texte, ou OCR pour les scans ; plusieurs PDF peuvent être fusionnés.
- **Audio** (WAV, AIFF, MP3, M4A, FLAC, OGG…) → M4A, M4A sans perte, WAV, AIFF, CAF, FLAC, AAC (+ MP3, OPUS, OGG, WMA, AC3 avec ffmpeg).
- **Vidéo** (MP4, MOV, MKV, AVI, WebM…) → MP4 1080p / 720p / 480p, HEVC, MOV, M4V, GIF animé, une image en PNG/JPEG, ou juste le son (+ MKV, AVI, WebM, WMV, FLV, MPEG-2 avec ffmpeg). Un GIF animé peut devenir un MP4.
- **Documents** (DOCX, DOC, ODT, RTF, HTML, TXT, Markdown…) → entre eux, plus PDF ; le Markdown est mis en forme en HTML.
- **Données** (JSON, plist, CSV, TSV) → entre elles, plus YAML, tableaux Markdown ou HTML.
- **Archives et dossiers** → ZIP, TAR, TAR.GZ, TAR.BZ2, ou extraction ; encodage/décodage Base64 pour tout fichier.
- Quand tu glisses un fichier vers l'encoche, deux zones apparaissent : **l'accrocher au dépôt** ou **le convertir**. Tout se fait sur ton Mac, rien n'est envoyé en ligne.
- <sub>*Des formats en plus (MP3, OGG, OPUS, WebM, MKV, sortie WebP…) apparaissent automatiquement si [ffmpeg](https://ffmpeg.org) est installé (`brew install ffmpeg`).</sub>

### 🔋 Batterie et système
- Niveau, état de charge, temps restant, santé et cycles de la batterie, et pendant la charge la **puissance qui entre dans la batterie** (W), la **vitesse de charge** (% par heure) et la puissance du chargeur, plus processeur, mémoire, **pression mémoire** (normale / élevée / critique, comme le Moniteur d'activité) et disque.
- **Tu choisis ce qui s'affiche en grand**, directement dans l'encoche : un petit sélecteur à côté des boutons d'outils, ou un clic sur une tuile. Chaque tuile montre une courbe en direct des 80 dernières secondes (processeur, mémoire, pression mémoire) ou une barre (batterie, disque).

### 🍅 Pomodoro
- Sessions de concentration et pauses (25 / 5 / 15 min par défaut, toutes réglables), avec une pause longue toutes les 4 sessions.
- Un anneau et un compte à rebours dans l'onglet ; **pendant une session, l'encoche fermée garde le temps visible**.
- À la fin d'une session, une carte dans l'encoche montre la suite et ta progression dans le cycle : **lancer la pause** (ou reprendre la concentration), **encore 5 min**, ou passer la pause. En démarrage automatique, un compte à rebours de 5 s te laisse dire **Pas maintenant**. Si tu l'ignores, elle se range en petite pastille **Prête ▶** à côté de l'encoche ; survole-la pour faire revenir la carte. Son au choix.
- Les minutes de concentration du jour, ta **série de jours** et un graphique des 7 derniers jours. Les commandes sont aussi dans le menu de la barre des menus.

### 🔔 Annonces dans l'encoche
- L'encoche s'élargit un instant pour te dire ce qui vient de se passer, chacune avec sa propre animation : **téléchargement terminé** (Afficher), **disque branché** (Éjecter) et **éjection sans risque**, **en charge** avec une vague qui se remplit, **chargé**, **batterie faible**, **AirPods / casque** connectés avec leur batterie, **Verr. Maj**, **Wi-Fi** connecté ou perdu, fin d'une session **Pomodoro**.
- Survole-la pour la garder affichée ; masquée dans les apps en plein écran. Chaque type se désactive dans le menu.

### Et aussi
- **Des animations fluides** partout : le contenu de l'encoche apparaît en cascade, les onglets glissent, les cartes rebondissent, les chiffres défilent.
- **Écran d'accueil** au premier lancement avec un tutoriel en une minute, et une **vérification des autorisations** (menu → Vérifier les autorisations…) qui montre ce que permet chaque accès macOS et ouvre le bon endroit des Réglages Système.
- **Rappels clairs** : la notification dit quel clip, d'où et quand il a été copié, montre son contenu (ou l'image), avec les boutons **Copier** et **Afficher dans la bibliothèque**.
- **Boutons d'outils** dans l'encoche pour passer d'un outil à l'autre, celui ouvert en blanc.
- **Anglais ou français** : l'interface est en anglais par défaut ; passe en français dans le menu de la barre des menus → Opening & appearance → Language.
- **Personnalisable** depuis l'icône de la barre des menus : clic qui colle ou copie, taille des cartes, filtres, raccourcis, OCR, règles, page à l'ouverture, outils actifs, couleur de sélection, retour haptique, animation des copies, lancement au démarrage, mises à jour.
- **Discret** : aucune icône dans le Dock ; l'encoche reste invisible tant que tu ne la survoles pas.
- **Pour tous les Mac** : sur un Mac sans encoche, une encoche simulée prend le relais.

## Installation

1. Télécharge **NotchLoft.dmg** avec le bouton ci-dessus.
2. Ouvre le DMG et glisse **NotchLoft** dans **Applications**.
3. Au premier lancement, macOS affiche un avertissement car l'app n'est pas notarisée. Ouvre **Réglages Système → Confidentialité et sécurité**, descends jusqu'à NotchLoft et clique sur **Ouvrir quand même**.
4. Pour coller automatiquement et utiliser les raccourcis de texte, autorise NotchLoft dans **Réglages Système → Confidentialité et sécurité → Accessibilité**.
5. Pour l'étendoir, autorise l'accès au dossier des captures (Bureau par défaut) quand macOS te le demande, et au dossier Téléchargements pour les annonces de téléchargement.
6. L'écran d'accueil liste chaque autorisation avec son état. Si NotchLoft n'est pas dans une liste des Réglages Système, clique sur **+** sous la liste et choisis NotchLoft dans Applications.

## Limites

- Pas de synchronisation iCloud ni d'app iPhone : l'app n'est pas signée avec un compte développeur Apple.
- Coller automatiquement et les raccourcis de texte demandent l'accès Accessibilité ; macOS le redemande après une mise à jour, car l'app n'est pas signée.
- L'étendoir ne voit pas les captures envoyées directement vers une app (Mail, Messages…) : elles n'existent ni en fichier ni dans le presse-papiers.
- L'app n'est pas notarisée par Apple, d'où l'avertissement au premier lancement.
- Usage personnel uniquement, voir la [licence](LICENSE).
