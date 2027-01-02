# Journal des versions

[English](CHANGELOG.md) · **Français**

## 4.1.3 (2 janvier 2027)

### Corrections

- Effacer l’historique supprime maintenant aussi un ancien historique que Vela n’a pas pu lire, avec ses images. Si aucun clip n’était affiché, Vela répondait « Rien à effacer » et ces fichiers restaient sur le disque. La question t’en avertit désormais avant d’effacer.

## 4.1.2 (2 janvier 2027)

### Corrections

- Un contenu sensible retiré des favoris est maintenant oublié au plus tard deux minutes après. Il restait jusqu’à la fermeture de Vela.
- Les deux minutes continuent de s’écouler pendant la veille du Mac. La veille les mettait en pause : un mot de passe copié pouvait donc rester plus longtemps.

Dans les deux cas, le contenu restait masqué et n’était jamais enregistré dans l’historique sur le disque.

## 4.1.1 (2 janvier 2027)

### Nouveautés

- **Quotas Claude** : vois ce qu’il te reste et quand ils repartent, avec les mêmes alertes que pour Codex. À activer dans **Agents IA → Quota Claude**, avec Claude Code connecté à ton abonnement. Désactivé par défaut.

### Corrections

- L’icône de la barre des menus montre enfin le V de Vela : la 4.1.0 affichait encore l’ancien logo.
- La pastille de mise à jour passe en bas à droite de l’icône, pour ne pas couvrir le V.

## 4.1.0 (2 janvier 2027)

**NotchLoft s’appelle désormais Vela.** C’est la même app, avec les mêmes données : ouvre-la une fois, et elle prend la suite de NotchLoft.

### Nouveautés

- **Un nouveau nom et une nouvelle icône**, dans l’app, la barre des menus, le Finder, les demandes d’autorisation et l’image disque.
- **Deux icônes au choix**, Premium Minimal ou Liquid Glass, dans **Ouverture et apparence → Icône de Vela**. Ce choix ne dépend pas du style visuel. Le Finder montre toujours Premium Minimal.

### À savoir

- Pour macOS, `Vela.app` est une nouvelle app. À sa première ouverture, elle quitte NotchLoft, reprend ses données et ses réglages, puis propose de mettre l’ancienne app à la corbeille.
- macOS redemande ses autorisations, pour Vela. Si NotchLoft s’ouvrait à la connexion, réactive cette option.
- Tes données passent dans `~/Library/Application Support/Vela Notch`. Un lien reste à l’ancien emplacement : NotchLoft 4.0.0 les retrouve si tu y reviens.
- Les agents connectés avec la 4.0.0 le restent.

## 4.0.0 (1er janvier 2027)

### Nouveautés

- **Deux styles visuels** : Premium Minimal et Liquid Glass, pour l’encoche, la bibliothèque, le menu et le tutoriel. Les deux suivent les réglages de macOS pour les animations, la transparence et le contraste.
- **Agents IA** : vois à côté de l’encoche quand Claude Code ou Codex travaille, a besoin de toi, a fini ou a échoué. Une page montre toutes les sessions. C’est facultatif, et tu connectes ou déconnectes chaque agent depuis NotchLoft.
- **Quotas Codex** : vois ce qu’il te reste, quand ils repartent, et reçois des alertes à 20 %, 10 %, 5 % et 0 %. Désactivé par défaut.
- **Effacement au choix** : l’historique du presse-papiers, l’étendoir, ou les deux. NotchLoft dit ce qui part et ce qui reste avant que tu confirmes.
- Nouvelles icônes, annonces plus claires et carte Pomodoro redessinée.

### Changements

- Une capture retirée de l’étendoir le reste après la réouverture de NotchLoft.
- Le dépôt garde les fichiers d’un disque débranché et les montre de nouveau quand le disque revient.
- Dépose un fichier n’importe où sur l’encoche visible, même quand elle montre un agent ou le minuteur.

### Corrections

- Si un fichier enregistré est abîmé, NotchLoft garde les éléments lisibles et met l’original de côté au lieu de repartir de zéro.
- Davantage de clés, de jetons et de mots de passe sont reconnus et masqués.
- Les clics à côté de l’encoche atteignent l’app en dessous, même quand l’encoche reste ouverte d’elle-même pour montrer quelque chose.
- Copier une grande image ne fait plus saccader l’encoche.
- Deux captures copiées dans la même seconde sont gardées toutes les deux.
- Convertir un fichier CSV ou TSV en un autre tableau garde l’ordre des colonnes et les valeurs telles quelles.
- « Connexion rétablie » n’apparaît que si la coupure a été annoncée, et une annonce ne reste plus à l’écran avec VoiceOver.
- **Mettre en pause** empêche aussi l’étendoir de garder les captures copiées dans le presse-papiers.
- Copier un enregistrement d’écran depuis l’étendoir copie le fichier.
- Annuler un rappel ne demande plus d’autorisation, et **Ce soir** et **Demain matin** gardent la bonne heure lors du passage à l’heure d’été ou d’hiver.
- Les statistiques Pomodoro suivent un changement de fuseau horaire.
- Une conversion s’arrête quand tu quittes NotchLoft.
- Le panneau des réglages tient sur les petits écrans.
- NotchLoft n’ouvre que des liens GitHub pour les mises à jour.

### En interne

- Plus aucun avertissement du compilateur avec les vérifications strictes de Swift sur les tâches simultanées.
- Les captures sont lues et converties en arrière-plan.
- L’app publiée ne contient plus ni options d’essai, ni chemins de dossiers du Mac qui l’a construite.

## Versions précédentes

Consulte les [versions publiées sur GitHub](https://github.com/ysslgg/Vela/releases).
