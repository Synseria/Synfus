import Foundation

/// Un objet sur l'établi de forgemagie : ses lignes, leur jet naturel, et ce
/// que pèsent leurs dépassements. Une ligne en malus garde l'effet positif,
/// à valeur négative (« -10 Chance » : Chance à −10). Pur.
struct ObjetFM: Equatable, Sendable {
    struct Ligne: Equatable, Sendable {
        let effet: Int
        var valeur: Int
        /// Le jet max naturel ; `nil` pour une exo, ou une case mal lue.
        let max: Int?
        /// Une ligne que l'objet n'a pas de base : ni min ni max (« - »).
        var exo = false
    }

    var lignes: [Ligne]

    /// Le plafond des dépassements : par ligne (101 Force, 505 Vitalité, 1 PA au-delà
    /// de 0), et la somme over + exo de tout l'objet (`ProbabilitesFM.plafond`).
    static let plafondOverExo = ProbabilitesFM.plafond

    func ligne(_ effet: Int) -> Ligne? { lignes.first { $0.effet == effet } }

    /// Les valeurs par effet : ce que deux lectures de la table comparent.
    var valeurs: [Int: Int] { Dictionary(lignes.map { ($0.effet, $0.valeur) }, uniquingKeysWith: { premiere, _ in premiere }) }

    /// Le poids de l'objet : chaque point pèse le poids de sa caractéristique.
    func poids(_ catalogue: CatalogueFM) -> Double {
        lignes.reduce(0) { $0 + Double($1.valeur) * (catalogue.effets[$1.effet]?.poids ?? 0) }
    }

    /// Le poids des jets max naturels : au-delà, chaque rune est plus risquée.
    func poidsMax(_ catalogue: CatalogueFM) -> Double {
        lignes.reduce(0) { $0 + Double($1.max ?? 0) * (catalogue.effets[$1.effet]?.poids ?? 0) }
    }

    /// Ce qu'une ligne pèse au-dessus de son jet max naturel, entière pour une
    /// exo ; `nil` quand son max n'a pas été lu.
    static func poidsOverExo(valeur: Int, max: Int?, exo: Bool, poids: Double) -> Double? {
        guard exo || max != nil else { return nil }
        return Double(Swift.max(0, valeur - (exo ? 0 : max ?? 0))) * poids
    }

    /// Ce que pèse le dépassement de la ligne ; `nil` sans max lu.
    func poidsOverExo(_ ligne: Ligne, _ catalogue: CatalogueFM) -> Double? {
        catalogue.effets[ligne.effet].flatMap { Self.poidsOverExo(valeur: ligne.valeur, max: ligne.max, exo: ligne.exo, poids: $0.poids) }
    }

    /**
     * Poids des dépassements de tout l'objet - Overs et exos, `nil` ignorés
     */
    func poidsOverExoTotal(_ catalogue: CatalogueFM) -> Double {
        //Somme des dépassements connus
        lignes.reduce(0) { $0 + (poidsOverExo($1, catalogue) ?? 0) }
    }

    /**
     * Rune qui passerait un plafond - Celui de sa ligne, ou celui de tout l'objet
     *
     * Ligne : sa valeur ne dépasse pas son jet max ni 101 de poids (une exo n'a
     * pas de jet max). Objet : la somme des overs et exos ne dépasse pas 101.
     * Une rune qui n'aggrave rien (ligne déjà au-delà, en malus) passe.
     */
    func depasseraitPlafond(_ rune: CatalogueFM.Rune, _ catalogue: CatalogueFM) -> Bool {
        //Poids d'un point de la ligne
        guard let poids = catalogue.effets[rune.effet]?.poids else { return false }

        //Ligne après la rune : une ligne absente devient une exo
        let ligne = ligne(rune.effet)
        let avant = ligne?.valeur ?? 0
        let apres = avant + rune.puissance
        let exo = ligne?.exo ?? true

        //Plafond de la ligne
        if let plafond = ProbabilitesFM.plafondLigne(max: exo ? 0 : ligne?.max, poids: poids), apres > plafond, apres > avant { return true }

        //Plafond de l'objet : ses dépassements, la ligne remplacée par sa valeur après la rune
        guard let depassementAvant = Self.poidsOverExo(valeur: avant, max: ligne?.max, exo: exo, poids: poids),
              let depassementApres = Self.poidsOverExo(valeur: apres, max: ligne?.max, exo: exo, poids: poids)
        else { return false }
        let total = poidsOverExoTotal(catalogue) - depassementAvant + depassementApres
        return depassementApres > depassementAvant && total > Self.plafondOverExo + 1e-9
    }
}
