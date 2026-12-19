import Foundation

/**
 * Chances d'une rune - Succès critique, neutre et échec, sur le modèle DoFocus
 *
 * Le jeu ne publie aucune formule. DoFocus en a ajusté une sur 225 896 clics
 * relevés en vidéo (constantes lues dans son simulateur public, recherche
 * `docs/plans/forgemagie-astuces.md` §2.1) ; elle recoupe les relevés de la
 * 1.27 et le repassage à 15 % des forums. Une difficulté `d` s'additionne :
 * base, rune trop légère pour la ligne (au-delà de 14 fois sa puissance),
 * qualité des autres lignes, over ou palier des 80 %, objet bas niveau. Pur.
 */
enum ProbabilitesFM {
    /** Les trois issues d'une rune, en probabilités de 0 à 1 **/
    struct Issues: Equatable, Sendable {
        let critique: Double
        let neutre: Double
        var echec: Double { Swift.max(0, 1 - critique - neutre) }
        /** La rune s'applique : critique ou neutre **/
        var passe: Double { critique + neutre }
    }

    /** PA, PM, PO : leur exo ne passe qu'en critique, à 1,5 % **/
    static let exosLourdes: Set<Int> = [111, 128, 117]
    /** Exo PA ou PM : l'objet compte comme parfait (qualité 1) **/
    static let exosParfaites: Set<Int> = [111, 128]
    /** Le plafond de poids : par ligne (valeur ≤ max(max, 101 ÷ poids)) et pour tous les dépassements de l'objet **/
    static let plafond = 101.0

    // MARK: - Difficulté

    /**
     * Qualité des autres lignes - Leur part du jet max atteinte, pondérée par leur poids
     *
     * De 0 à 1 ; 1 avec une exo PA ou PM sur l'objet. Seule la ligne visée n'y entre pas.
     */
    static func qualite(_ objet: ObjetFM, sauf effet: Int, catalogue: CatalogueFM) -> Double {
        //Exo PA ou PM : l'objet compte comme parfait
        if objet.lignes.contains(where: { $0.exo && $0.valeur > 0 && exosParfaites.contains($0.effet) }) { return 1 }

        //Part du max des autres lignes naturelles positives
        var atteint = 0.0, total = 0.0
        for ligne in objet.lignes where ligne.effet != effet && !ligne.exo {
            guard let max = ligne.max, max > 0, let poids = catalogue.effets[ligne.effet]?.poids else { continue }
            atteint += poids * Double(Swift.min(Swift.max(ligne.valeur, 0), max))
            total += poids * Double(max)
        }
        return total > 0 ? atteint / total : 0
    }

    /**
     * Issues d'une rune sur l'objet - `niveau` : celui de l'objet, 200 s'il n'est pas connu
     *
     * `min` : le jet min naturel de la ligne visée, s'il est connu.
     */
    static func issues(_ rune: CatalogueFM.Rune, objet: ObjetFM, min: Int?, niveau: Int?, catalogue: CatalogueFM) -> Issues {
        //Ligne visée, qualité des autres et poids d'un point
        let ligne = objet.ligne(rune.effet)
        let q = qualite(objet, sauf: rune.effet, catalogue: catalogue)
        let poids = catalogue.effets[rune.effet]?.poids ?? 0

        //Exo : une ligne que l'objet n'a pas de base
        guard let ligne, !ligne.exo, let max = ligne.max else {
            return exo(rune, valeur: ligne?.valeur ?? 0, poids: poids, qualite: q)
        }

        //Base, rune trop légère pour la ligne, qualité des autres lignes
        let apres = ligne.valeur + rune.puissance
        var d = 5 + 4 * rune.poids * Swift.max(0, Double(ligne.valeur) / Double(rune.puissance) - 14) + 60 * pow(q, 12)

        //Over, ou palier des 80 % mesuré entre min et max après la rune (aucun sur une ligne fixe)
        let over = apres > max
        if over {
            d += 65 + 4 * Double(apres - max) * poids
        } else if let min, max > min {
            if Double(apres - min) / Double(max - min) >= 0.8 { d += 45 }
        } else if min == nil, max > 0, Double(apres) / Double(max) >= 0.8 {
            d += 45
        }

        //Objet bas niveau : plus facile
        let n = niveau ?? 200
        if n < 170 { d -= 20 * Swift.max(0, 1.1 - q) }
        if n < 100 { d -= 15 }

        //Issues tirées de la difficulté, en pourcents
        let critique = Swift.min(100, Swift.max(2, (100 - d) / 2))
        let neutreBrut: Double
        if over {
            neutreBrut = Swift.max(5, 40 - 0.375 * (d - 100))
        } else {
            neutreBrut = d <= 100 ? Swift.min(50, 100 - critique) : 50 - 0.375 * (d - 100)
        }
        let neutre = Swift.min(Swift.max(0, neutreBrut), 100 - critique)
        return Issues(critique: critique / 100, neutre: neutre / 100)
    }

    /**
     * Issues d'une exo - Lourde (PA, PM, PO) en critique seul, légère selon son poids
     *
     * Légère : la chance de passer baisse avec le poids de la ligne après la
     * rune (57 % jusqu'à 2, 19 % à 15, nulle à 25 où seul 1 % de critique
     * reste), plus dure sur un objet presque parfait ; un critique sur 13.
     */
    static func exo(_ rune: CatalogueFM.Rune, valeur: Int, poids: Double, qualite q: Double) -> Issues {
        //Exo lourde : critique seul
        if exosLourdes.contains(rune.effet) { return Issues(critique: 0.015, neutre: 0) }

        //Chance de passer selon le poids de la ligne après la rune
        let w = Double(valeur + rune.puissance) * poids
        let base: Double
        switch w {
        case ...2:
            base = 0.57
        case ..<15:
            base = 0.57 + (0.19 - 0.57) * (w - 2) / 13
        case ..<25:
            base = 0.19 * (25 - w) / 10
        default:
            return Issues(critique: 0.01, neutre: 0)
        }

        //Plus dure sur un objet presque parfait ; un critique sur 13
        let passe = Swift.min(1, base * exp(1.2 * (0.85 - q)))
        let critique = Swift.max(0.01, 0.077 * passe)
        return Issues(critique: critique, neutre: Swift.max(0, passe - critique))
    }

    // MARK: - Plafonds

    /**
     * Plafond d'une ligne - Sa valeur ne dépasse pas son jet max, ni 101 de poids au-delà
     *
     * `max` : le jet max naturel, 0 pour une exo ; `nil` s'il n'est pas connu.
     */
    static func plafondLigne(max: Int?, poids: Double) -> Int? {
        //Plafond inconnu sans max ni poids
        guard let max, poids > 0 else { return nil }
        return Swift.max(max, Int((plafond / poids + 1e-9).rounded(.down)))
    }
}
