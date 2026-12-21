import Foundation

struct AppIdea: Identifiable, Equatable {
    var id: String { title }
    var emoji: String
    var title: String
    var prompt: String
}

enum IdeaCatalog {
    static let all: [AppIdea] = [
        AppIdea(emoji: "🎯", title: "Suivi d'habitudes",
                prompt: "Une app de suivi d'habitudes avec séries de jours consécutifs, calendrier mensuel coloré, statistiques hebdomadaires et rappels visuels de ce qu'il reste à faire aujourd'hui."),
        AppIdea(emoji: "💸", title: "Budget perso",
                prompt: "Une app de budget personnel : saisie rapide des dépenses et revenus par catégorie, graphique en anneau du mois, évolution sur 6 mois, budgets par catégorie avec alertes de dépassement."),
        AppIdea(emoji: "🕹️", title: "Jeu d'arcade",
                prompt: "Un jeu d'arcade original au toucher, nerveux et addictif : un vaisseau qui esquive et tire sur des vagues d'ennemis, avec bonus, combos, boss toutes les 5 vagues, effets de particules et meilleur score."),
        AppIdea(emoji: "🍅", title: "Minuteur Pomodoro",
                prompt: "Un minuteur Pomodoro élégant avec anneau de progression animé, sessions de travail et pauses réglables, liste de tâches liée aux sessions, statistiques de concentration par jour et sons générés par l'app."),
        AppIdea(emoji: "📝", title: "Notes Markdown",
                prompt: "Une app de notes avec mise en forme Markdown en aperçu, dossiers, étiquettes, recherche instantanée, épinglage, corbeille avec restauration et export d'une note en texte."),
        AppIdea(emoji: "🏋️", title: "Carnet de sport",
                prompt: "Un carnet d'entraînement de musculation : bibliothèque d'exercices, séances avec séries, répétitions et charges, chronomètre de repos, records personnels et courbes de progression par exercice."),
        AppIdea(emoji: "🧠", title: "Cartes mémoire",
                prompt: "Une app de cartes mémoire à répétition espacée : création de paquets, révision par balayage avec animation de retournement, planification des révisions selon mes réponses, statistiques de maîtrise."),
        AppIdea(emoji: "🎨", title: "Atelier de dessin",
                prompt: "Une app de dessin au doigt avec pinceaux variés sensibles à la vitesse, calques, palette de couleurs, gomme, annuler et rétablir, zoom à deux doigts, et galerie de mes dessins enregistrés."),
        AppIdea(emoji: "🧾", title: "Partage de frais",
                prompt: "Une app pour partager les frais entre amis en voyage : groupes, dépenses payées par l'un pour plusieurs, calcul automatique de qui doit combien à qui avec le minimum de remboursements."),
        AppIdea(emoji: "🎹", title: "Boîte à rythmes",
                prompt: "Une boîte à rythmes et un séquenceur 16 pas avec des sons synthétisés par Web Audio (kick, snare, hi-hat, basse), tempo réglable, plusieurs motifs enregistrables et un visualiseur animé."),
        AppIdea(emoji: "🧩", title: "Puzzle 2048+",
                prompt: "Un jeu de réflexion de fusion de tuiles par glissement, avec animations soignées, plusieurs tailles de grille, annulation du dernier coup, défis quotidiens et tableau de mes meilleurs scores."),
        AppIdea(emoji: "🌦️", title: "Journal d'humeur",
                prompt: "Un journal d'humeur quotidien : choix de l'humeur, activités associées, note libre, vue calendrier colorée, tendances sur le mois et corrélations entre activités et humeur."),
    ]
}
