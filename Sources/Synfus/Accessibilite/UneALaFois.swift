// Une demande à la fois, la dernière arrivée en attente (pur).

/**
 * Une demande à la fois - La dernière arrivée pendant celle en cours attend sa fin, les précédentes sont oubliées
 */
struct UneALaFois<Demande> {
    /** État **/
    private(set) var enCours = false
    private(set) var enAttente: Demande?

    /**
     * Demande - Rendue pour être lancée tout de suite, ou gardée (à la place de la précédente)
     * si une autre est en cours
     */
    mutating func demander(_ demande: Demande) -> Demande? {
        //Mise en attente derrière celle en cours
        guard !enCours else { enAttente = demande; return nil }

        //Lancement immédiat
        enCours = true
        return demande
    }

    /**
     * Fin de la demande en cours - La demande en attente, à lancer, qui devient celle en cours
     */
    mutating func terminer() -> Demande? {
        //Aucune demande en attente : plus rien en cours
        guard let suivante = enAttente else { enCours = false; return nil }

        //Passage à la demande en attente
        enAttente = nil
        return suivante
    }
}
