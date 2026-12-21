/**
 * Case du perso relue sur le plateau pendant son tour - Pivot déplacé seulement sur une case confirmée
 *
 * Le jeu marque la case du perso actif de chevrons blancs aux coins, et cerne
 * d'un liseré plein la case visée par un sort préparé : tant qu'un sort est
 * armé, et quelques relevés après (le liseré de la cible reste le temps du
 * lancer), seuls les chevrons purs comptent. Une case vue deux relevés de
 * suite devient le premier pivot, trois pour le déplacer (deux lectures à
 * 60 ms d'écart prenaient la case voisine, et le cercle sautait puis
 * revenait) ; une case vue une seule fois ne change rien (un reflet ne
 * déplace ni n'efface le pivot). Le perso n'est perdu qu'après
 * `manquesAvantPerte` relevés sans marque, et ses chevrons revus sur le pivot
 * le retrouvent aussitôt : un perso immobile dont la marque clignote garde
 * son cercle. Pur.
 */
struct SuiviPivot: Equatable, Sendable {
    /// Une nouvelle position attend sa seconde lecture. Ne pas tracer depuis l'ancienne.
    func enAttente(_ pivot: GrilleIso.Case?) -> Bool {
        perdue || (vue != nil && vue != pivot)
    }

    /** Dernière case vue cernée, confirmée ou non **/
    private(set) var vue: GrilleIso.Case?
    /** Relevés de suite sur la case `vue` **/
    private var lectures = 0
    /** Relevés de suite sans marque nette **/
    private var manques = 0
    private var perdue = false
    private var chevronsVus = false
    /** Relevés encore aux chevrons seuls depuis que le sort a été désarmé **/
    private var attente = 0

    /** Relevés aux chevrons seuls après un sort armé : le liseré de sa cible reste le temps du lancer **/
    static let relevesApresSort = 3
    /** Relevés de suite sans marque (120 ms chacun) avant de tenir le perso pour perdu **/
    static let manquesAvantPerte = 3
    /** Relevés de suite sur une même case pour poser le premier pivot, puis pour le déplacer **/
    static let lecturesPourPoser = 2
    static let lecturesPourDeplacer = 3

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
            //Quelques images masquées sont tolérées ; au-delà, la confirmation s'interrompt
            manques += 1
            if manques >= Self.manquesAvantPerte, vue != nil {
                vue = nil
                perdue = true
            }
            return nil
        }

        //Chevrons purs revus sur le pivot après une perte : le perso n'a pas bougé, il est retrouvé
        //sans seconde lecture. Un liseré seul ne confirme jamais un chevron pendant le lancer.
        let retrouve = perdue && pivot != nil && chevron == pivot
        lectures = vue == contour ? lectures + 1 : 1
        let requises = pivot == nil ? Self.lecturesPourPoser : Self.lecturesPourDeplacer
        let confirmee = retrouve || (lectures >= requises && (!prudent || chevronsVus))
        manques = 0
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
