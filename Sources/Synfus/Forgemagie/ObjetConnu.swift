import Foundation

/**
 * Objet du jeu reconnu sur l'atelier - Ses jets naturels tirés de DofusDB, pas de l'OCR
 *
 * L'atelier ne montre pas le nom de l'objet, et sa table défile : il se
 * reconnaît à ses lignes, chacune avec son min et son max, comparées à celles
 * des objets de DofusDB. Reconnu, il donne toutes ses lignes (même celles hors
 * de la vue) et leurs bornes exactes. Pur.
 */
struct ObjetConnu: Codable, Equatable, Hashable, Sendable {
    /** Jet naturel d'une ligne : un malus a des bornes négatives **/
    struct Jet: Codable, Equatable, Hashable, Sendable {
        let effet: Int
        let min: Int
        let max: Int
    }

    /** Ligne lue sur l'atelier, telle que la reconnaissance la compare **/
    struct LigneLue: Equatable, Sendable {
        let effet: Int
        let min: Int
        let max: Int
    }

    let id: Int
    let noms: [String: String]
    let niveau: Int
    /** Icône de l'objet chez DofusDB (`DofusDB.imageObjet`) **/
    let icone: Int?
    let jets: [Jet]

    /**
     * Nom dans la langue de l'interface - Le français à défaut
     */
    func nom(_ langue: String) -> String {
        //Nom traduit, sinon français, sinon vide
        noms[langue] ?? noms["fr"] ?? ""
    }

    /**
     * Jet naturel d'un effet - `nil` si l'objet ne l'a pas (une exo)
     */
    func jet(_ effet: Int) -> Jet? {
        //Premier jet de cet effet
        jets.first { $0.effet == effet }
    }

    // MARK: - Réponse de DofusDB

    /** Objet tel que DofusDB le rend **/
    struct Reponse: Codable, Sendable {
        static let champs = ["id", "name", "level", "iconId", "effects"]

        /** Effet d'un objet : `to` vaut 0 pour une valeur fixe **/
        struct Effet: Codable, Sendable {
            let effectId: Int
            let from: Int
            let to: Int
        }

        let id: Int
        let name: [String: String]?
        let level: Int?
        let iconId: Int?
        let effects: [Effet]?
    }

    init(id: Int, noms: [String: String], niveau: Int, icone: Int?, jets: [Jet]) {
        self.id = id
        self.noms = noms
        self.niveau = niveau
        self.icone = icone
        self.jets = jets
    }

    /**
     * Objet tiré d'une réponse de DofusDB - Ses lignes que la forgemagie touche
     *
     * Les autres (dommages d'une arme, effets sans rune) ne sont pas des jets.
     */
    init(_ reponse: Reponse, catalogue: CatalogueFM) {
        //Jets des effets du catalogue, malus en négatif
        let jets = (reponse.effects ?? []).compactMap { effet -> Jet? in
            //Effet sans rune : ignoré
            guard let (id, signe) = catalogue.effet(deLObjet: effet.effectId) else { return nil }

            //Bornes, une valeur fixe a `to` à 0
            let haut = Swift.max(effet.from, effet.to)
            return signe > 0 ? Jet(effet: id, min: effet.from, max: haut) : Jet(effet: id, min: -haut, max: -effet.from)
        }

        //Objet et noms en français, anglais et espagnol
        self.init(id: reponse.id, noms: (reponse.name ?? [:]).filter { ["fr", "en", "es"].contains($0.key) },
                  niveau: reponse.level ?? 0, icone: reponse.iconId, jets: jets)
    }

    // MARK: - Reconnaissance

    /**
     * Correspondance d'un jet et d'une ligne lue - Les bornes, dans un sens ou dans l'autre
     *
     * Le jeu écrit les bornes d'un malus du plus faible au plus fort, ou l'inverse.
     */
    static func correspond(_ jet: Jet, _ ligne: LigneLue) -> Bool {
        //Même effet, mêmes bornes
        jet.effet == ligne.effet && Set([jet.min, jet.max]) == Set([ligne.min, ligne.max])
    }

    /** Lignes lues qui peuvent contredire un objet sans l'écarter : un min ou un max mal lu **/
    static func ecartsTolere(_ lues: Int) -> Int { lues >= 3 ? 1 : 0 }

    /**
     * Lignes lues qui contredisent un objet - Absentes de ses jets, ou d'autres bornes
     */
    static func ecarts(_ objet: ObjetConnu, _ lignes: [LigneLue]) -> Int {
        //Compte des lignes sans jet correspondant
        lignes.filter { ligne in !objet.jets.contains { correspond($0, ligne) } }.count
    }

    /**
     * Objet reconnu parmi des candidats - `nil` sans candidat sûr
     *
     * Un candidat garde au plus `ecartsTolere` lignes qui le contredisent, et
     * l'emporte seul : deux objets qui conviennent autant, c'est ne pas savoir.
     * Deux lignes au moins doivent concorder, sauf objet à une seule ligne.
     */
    static func reconnaitre(_ lignes: [LigneLue], parmi candidats: [ObjetConnu]) -> ObjetConnu? {
        //Rien à comparer
        guard !lignes.isEmpty else { return nil }

        //Candidats qui conviennent, avec leurs lignes concordantes
        let tolere = ecartsTolere(lignes.count)
        let convenables = Set(candidats).compactMap { objet -> (objet: ObjetConnu, accords: Int)? in
            let ecarts = ecarts(objet, lignes)
            let accords = lignes.count - ecarts
            guard ecarts <= tolere, accords >= Swift.min(2, objet.jets.count) else { return nil }
            return (objet, accords)
        }

        //Le meilleur, s'il l'est seul
        let meilleur = convenables.map(\.accords).max()
        let premiers = convenables.filter { $0.accords == meilleur }
        return premiers.count == 1 ? premiers[0].objet : nil
    }

    /**
     * Lecture qui contredit l'objet reconnu - Un autre objet est sur l'atelier
     *
     * Toutes les lignes lues en désaccord quand il y en a une ou deux, deux au
     * moins au-delà : un min ou un max mal lu ne fait pas changer d'objet.
     */
    func contreditPar(_ lignes: [LigneLue]) -> Bool {
        //Désaccords lus
        let ecarts = Self.ecarts(self, lignes)

        //Toutes en désaccord sur peu de lignes, deux au moins sinon
        return !lignes.isEmpty && ecarts >= Swift.min(lignes.count, 2)
    }
}
