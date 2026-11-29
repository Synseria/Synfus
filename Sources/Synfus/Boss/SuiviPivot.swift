/**
 * Case du perso relue sur le plateau pendant son tour - Pivot déplacé seulement sur une case confirmée
 *
 * Le jeu cerne de blanc la case du perso actif, et aussi la case visée par un
 * sort préparé : tant qu'un sort est armé, et quelques relevés après (le
 * liseré de la cible reste le temps du lancer), aucun contour n'est pris — le
 * perso ne marche pas sort armé, son pivot ne bouge pas. Hors de là, une case
 * vue deux relevés de suite devient le pivot ; une case vue une seule fois ne
 * change rien (un reflet ne déplace ni n'efface le pivot). Pur.
 */
struct SuiviPivot: Equatable, Sendable {
    /** Dernière case vue cernée, confirmée ou non **/
    private(set) var vue: GrilleIso.Case?
    /** Relevés encore ignorés depuis que le sort a été désarmé **/
    private var attente = 0

    /** Relevés ignorés après un sort armé : le liseré de sa cible reste le temps du lancer **/
    static let relevesApresSort = 3

    /**
     * Relevé du plateau - La case à marquer comme pivot, `nil` si rien ne change
     *
     * `contour` : la case cernée de blanc, `nil` si aucune ne l'est nettement
     * (perso en marche, contour caché) ; `pivot` : celui en place ; `sortArme` :
     * des cases sont bleuies par la portée d'un sort sur ce relevé.
     */
    mutating func lu(contour: GrilleIso.Case?, pivot: GrilleIso.Case?, sortArme: Bool) -> GrilleIso.Case? {
        //Sort armé : le contour peut être sa cible, rien n'est pris jusqu'après le lancer
        if sortArme {
            attente = Self.relevesApresSort
            vue = nil
            return nil
        }

        //Sort à peine désarmé : le liseré de la cible peut rester
        if attente > 0 {
            attente -= 1
            vue = nil
            return nil
        }

        //Rien de net : le pivot reste
        guard let contour else { return nil }

        //Seconde lecture identique ailleurs que le pivot : le perso y est
        let confirmee = vue == contour
        vue = contour

        //Retour de la case à marquer
        return confirmee && contour != pivot ? contour : nil
    }

    /**
     * Oubli de la case vue - Autre grille, autre perso, autre tour
     */
    mutating func oublier() {
        //Effacement de la case vue et de l'attente
        vue = nil
        attente = 0
    }
}
