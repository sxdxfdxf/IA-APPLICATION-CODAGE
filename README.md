# Atelier IA

Une application iPhone qui crée des applications. Tu décris une idée avec tes mots, une IA écrit l'application complète, et elle tourne aussitôt sur ton téléphone. Tu peux ensuite lui demander autant de modifications que tu veux.

## Télécharger l'IPA

L'IPA non signé est publié automatiquement à chaque version :

**[Télécharger AtelierIA.ipa](https://github.com/sxdxfdxf/IA-APPLICATION-CODAGE/releases/latest/download/AtelierIA.ipa)** — ou voir [toutes les versions](https://github.com/sxdxfdxf/IA-APPLICATION-CODAGE/releases).

L'IPA n'est pas signé : il s'installe avec un outil qui le signe pour toi, par exemple AltStore, Sideloadly, ESign ou TrollStore. iOS 17 ou plus récent.

## Mise en route

1. Ouvre l'app et touche **Configurer mon IA** (ou **Essayer d'abord la démo** pour voir le fonctionnement sans rien configurer).
2. Choisis ton moteur d'IA et colle ta clé API :
   - **Claude (Anthropic)** — recommandé. Crée une clé sur [Claude Platform](https://platform.claude.com/settings/keys). Modèles proposés : Claude Opus 5.5 (par défaut), Claude Fable 5.2 (le plus puissant), Claude Sonnet 5.5, Claude Haiku 5.5.
   - **Compatible OpenAI** — n'importe quel service qui parle ce protocole : OpenRouter, Groq, Mistral, un serveur local Ollama ou LM Studio. Indique l'adresse, la clé et le nom du modèle.
3. Sur l'accueil, décris l'application que tu veux et envoie.

L'app n'ajoute aucune limite : tu crées autant d'applications que tu veux. Ce qui est consommé, ce sont les jetons de ton propre compte chez le fournisseur d'IA, facturés par lui.

## Ce que fait l'app

- **Création par l'IA en direct** : tu vois le plan de l'IA puis le code s'écrire, avec un bouton pour arrêter.
- **Aperçu immédiat** : l'application créée s'affiche dans l'atelier dès qu'elle est prête, et se lance en plein écran comme une app installée.
- **Modifications illimitées** : demande un changement dans la discussion ; l'IA applique des modifications ciblées (rapide) ou réécrit l'application quand c'est nécessaire.
- **Versions** : chaque livraison est conservée, tu peux revenir à n'importe laquelle.
- **Correction automatique** : si l'application créée produit une erreur, l'atelier la détecte et propose de la faire corriger par l'IA.
- **Image jointe** : ajoute une capture ou un croquis à ta demande pour guider le design.
- **Bibliothèque** : toutes tes apps avec leur icône, favoris, recherche, renommage, duplication, export du fichier.
- **Données privées par app** : chaque application créée a son propre espace de stockage, conservé d'un lancement à l'autre.
- **Code** : consulte, copie ou modifie le code à la main.
- **Réponses longues** : si l'IA atteint la longueur maximale d'une réponse, l'atelier la fait continuer automatiquement.

Les applications créées sont des applications web autonomes (HTML, CSS, JavaScript dans un seul fichier) exécutées par le moteur WebKit de l'iPhone. C'est ce qui permet de les créer et de les lancer directement sur le téléphone, sans ordinateur ni compilation.

## Confidentialité

Tes applications, tes discussions et ta clé API restent sur l'iPhone (la clé est dans le trousseau, ou à défaut dans un fichier protégé de l'app quand la signature utilisée ne donne pas accès au trousseau). Tes demandes ne sont envoyées qu'au service d'IA que tu as choisi.

## Structure du dépôt

| Dossier | Contenu |
| --- | --- |
| `App/Sources` | L'application SwiftUI : accueil, atelier, réglages, client IA en streaming |
| `App/Resources` | Icône, couleurs, application de démonstration |
| `AtelierCore` | Le moteur, en Swift pur et testé : décodage du streaming, analyse des réponses de l'IA, application des modifications, consignes données à l'IA |
| `AppUITests` | Test d'interface qui déroule tout le parcours de création |
| `.github/workflows/build.yml` | Compilation, tests et publication de l'IPA |

## Compiler soi-même

Sur un Mac avec Xcode 16 ou plus récent :

```bash
brew install xcodegen
```

```bash
xcodegen generate
```

```bash
open AtelierIA.xcodeproj
```

Les tests du moteur se lancent avec `swift test` dans le dossier `AtelierCore`.
