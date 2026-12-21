// Les caches des données de DofusDB : la liste fermée de ce que « Vider les caches » efface.

import Foundation

/**
 * Caches des données DofusDB - Liste fermée des fichiers et du dossier que « Vider les caches » efface
 * - Rien d'autre ne part : ni les réglages, ni les icônes posées par l'utilisateur (`Classes/`),
 *   ni les statistiques. Chaque chemin est une constante de Synfus, jamais tiré d'une donnée
 *   reçue, et n'est effacé que s'il reste sous l'un des dossiers de Synfus. Un lien symbolique
 *   s'efface lui-même, jamais ce qu'il désigne.
 */
@MainActor
enum CachesDofusDB {
    /** Fichiers et dossier effacés **/
    static var elements: [URL] {
        [CarteDofusDB.fichier, CartesInterieures.fichier, ClassesDofusDB.fichier, QuetesDofusDB.fichier,
         ChasseDofusDB.fichier, ChasseDofusDB.fichierRayons, CacheOuTrouver.fichier, CatalogueFMDofusDB.fichier,
         Almanax.fichier, ImagesDofusDB.dossier]
    }

    /** Dossiers de Synfus sous lesquels un élément doit se trouver pour être effacé **/
    static var racines: [URL] { [Ressources.dossierUtilisateur, ImagesDofusDB.dossier] }

    /**
     * Chemin sous l'une des racines (ou la racine elle-même) - Après résolution des « .. »
     */
    nonisolated static func sousUneRacine(_ url: URL, racines: [URL]) -> Bool {
        //Chemin normalisé
        let chemin = url.standardizedFileURL.path

        //Retour : égal à une racine, ou dessous
        return racines.contains { racine in
            let base = racine.standardizedFileURL.path
            return chemin == base || chemin.hasPrefix(base.hasSuffix("/") ? base : base + "/")
        }
    }

    /**
     * Effacement des caches, puis nouveau téléchargement des données du jeu
     * - La mémoire des fiches (où trouver, runes, almanax) et des images est oubliée d'abord :
     *   elles se redemandent quand on les regarde, et rien ne réécrit un fichier effacé.
     */
    static func vider() async {
        //Mémoire oubliée, écritures en cours terminées
        await OuTrouverStore.shared.oublier()
        ForgemagieModele.shared.oublierCatalogue()
        AlmanaxStore.shared.oublier()
        ImagesDofusDB.shared.oublier()

        //Éléments vérifiés sous un dossier de Synfus
        let aEffacer = elements.filter { sousUneRacine($0, racines: racines) }

        //Effacement hors du fil principal
        await Task.detached(priority: .utility) {
            //Parcours des éléments, absents ignorés
            for url in aEffacer { try? FileManager.default.removeItem(at: url) }
        }.value

        //Nouveau téléchargement de la carte, des intérieurs, des quêtes, des classes et des indices
        await DonneesDuJeu.actualiser()
    }
}
