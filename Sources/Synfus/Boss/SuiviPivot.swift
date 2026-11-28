/**
 * Case du perso relue sur le plateau pendant son tour - Pivot déplacé seulement sur une case confirmée
 *
 * Le jeu cerne de blanc la case du perso actif, sort préparé ou non. Une case
 * vue deux relevés de suite devient le pivot ; une case vue une seule fois ne
 * change rien : un liseré aperçu un instant (la case visée d'un sort, un
 * reflet) ne déplace ni n'efface le pivot. Le perso arrivé ailleurs, sa
 * nouvelle case se confirme au relevé suivant. Pur.
 */
struct SuiviPivot: Equatable, Sendable {
    /** Dernière case vue cernée, confirmée ou non **/
    private(set) var vue: GrilleIso.Case?

    /**
     * Relevé du plateau - La case à marquer comme pivot, `nil` si rien ne change
     *
     * `contour` : la case cernée de blanc, `nil` si aucune ne l'est nettement
     * (perso en marche, contour caché) ; `pivot` : celui en place.
     */
    mutating func lu(contour: GrilleIso.Case?, pivot: GrilleIso.Case?) -> GrilleIso.Case? {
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
        //Effacement de la case vue
        vue = nil
    }
}
