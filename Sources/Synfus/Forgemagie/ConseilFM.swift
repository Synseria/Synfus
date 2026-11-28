import Foundation

/**
 * Runes conseillées vers la cible de jet - Le jet parfait, ou le jet voulu ligne par ligne
 *
 * Chaque rune est jugée sur ses chances (`ProbabilitesFM`, modèle DoFocus) :
 * ce qu'elle fait avancer vers la cible quand elle passe, moins ce qu'un
 * neutre ou un échec coûte (son poids, payé par le reliquat s'il y en a et
 * qu'aucun over ni exo n'est exposé). Ordre des guides : les malus d'abord,
 * puis les lignes ordinaires, overs et exos en dernier. Une rune qui
 * passerait un plafond n'est pas proposée. Pur.
 */
enum ConseilFM {
    /** L'objet tel que le conseil le voit **/
    struct Etat: Equatable, Sendable {
        var objet: ObjetFM
        /** Jet min de chaque ligne naturelle, quand il est connu (palier des 80 %) **/
        var mins: [Int: Int] = [:]
        var reliquat: Double = 0
        /** Niveau de l'objet, s'il est reconnu : sous 170, tout passe mieux **/
        var niveau: Int?
    }

    struct Proposition: Equatable, Sendable {
        let rune: CatalogueFM.Rune
        /** La valeur de la ligne après un succès **/
        let apres: Int
        let issues: ProbabilitesFM.Issues
        /** Avance espérée vers la cible moins la perte espérée, en poids : ce qui classe **/
        let utilite: Double
        let raisons: [Raison]

        /** Chance de succès critique, en pourcents **/
        var critique: Int { Int((issues.critique * 100).rounded()) }
    }

    enum Raison: Equatable, Sendable {
        /** Comble `points` des `manque` points qui séparent la ligne de sa cible **/
        case comble(points: Int, manque: Int)
        /** Dépasse la cible d'autant de points **/
        case depasse(Int)
        /** La ligne pèse plus de 14 fois la rune : trop légère, elle passe moins bien **/
        case runeLegere
        /** La rune fait franchir 80 % du jet : elle passe moins bien **/
        case seuil80
        /** Passe le jet max : un over, qui passe surtout en neutre **/
        case over
        /** Une ligne que l'objet n'a pas **/
        case exo
        /** Une exo PA, PM ou PO : 1,5 % de chances, en critique seulement **/
        case exoLourde
        /** La perte d'un neutre ou d'un échec est couverte par le reliquat **/
        case reliquatCouvre
        /** La ligne est en malus : une perte n'y coûte que la moitié **/
        case malus
        /** Over ou exo alors que d'autres lignes restent à faire : à garder pour la fin **/
        case enDernier
        /** En moyenne, la rune fait perdre plus qu'elle ne fait avancer : s'arrêter, ou créer du reliquat **/
        case perteNette
    }

    /** Ce que pèse le risque face à l'avance : une perte se rattrape, mais coûte des runes **/
    static let poidsRisque = 0.5
    /** Ce que coûtent les points qui dépassent la cible, par point de poids **/
    static let poidsDepassement = 0.2

    /**
     * Propositions, la meilleure d'abord - Une par ligne (sa meilleure rune), `nombre` au plus
     *
     * Une ligne à sa cible ou au-delà n'en a pas ; une cible sur un effet que
     * l'objet n'a pas est une exo voulue.
     */
    static func propositions(_ etat: Etat, cibles: [Int: Int], catalogue: CatalogueFM, nombre: Int = 5) -> [Proposition] {
        //Lignes de l'objet, et exos voulues à zéro
        let objet = etat.objet
        let exosVoulues = cibles.keys.filter { objet.ligne($0) == nil }.sorted().map { ObjetFM.Ligne(effet: $0, valeur: 0, max: nil, exo: true) }
        let lignes = objet.lignes + exosVoulues
        func cible(_ ligne: ObjetFM.Ligne) -> Int { cibles[ligne.effet] ?? ligne.max ?? ligne.valeur }

        //Lignes ordinaires encore sous leur cible : overs et exos attendent qu'elles soient finies
        let ordinairesAFaire = Set(objet.lignes.filter { ligne in
            !ligne.exo && ligne.max.map { ligne.valeur < Swift.min($0, cible(ligne)) } == true
        }.map(\.effet))

        //Meilleure rune de chaque ligne sous sa cible
        let depassementsTotal = objet.poidsOverExoTotal(catalogue)
        var meilleures: [(groupe: Int, proposition: Proposition)] = []
        for ligne in lignes {
            let manque = cible(ligne) - ligne.valeur
            guard manque > 0, let effet = catalogue.effets[ligne.effet], let runes = catalogue.runes[ligne.effet] else { continue }
            let propres = runes.compactMap { rune -> (Int, Proposition)? in
                //Rune qui passerait un plafond : écartée
                guard !objet.depasseraitPlafond(rune, catalogue) else { return nil }
                let autres = depassementsTotal - (objet.poidsOverExo(ligne, catalogue) ?? 0)
                return proposition(rune, ligne: ligne, manque: manque, poids: effet.poids, etat: etat, catalogue: catalogue,
                                   autresDepassements: autres, ordinairesAFaire: ordinairesAFaire.subtracting([ligne.effet]))
            }
            if let meilleure = propres.min(by: { Self.avant($0, $1) }) { meilleures.append((meilleure.0, meilleure.1)) }
        }

        //Classement : malus, ordinaires, puis ce qui attend la fin ; à l'intérieur, l'utilité
        return Array(meilleures.sorted { Self.avant(($0.groupe, $0.proposition), ($1.groupe, $1.proposition)) }
            .map(\.proposition).prefix(nombre))
    }

    /**
     * Ordre de deux propositions - Le groupe, puis l'utilité, puis la rune la plus légère
     */
    private static func avant(_ a: (Int, Proposition), _ b: (Int, Proposition)) -> Bool {
        //Groupe, utilité décroissante, poids croissant
        if a.0 != b.0 { return a.0 < b.0 }
        if a.1.utilite != b.1.utilite { return a.1.utilite > b.1.utilite }
        return a.1.rune.poids < b.1.rune.poids
    }

    /**
     * Proposition d'une rune sur une ligne - Son groupe de classement et la proposition
     *
     * Groupes : 0 malus, 1 ordinaire, 2 over ou exo alors que des lignes ordinaires restent à faire.
     */
    private static func proposition(_ rune: CatalogueFM.Rune, ligne: ObjetFM.Ligne, manque: Int, poids: Double, etat: Etat,
                                    catalogue: CatalogueFM, autresDepassements: Double, ordinairesAFaire: Set<Int>) -> (Int, Proposition) {
        //Chances et valeur après un succès
        let issues = ProbabilitesFM.issues(rune, objet: etat.objet, min: etat.mins[ligne.effet], niveau: etat.niveau, catalogue: catalogue)
        let apres = ligne.valeur + rune.puissance
        let utile = Swift.min(rune.puissance, manque)
        let depasse = Swift.max(0, rune.puissance - manque)

        //Perte d'un neutre ou d'un échec : la moitié sur un malus, payée par le reliquat si rien n'est exposé
        let malus = ligne.valeur < 0
        let perte = rune.poids * (malus ? 0.5 : 1)
        let perteNette = autresDepassements > 0 ? perte : Swift.max(0, perte - etat.reliquat)

        //Avance espérée, moins le risque et les points perdus au-delà de la cible
        let avance = issues.passe * Double(utile) * poids
        let utilite = avance - poidsRisque * (issues.neutre + issues.echec) * perteNette - poidsDepassement * Double(depasse) * poids

        //Nature de la ligne visée
        let exo = ligne.exo || ligne.max == nil
        let over = !exo && ligne.max.map { apres > $0 } == true
        let enDernier = (exo || over) && !ordinairesAFaire.isEmpty

        //Raisons, dans l'ordre où elles se lisent
        var raisons: [Raison] = [.comble(points: utile, manque: manque)]
        if depasse > 0 { raisons.append(.depasse(depasse)) }
        if malus { raisons.append(.malus) }
        if exo { raisons.append(ProbabilitesFM.exosLourdes.contains(rune.effet) ? .exoLourde : .exo) }
        if over { raisons.append(.over) }
        if !exo, ligne.valeur > 14 * rune.puissance { raisons.append(.runeLegere) }
        if !exo, !over, let max = ligne.max, Self.franchit80(avant: ligne.valeur, apres: apres, min: etat.mins[ligne.effet], max: max) {
            raisons.append(.seuil80)
        }
        if perte > 0, perteNette == 0 { raisons.append(.reliquatCouvre) }
        if enDernier { raisons.append(.enDernier) }
        if utilite < 0 { raisons.append(.perteNette) }

        //Groupe et proposition
        let groupe = malus ? 0 : enDernier ? 2 : 1
        return (groupe, Proposition(rune: rune, apres: apres, issues: issues, utilite: utilite, raisons: raisons))
    }

    /**
     * Rune qui arrive au-delà de 80 % du jet - Entre min et max quand le min est connu
     */
    static func franchit80(avant: Int, apres: Int, min: Int?, max: Int) -> Bool {
        //Position après la rune, entre min et max, sinon sur le max
        let bas = min ?? 0
        guard max > bas else { return false }
        return Double(apres - bas) / Double(max - bas) >= 0.8
    }
}
