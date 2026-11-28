import Foundation

/**
 * Objet épinglé de la forgemagie - L'objet reconnu et la cible de chacune de ses lignes
 *
 * Gardé dans les préférences : reposé sur l'atelier, il retrouve ses cibles
 * sans rien régler de nouveau (overs en boucle sur un même objet). Une cible
 * sur un effet que l'objet n'a pas est une exo voulue. Pur.
 */
struct ObjetFMEpingle: Codable, Equatable, Sendable {
    let objet: ObjetConnu
    /** Cible de chaque effet, quand elle n'est pas le jet max **/
    var cibles: [Int: Int]

    /**
     * Liste avec un objet épinglé ou désépinglé - Un seul exemplaire par objet, le dernier en tête
     */
    static func basculer(_ objet: ObjetConnu, cibles: [Int: Int], dans liste: [ObjetFMEpingle]) -> [ObjetFMEpingle] {
        //Désépinglé s'il y était
        guard !liste.contains(where: { $0.objet.id == objet.id }) else { return liste.filter { $0.objet.id != objet.id } }

        //Épinglé en tête
        return [ObjetFMEpingle(objet: objet, cibles: cibles)] + liste
    }

    /**
     * Liste avec les cibles d'un objet épinglé à jour - Inchangée s'il ne l'est pas
     */
    static func cibles(_ cibles: [Int: Int], de id: Int, dans liste: [ObjetFMEpingle]) -> [ObjetFMEpingle] {
        //Cibles remplacées sur l'objet épinglé
        liste.map { $0.objet.id == id ? ObjetFMEpingle(objet: $0.objet, cibles: cibles) : $0 }
    }
}
