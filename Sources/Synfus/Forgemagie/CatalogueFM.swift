import Foundation

/// Les effets que la forgemagie touche et les runes qui les posent, tirés de
/// DofusDB : `GET /effects` (poids par point `effectPowerRate`, gabarit du
/// libellé, effet opposé = son malus) et `GET /items?typeId=78` (les runes).
/// Pur : les réponses lui sont données.
struct CatalogueFM: Equatable, Sendable {
    struct Effet: Equatable, Sendable {
        let id: Int
        /// Le poids d'un point de la caractéristique (Force 1, Vitalité 0,2, PA 100).
        let poids: Double
        /// Le nom tel que le jeu l'écrit après la valeur : « Force », « Dommages Terre ».
        let nom: String
        /// La valeur est un pourcentage (« 5% Résistance Terre ») : un autre effet
        /// que la résistance fixe du même nom.
        let pourcent: Bool
        /** Caractéristique du jeu (son icône, la recherche d'un objet) ; `nil` dans un catalogue d'avant **/
        var caracteristique: Int? = nil
        /** Effet opposé : le malus, tel que les objets l'écrivent **/
        var oppose: Int? = nil
    }

    /// Le rang d'une rune : trois d'un rang se fusionnent en une du suivant.
    enum Rang: Int, Comparable, Sendable, CaseIterable {
        case simple, pa, ra
        static func < (a: Rang, b: Rang) -> Bool { a.rawValue < b.rawValue }
    }

    struct Rune: Equatable, Sendable {
        /// Son nom dans le jeu, à chercher à l'hôtel de vente : « Rune Pa Fo ».
        let nom: String
        let effet: Int
        /// Les points qu'elle ajoute (Rune Vi 5, Pa Vi 15, Ra Vi 50).
        let puissance: Int
        let rang: Rang
        /// Sa « densité » dans le jeu : puissance × poids par point.
        let poids: Double
    }

    private struct Libelle: Hashable {
        let nom: String
        let pourcent: Bool
    }

    /// Les homonymes restent groupés pour refuser une lecture ambiguë.
    private let parLibelle: [Libelle: [Effet]]
    let effets: [Int: Effet]
    /// Par effet, ses runes du plus léger au plus lourd.
    let runes: [Int: [Rune]]
    /** Icône de chaque caractéristique, son nom de fichier chez DofusDB (« tx_vitality ») **/
    let icones: [Int: String]

    // MARK: - Réponses de DofusDB

    struct EffetDofusDB: Codable, Sendable {
        static let champs = ["id", "effectPowerRate", "description", "characteristic", "oppositeId"]
        let id: Int
        let effectPowerRate: Double?
        let description: [String: String]?
        var characteristic: Int? = nil
        var oppositeId: Int? = nil
    }

    /** Caractéristique du jeu et le nom de son icône **/
    struct CaracteristiqueDofusDB: Codable, Sendable {
        static let champs = ["id", "asset"]
        let id: Int
        let asset: String?
    }

    struct ObjetDofusDB: Codable, Sendable {
        static let champs = ["name", "effects"]
        struct EffetObjet: Codable, Sendable { let effectId: Int; let from: Int }
        let name: [String: String]?
        let effects: [EffetObjet]?
    }

    /// Le catalogue des runes et de leurs effets. Un malus se lit comme une
    /// valeur négative de l'effet positif : l'effet opposé ne sert pas. Une rune sans effet (signature),
    /// à puissance nulle (chasse) ou dont l'effet n'a pas de poids n'en fait pas
    /// partie. Le rang suit la puissance : la plus faible d'un effet est simple.
    init(effets reponseEffets: [EffetDofusDB], runes reponseRunes: [ObjetDofusDB],
         caracteristiques: [CaracteristiqueDofusDB] = [], langue: String = "fr") {
        var effets: [Int: Effet] = [:]
        for effet in reponseEffets {
            guard let poids = effet.effectPowerRate, poids > 0 else { continue }
            let gabarit = effet.description?[langue] ?? effet.description?["fr"] ?? ""
            // `effectPowerRate` est un flottant simple (0,2 lu 0,20000000298) : au
            // millième, 505 Vitalité pèsent 101 tout rond, le plafond.
            effets[effet.id] = Effet(id: effet.id, poids: (poids * 1000).rounded() / 1000, nom: Self.nom(gabarit: gabarit),
                                     pourcent: gabarit.contains("#2%"), caracteristique: effet.characteristic,
                                     oppose: effet.oppositeId)
        }
        var parEffet: [Int: [Int: String]] = [:]
        for objet in reponseRunes {
            guard let premier = objet.effects?.first, premier.from > 0, effets[premier.effectId] != nil else { continue }
            parEffet[premier.effectId, default: [:]][premier.from] = objet.name?[langue] ?? objet.name?["fr"] ?? ""
        }
        var runes: [Int: [Rune]] = [:]
        for (effet, noms) in parEffet {
            let poids = effets[effet]?.poids ?? 0
            runes[effet] = noms.keys.sorted().enumerated().compactMap { index, puissance in
                Rang(rawValue: index).map {
                    Rune(nom: noms[puissance] ?? "", effet: effet, puissance: puissance, rang: $0, poids: Double(puissance) * poids)
                }
            }
        }
        self.effets = effets
        parLibelle = Dictionary(grouping: effets.values) {
            Libelle(nom: Ressemblance.normaliser($0.nom), pourcent: $0.pourcent)
        }
        self.runes = runes
        icones = Dictionary(caracteristiques.compactMap { c in c.asset.map { (c.id, $0) } }, uniquingKeysWith: { premier, _ in premier })
    }

    /**
     * Effet d'une ligne d'objet tel que DofusDB l'écrit - L'effet du catalogue et son signe
     *
     * Un malus est écrit par l'effet opposé (153 « −Vitalité ») : il se lit
     * comme une valeur négative de l'effet positif.
     */
    func effet(deLObjet id: Int) -> (effet: Int, signe: Int)? {
        //Effet du catalogue lui-même
        if effets[id] != nil { return (id, 1) }

        //Malus : l'effet dont c'est l'opposé
        return effets.values.first { $0.oppose == id }.map { ($0.id, -1) }
    }

    /**
     * Icône de la caractéristique d'un effet - `nil` sans caractéristique connue
     */
    func icone(_ effet: Int) -> URL? {
        //Caractéristique de l'effet et son fichier
        guard let caracteristique = effets[effet]?.caracteristique, let asset = icones[caracteristique] else { return nil }
        return DofusDB.iconeCaracteristique(asset)
    }

    /// « #1{{~1~2 à }}#2 Dommage{{~ps}}{{~zs}} Terre » → « Dommages Terre » :
    /// valeurs ôtées, au pluriel (le jeu écrit « 16 Chance », « 3 Dommages Terre »).
    static func nom(gabarit: String) -> String {
        gabarit
            .replacing(/\{\{~1~2[^}]*\}\}/, with: "")
            .replacing(/#\d/, with: "")
            .replacing("{{~ps}}", with: "s")
            .replacing(/\{\{[^}]*\}\}/, with: "")
            .replacing(/^\s*%\s*/, with: "")
            .trimmingCharacters(in: .whitespaces)
    }

    /// Les fautes de lecture tolérées sur un nom : une, deux à partir de dix lettres.
    static func fautesTolerees(_ nom: String) -> Int { nom.count >= 10 ? 2 : 1 }

    /// L'effet dont le nom ressemble le plus au texte lu, à `fautesTolerees`
    /// près ; `nil` si deux effets ressemblent autant (« PA » et « PM » à une
    /// faute) : mieux vaut ne rien lire que lire faux.
    func effet(nomme lu: String, pourcent: Bool) -> Effet? {
        let cherche = Ressemblance.normaliser(lu)
        guard !cherche.isEmpty else { return nil }
        if let exacts = parLibelle[Libelle(nom: cherche, pourcent: pourcent)] {
            return exacts.count == 1 ? exacts.first : nil
        }
        let forme = Ressemblance.Forme(cherche)
        let tolerance = Self.fautesTolerees(cherche)
        var scoreMin = tolerance + 1
        var meilleur: Effet?
        for (cle, groupe) in parLibelle where cle.pourcent == pourcent {
            let limite = min(scoreMin, tolerance)
            let ecart = abs(cle.nom.count - cherche.count)
            guard ecart <= limite,
                  let distance = Ressemblance.distanceDansTexte(Ressemblance.Forme(cle.nom), forme, auPlus: limite - ecart)
            else { continue }
            let score = distance + ecart
            if score < scoreMin {
                meilleur = groupe.count == 1 ? groupe.first : nil
            } else {
                meilleur = nil
            }
            scoreMin = score
        }
        return meilleur
    }
}
