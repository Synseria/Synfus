import Foundation

/// Une séance à l'atelier, pour un perso : la dernière lecture sûre, l'issue
/// de chaque fusion vue et leur compte. Une lecture n'est sûre que confirmée
/// par la suivante, identique — ou d'emblée (`sure`) quand elle est l'issue
/// plausible du clic du joueur, ou lue sur une image restée identique : une
/// lecture prise pendant l'animation du jeu, ou un chiffre mal lu, n'invente
/// pas de fusion. Les jets max lus restent connus pour la séance : une case
/// min/max mal lue n'en fait pas une exo. L'objet reconnu (`ObjetConnu`)
/// donne les bornes exactes de chaque ligne, et les lignes sorties de la vue
/// (la table défile) gardent leur dernière valeur vue. Un autre objet — aucune
/// ligne commune, un jet max qui change, ou une lecture qui contredit l'objet
/// reconnu — repart de zéro. Pur.
struct SuiviFM: Equatable, Sendable {
    private(set) var atelier: AtelierFM?
    private(set) var derniere: FusionFM?
    private(set) var comptes: [FusionFM.Issue: Int] = [:]
    /// Change à chaque nouvel objet posé sur l'atelier.
    private(set) var objet = 0
    /** Objet reconnu sur l'atelier ; `nil` tant que DofusDB ne l'a pas désigné **/
    private(set) var objetConnu: ObjetConnu?
    /// La lecture vue une fois, en attente de confirmation.
    private var brouillon: AtelierFM?
    var confirme: Bool { atelier != nil && brouillon == nil }

    /// Une ligne illisible ou encore hors écran empêche de conclure sur le jet entier.
    var lectureComplete: Bool {
        guard confirme, let atelier, atelier.reliquat != nil, atelier.inconnues.isEmpty,
              !atelier.objet.lignes.isEmpty, jetsJamaisVus.isEmpty else { return false }
        return atelier.objet.lignes.allSatisfy { $0.max != nil || $0.exo }
    }

    /// Les jets max de l'objet, par effet, lus pendant la séance.
    private var maxConnus: [Int: Int] = [:]
    /** Dernière valeur lue de chaque ligne de l'objet : hors de la vue, elle reste **/
    private var lignesVues: [Int: ObjetFM.Ligne] = [:]

    /// Une lecture de l'atelier ; rend l'issue d'une fusion si elle en montre une.
    /// `sure` : elle n'attend pas la confirmation d'une seconde lecture.
    @discardableResult
    mutating func lu(_ lecture: AtelierFM, catalogue: CatalogueFM, sure: Bool = false) -> FusionFM? {
        //Confirmation : sûre d'emblée, ou la même qu'à la lecture d'avant
        let contredit = objetConnu?.contreditPar(lecture.lignesLues) == true
        let provisoire = contredit ? lecture : completer(lecture)
        guard sure || brouillon.map({ Self.memesValeurs($0, provisoire) }) == true || (!contredit && atelier == provisoire) else {
            self.brouillon = provisoire
            return nil
        }

        //Autre objet que celui reconnu : la séance repart de zéro
        if contredit { nouvelObjet() }

        //Lecture retenue, complétée par l'objet et les lignes vues avant
        let complete = completer(lecture)
        brouillon = nil
        defer {
            atelier = complete
            for ligne in complete.objet.lignes { if let max = ligne.max { maxConnus[ligne.effet] = max } }
            for ligne in lecture.objet.lignes { lignesVues[ligne.effet] = complete.objet.ligne(ligne.effet) }
        }

        //Rien de changé
        guard let avant = atelier, !Self.memesValeurs(avant, complete) else { return nil }

        //Un autre objet, sans ligne commune ou d'autres jets max
        guard Self.memeObjet(avant.objet, complete.objet) else {
            nouvelObjet()
            return nil
        }

        //Fusion constatée et comptée
        guard let fusion = FusionFM.constater(avant: avant.objet, apres: complete.objet, catalogue: catalogue,
                                              reliquatAvant: avant.reliquat, reliquatApres: complete.reliquat)
        else { return nil }
        derniere = fusion
        comptes[fusion.issue, default: 0] += 1
        return fusion
    }

    /**
     * Objet reconnu par DofusDB - Ses bornes remplacent celles lues
     */
    mutating func reconnu(_ objetConnu: ObjetConnu) {
        //Objet retenu, lecture en place complétée par lui
        self.objetConnu = objetConnu
        if let atelier {
            let complete = completer(atelier)
            self.atelier = complete
            for ligne in complete.objet.lignes { lignesVues[ligne.effet] = ligne }
        }
    }

    /**
     * Nouvel objet sur l'atelier - Comptes, bornes et lignes vues oubliés
     */
    mutating func nouvelObjet() {
        //Séance remise à zéro, numéro d'objet suivant
        atelier = nil
        brouillon = nil
        derniere = nil
        comptes = [:]
        maxConnus = [:]
        lignesVues = [:]
        objetConnu = nil
        objet += 1
    }

    /**
     * Jets de l'objet reconnu jamais lus - La table ne les a pas encore montrés
     */
    var jetsJamaisVus: [ObjetConnu.Jet] {
        //Jets sans ligne vue
        objetConnu?.jets.filter { lignesVues[$0.effet] == nil && atelier?.objet.ligne($0.effet) == nil } ?? []
    }

    /**
     * Lecture complétée - Bornes de l'objet reconnu (ou jets max déjà lus) et lignes hors de la vue
     *
     * Ce que la séance retient d'une lecture : c'est à elle qu'une autre lecture se compare.
     */
    func completer(_ lecture: AtelierFM) -> AtelierFM {
        //Bornes de chaque ligne lue : l'objet reconnu, sinon le max déjà lu
        var lignes = lecture.objet.lignes.map { ligne -> ObjetFM.Ligne in
            if let jet = objetConnu?.jet(ligne.effet) { return ObjetFM.Ligne(effet: ligne.effet, valeur: ligne.valeur, max: jet.max) }
            guard ligne.max == nil, let max = maxConnus[ligne.effet] else { return ligne }
            return ObjetFM.Ligne(effet: ligne.effet, valeur: ligne.valeur, max: max)
        }

        //Lignes de l'objet hors de la vue, à leur dernière valeur lue
        for jet in objetConnu?.jets ?? [] where lecture.objet.ligne(jet.effet) == nil {
            if let vue = lignesVues[jet.effet] { lignes.append(vue) }
        }

        //Bornes min de l'objet reconnu, sinon celles lues
        let mins = objetConnu.map { Dictionary($0.jets.map { ($0.effet, $0.min) }, uniquingKeysWith: { premier, _ in premier }) } ?? lecture.mins

        //Retour de l'atelier complété
        return AtelierFM(objet: ObjetFM(lignes: lignes.sorted { $0.effet < $1.effet }), inconnues: lecture.inconnues, mins: mins,
                         reliquat: lecture.reliquat, historique: lecture.historique, cadre: lecture.cadre,
                         cadreTable: lecture.cadreTable, runes: lecture.runes)
    }

    /**
     * Cibles que le conseil voit - Sans celles des lignes de l'objet que la table n'a pas encore montrées
     *
     * Leur valeur n'est pas lue : elles ne sont ni à conseiller, ni des exos.
     */
    func ciblesLues(_ cibles: [Int: Int]) -> [Int: Int] {
        //Cibles hors des jets jamais lus
        let jamaisVus = Set(jetsJamaisVus.map(\.effet))
        return cibles.filter { !jamaisVus.contains($0.key) }
    }

    /// Deux lectures qui disent la même chose de l'objet.
    static func memesValeurs(_ a: AtelierFM, _ b: AtelierFM) -> Bool {
        a.objet == b.objet && a.reliquat == b.reliquat
    }

    /// Une ligne au moins en commun, et les jets max lus des deux côtés égaux.
    static func memeObjet(_ a: ObjetFM, _ b: ObjetFM) -> Bool {
        let communes = a.lignes.compactMap { ligne in b.ligne(ligne.effet).map { (ligne, $0) } }
        return !communes.isEmpty && communes.allSatisfy { $0.max == nil || $1.max == nil || $0.max == $1.max }
    }
}

extension SuiviFM {
    /**
     * Attente après un clic du joueur dans l'atelier - Le conseil d'avant ne vaut plus
     *
     * Finie à la première lecture sûre qui dit autre chose qu'avant le clic, ou
     * qui dit la même chose `stable` secondes après lui (le clic n'a rien
     * fusionné) ; au plus `maximum` après le clic. La rune cliquée, quand le
     * clic est tombé sur sa case, borne ce qu'une lecture peut montrer. Pur.
     */
    struct AttenteClic: Equatable, Sendable {
        static let stable: TimeInterval = 0.6
        static let maximum: TimeInterval = 2

        /** Rune sous le clic : son effet et sa puissance **/
        struct Rune: Equatable, Sendable {
            let effet: Int
            let puissance: Int
        }

        let le: Date
        /** Atelier sûr au moment du clic **/
        let avant: AtelierFM?
        /** Rune cliquée, `nil` hors d'une case de rune (bouton « Fusionner ») **/
        let rune: Rune?

        init(le: Date, avant: AtelierFM?, rune: Rune? = nil) {
            self.le = le
            self.avant = avant
            self.rune = rune
        }

        /**
         * Lecture vue depuis le clic - Vrai quand l'attente est finie
         *
         * `nil` : pas d'atelier lu ; `sure` : la lecture a été retenue.
         */
        func lu(_ atelier: AtelierFM?, sure: Bool, a maintenant: Date) -> Bool {
            //Fin au bout du délai, quoi qu'on ait lu
            let ecoule = maintenant.timeIntervalSince(le)
            if ecoule > Self.maximum { return true }

            //Attente d'une lecture retenue
            guard let atelier, sure else { return false }

            //Fin si la lecture change, ou si rien n'a bougé assez longtemps
            return (avant.map { !SuiviFM.memesValeurs($0, atelier) } ?? true) || ecoule >= Self.stable
        }

        /**
         * Lecture plausible après ce clic - Retenue sans attendre une seconde lecture
         *
         * La même que celle d'avant le clic, ou une fusion qu'on sait lire sur le
         * même objet : une ligne montée de la puissance d'une rune (celle
         * cliquée, si on la connaît), les autres au plus à leur valeur d'avant.
         */
        func plausible(_ lecture: AtelierFM, catalogue: CatalogueFM) -> Bool {
            //Rien de sûr sans l'atelier d'avant le clic
            guard let avant else { return false }

            //Même lecture : le jeu n'a pas encore fusionné
            if SuiviFM.memesValeurs(avant, lecture) { return true }

            //Fusion lisible sur le même objet
            guard SuiviFM.memeObjet(avant.objet, lecture.objet),
                  let fusion = FusionFM.constater(avant: avant.objet, apres: lecture.objet, catalogue: catalogue,
                                                  reliquatAvant: avant.reliquat, reliquatApres: lecture.reliquat)
            else { return false }

            //Gain sur la rune cliquée seulement, quand on la connaît
            guard let rune else { return true }
            return fusion.gains.isEmpty || fusion.gains == [rune.effet: rune.puissance]
        }
    }
}

/// Une lecture OCR ne peut être rejouée que sur les mêmes pixels du même atelier.
struct LectureAtelierFM: Sendable {
    let perso: String
    let zone: ZoneEcran
    let empreinte: Int
    let atelier: AtelierFM

    func identique(perso: String, zone: ZoneEcran, empreinte: Int?) -> Bool {
        self.perso == perso && self.zone == zone && self.empreinte == empreinte
    }
}
