import Foundation

/**
 * Objets candidats d'une lecture de l'atelier, chez DofusDB - Ceux qui portent ses lignes, bornes comprises
 *
 * Jusqu'à trois lignes positives, chacune par
 * sa caractéristique et ses bornes (`$and` de `$elemMatch` ; l'identifiant
 * d'effet ne se filtre pas ainsi chez DofusDB, la caractéristique si).
 */
enum ObjetsConnusDofusDB {
    /** Lignes au plus dans une requête : assez pour un seul objet, l'URL reste courte **/
    static let lignesParRequete = 3

    /** Requête prête : ses filtres, et la clé qui la distingue d'une autre **/
    struct Requete: Equatable, Sendable {
        let cle: String
        let filtres: [URLQueryItem]
        let lignes: [ObjetConnu.LigneLue]

        /// Un chiffre erroné peut exclure le bon objet de la requête exacte.
        func replis(catalogue: CatalogueFM) -> [Requete] {
            guard ObjetConnu.ecartsTolere(lignes.count) > 0 else { return [] }
            return lignes.indices.compactMap { index in
                var paire = lignes
                paire.remove(at: index)
                return ObjetsConnusDofusDB.requete(paire, catalogue: catalogue)
            }
        }
    }

    /**
     * Requête des candidats d'une lecture - `nil` sans ligne positive à caractéristique connue
     *
     * Les lignes les plus lourdes d'abord : leurs bornes sont les plus rares.
     */
    static func requete(_ lues: [ObjetConnu.LigneLue], catalogue: CatalogueFM) -> Requete? {
        //Lignes positives avec leur caractéristique, les plus lourdes d'abord
        let lignes = lues
            .compactMap { ligne in catalogue.effets[ligne.effet].flatMap { effet in
                effet.caracteristique.map { (ligne, $0, Double(ligne.max) * effet.poids) } } }
            .filter { $0.0.min > 0 }
            .sorted { ($0.2, $0.0.effet) > ($1.2, $1.0.effet) }
            .prefix(lignesParRequete)
        guard !lignes.isEmpty else { return nil }

        //Une condition par ligne ; une valeur fixe (min = max) n'a pas de `to` à comparer
        var filtres: [URLQueryItem] = []
        for (rang, (ligne, caracteristique, _)) in lignes.enumerated() {
            let prefixe = "$and[\(rang)][effects][$elemMatch]"
            filtres.append(URLQueryItem(name: "\(prefixe)[characteristic]", value: "\(caracteristique)"))
            filtres.append(URLQueryItem(name: "\(prefixe)[from]", value: "\(ligne.min)"))
            if ligne.max != ligne.min { filtres.append(URLQueryItem(name: "\(prefixe)[to]", value: "\(ligne.max)")) }
        }

        //Retour de la requête et de sa clé
        let cle = lignes.map { "\($0.1):\($0.0.min)-\($0.0.max)" }.sorted().joined(separator: " ")
        return Requete(cle: cle, filtres: filtres, lignes: lignes.map { $0.0 })
    }

    /// Sans réponse exacte, comparer toutes les paires avant de décider si le résultat est unique.
    static func candidats(_ requete: Requete, catalogue: CatalogueFM) async throws -> [ObjetConnu] {
        guard let exacts = try await pageComplete(requete, catalogue: catalogue) else { return [] }
        guard exacts.isEmpty else { return exacts }
        var possibles = Set<ObjetConnu>()
        for paire in requete.replis(catalogue: catalogue) {
            try Task.checkCancellation()
            guard let objets = try await pageComplete(paire, catalogue: catalogue) else { return [] }
            possibles.formUnion(objets)
        }
        return Array(possibles)
    }

    /// Une page tronquée pourrait cacher un deuxième candidat tout aussi plausible.
    private static func pageComplete(_ requete: Requete, catalogue: CatalogueFM) async throws -> [ObjetConnu]? {
        //Une page d'objets, leurs effets compris
        let page: DofusDB.Page<ObjetConnu.Reponse> = try await DofusDB.page(
            "items", requete.filtres + DofusDB.selection(ObjetConnu.Reponse.champs)
                + [URLQueryItem(name: "$limit", value: "\(DofusDB.parPage)")])

        guard page.total <= page.data.count else { return nil }
        return page.data.map { ObjetConnu($0, catalogue: catalogue) }
    }
}
