/**
 * Case du perso relue sur le plateau pendant son tour - Pivot confirmé, oublié dès qu'il bouge
 *
 * Le jeu cerne de blanc la case du perso actif tant qu'aucun sort n'est
 * préparé. Une case vue deux relevés de suite devient le pivot ; vue ailleurs
 * une seule fois, le perso a bougé : l'ancien pivot ne vaut plus, mieux vaut
 * ne rien dessiner que dessiner faux. Un sort préparé cache le contour : la
 * dernière case vue avant lui est celle du lanceur. Pur.
 */
struct SuiviPivot: Equatable, Sendable {
    /** Ce que le relevé demande au pivot **/
    enum Geste: Equatable, Sendable {
        case marquer(GrilleIso.Case)
        case oublier
        case rien
    }

    /** Dernière case vue cernée, confirmée ou non **/
    private(set) var vue: GrilleIso.Case?

    /**
     * Relevé du plateau - Geste à faire sur le pivot du perso
     *
     * `contour` : la case cernée de blanc, `nil` si aucune ne l'est nettement
     * (perso en marche, sort préparé) ; `pivot` : celui en place.
     */
    mutating func lu(contour: GrilleIso.Case?, sortPrepare: Bool, pivot: GrilleIso.Case?) -> Geste {
        //Sort préparé : la dernière case vue est celle du lanceur
        if sortPrepare {
            //Pivot repris de la dernière case vue s'il en diffère
            guard let vue, vue != pivot else { return .rien }
            return .marquer(vue)
        }

        //Rien de net : le perso marche, ou un décor cache le contour
        guard let contour else { return .rien }

        //Case du pivot revue : rien ne change
        if contour == pivot {
            vue = contour
            return .rien
        }

        //Seconde lecture identique : le perso est arrivé
        if vue == contour { return .marquer(contour) }

        //Première lecture ailleurs : l'ancien pivot ne vaut plus
        vue = contour

        //Retour de l'oubli, ou rien sans pivot en place
        return pivot == nil ? .rien : .oublier
    }

    /**
     * Oubli de la case vue - Autre grille, autre perso
     */
    mutating func oublier() {
        //Effacement de la case vue
        vue = nil
    }
}
