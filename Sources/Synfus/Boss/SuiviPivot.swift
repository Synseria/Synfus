/**
 * Case du perso relue sur le plateau pendant son tour - Pivot déplacé seulement sur une case confirmée
 *
 * Le jeu marque la case du perso actif de chevrons blancs aux coins, et cerne
 * d'un liseré plein la case visée par un sort préparé : tant qu'un sort est
 * armé, et quelques relevés après (le liseré de la cible reste le temps du
 * lancer), seuls les chevrons purs comptent. Une case vue deux relevés de
 * suite devient le pivot ; une case vue une seule fois ne change rien (un
 * reflet ne déplace ni n'efface le pivot). Pur.
 */
struct SuiviPivot: Equatable, Sendable {
    /// Une nouvelle position attend sa seconde lecture. Ne pas tracer depuis l'ancienne.
    func enAttente(_ pivot: GrilleIso.Case?) -> Bool {
        perdue || (vue != nil && vue != pivot)
    }

    /** Dernière case vue cernée, confirmée ou non **/
    private(set) var vue: GrilleIso.Case?
    private var manque = false
    private var perdue = false
    private var chevronsVus = false
    /** Relevés encore aux chevrons seuls depuis que le sort a été désarmé **/
    private var attente = 0

    /** Relevés aux chevrons seuls après un sort armé : le liseré de sa cible reste le temps du lancer **/
    static let relevesApresSort = 3

    /**
     * Relevé du plateau - La case à marquer comme pivot, `nil` si rien ne change
     *
     * `contour` : la case cernée de blanc, `nil` si aucune ne l'est nettement
     * (perso en marche, contour caché) ; `chevron` : la case marquée de
     * chevrons purs, le milieu des côtés vide ; `pivot` : celui en place ;
     * `sortArme` : des cases sont bleuies par la portée d'un sort sur ce relevé.
     */
    mutating func lu(contour: GrilleIso.Case?, chevron: GrilleIso.Case?, pivot: GrilleIso.Case?, sortArme: Bool) -> GrilleIso.Case? {
        //Sort armé ou à peine lancé : le liseré plein peut être sa cible, les chevrons purs seuls comptent
        let prudent = sortArme || attente > 0
        attente = sortArme ? Self.relevesApresSort : max(0, attente - 1)

        //Chevrons purs d'abord, la marque du jeu ; le contour en repli hors sort. Rien de net : le pivot reste
        guard let contour = prudent ? chevron : chevron ?? contour else {
            //Une image masquée est tolérée, deux interrompent la confirmation.
            if manque, vue != nil {
                vue = nil
                perdue = true
            }
            manque = true
            return nil
        }

        //Un liseré seul ne confirme jamais un chevron pendant le lancer.
        let confirmee = vue == contour && (!prudent || chevronsVus)
        manque = false
        if confirmee { perdue = false }
        chevronsVus = chevron != nil
        vue = contour

        //Retour de la case à marquer
        return confirmee && contour != pivot ? contour : nil
    }

    /**
     * Oubli de la case vue - Autre grille, autre perso, autre tour
     */
    mutating func oublier() {
        //Effacement de la case vue et de l'attente
        self = SuiviPivot()
    }
}
