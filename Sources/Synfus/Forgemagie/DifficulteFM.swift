import Foundation

/**
 * Difficulté d'obtenir le jet voulu - De 0 (atteint) à 100 (impossible), et les runes qu'il faudra
 *
 * Aucun outil ne publie de score : la difficulté se simule. Chaque essai
 * suit le conseil (`ConseilFM`) clic après clic, tire l'issue de chaque rune
 * sur ses chances (`ProbabilitesFM`) et applique les pertes d'un neutre ou
 * d'un échec — overs et exos des autres lignes d'abord, puis le reliquat,
 * puis une autre ligne, d'autant plus exposée que la rune pèse face à elle.
 * La médiane des runes posées donne le pourcentage ; une cible au-delà d'un
 * plafond est impossible d'emblée. Pur : le hasard vient d'une graine.
 */
struct DifficulteFM: Equatable, Sendable {
    enum Verdict: Equatable, Sendable {
        /** Toutes les cibles sont atteintes **/
        case atteinte
        /** Runes posées : la médiane des essais, et 9 essais sur 10 en dessous de `p90` **/
        case estimee(mediane: Int, p90: Int)
        /** Une cible passe un plafond (`effet`), ou les dépassements de l'objet (`nil`) **/
        case impossible(effet: Int?)
    }

    let verdict: Verdict

    /** Médiane de runes qui vaut 50 % : un jet qui en demande autant est déjà un chantier **/
    static let runesMoitie = 60.0
    /** Runes posées au plus dans un essai : au-delà, il ne finit pas **/
    static let limite = 600
    /** Essais qui, aucun n'ayant fini, suffisent à conclure : le reste ne finirait pas non plus **/
    static let essaisSansFin = 20

    /** De 0 à 100 **/
    var pourcent: Int {
        switch verdict {
        case .atteinte:
            //Rien à faire
            return 0
        case .estimee(let mediane, _):
            //Médiane rapportée à celle qui vaut 50 %, 100 au-delà de la limite
            guard mediane < Self.limite else { return 100 }
            return Swift.min(99, Int((100 * Double(mediane) / (Double(mediane) + Self.runesMoitie)).rounded()))
        case .impossible:
            //Hors des plafonds
            return 100
        }
    }

    /**
     * Estimation de la difficulté - `essais` simulations depuis l'état lu
     */
    @concurrent static func simuler(_ etat: ConseilFM.Etat, cibles: [Int: Int], catalogue: CatalogueFM) async -> DifficulteFM {
        estimer(etat, cibles: cibles, catalogue: catalogue)
    }

    static func estimer(_ etat: ConseilFM.Etat, cibles: [Int: Int], catalogue: CatalogueFM, essais: Int = 120, graine: UInt64 = 1) -> DifficulteFM {
        //Cible hors plafond : impossible d'emblée
        if let hors = horsPlafond(etat.objet, cibles: cibles, catalogue: catalogue) { return DifficulteFM(verdict: hors) }

        //Rien à faire
        guard !atteint(etat.objet, cibles: cibles, catalogue: catalogue) else { return DifficulteFM(verdict: .atteinte) }

        //Essais simulés, runes posées dans chacun ; arrêt si les premiers ne finissent jamais
        var hasard = Hasard(graine: graine)
        var runes: [Int] = []
        for _ in 0..<Swift.max(1, essais) {
            if Task.isCancelled, !runes.isEmpty { break }
            runes.append(essai(etat, cibles: cibles, catalogue: catalogue, hasard: &hasard))
            if runes.count == essaisSansFin, runes.allSatisfy({ $0 >= limite }) { break }
        }
        runes.sort()

        //Médiane et neuvième décile
        let mediane = runes[runes.count / 2]
        let p90 = runes[Swift.min(runes.count - 1, runes.count * 9 / 10)]
        return DifficulteFM(verdict: .estimee(mediane: mediane, p90: p90))
    }

    // MARK: - Plafonds et cibles

    /**
     * Cible au-delà d'un plafond - `impossible` pour l'effet en cause, ou l'objet entier ; `nil` si tout tient
     */
    static func horsPlafond(_ objet: ObjetFM, cibles: [Int: Int], catalogue: CatalogueFM) -> Verdict? {
        //Dépassements de l'objet aux cibles voulues
        var depassements = 0.0
        for (effet, cible) in cibles {
            //Effet sans rune : rien ne l'atteint
            guard let poids = catalogue.effets[effet]?.poids, catalogue.runes[effet]?.isEmpty == false else { return .impossible(effet: effet) }

            //Plafond de la ligne
            let ligne = objet.ligne(effet)
            let exo = ligne?.exo ?? true
            if let plafond = ProbabilitesFM.plafondLigne(max: exo ? 0 : ligne?.max, poids: poids), cible > plafond { return .impossible(effet: effet) }
            depassements += ObjetFM.poidsOverExo(valeur: cible, max: ligne?.max, exo: exo, poids: poids) ?? 0
        }

        //Lignes sans cible voulue, à leur valeur
        for ligne in objet.lignes where cibles[ligne.effet] == nil { depassements += objet.poidsOverExo(ligne, catalogue) ?? 0 }
        return depassements > ObjetFM.plafondOverExo + 1e-9 ? .impossible(effet: nil) : nil
    }

    /**
     * Cibles atteintes - Chaque ligne à sa cible (jet max sans cible voulue), chaque exo voulue posée
     *
     * Une ligne sans rune ni cible voulue ne compte pas : rien ne la remonte.
     */
    static func atteint(_ objet: ObjetFM, cibles: [Int: Int], catalogue: CatalogueFM) -> Bool {
        //Lignes de l'objet à leur cible
        let lignes = objet.lignes.allSatisfy { ligne in
            guard let cible = cibles[ligne.effet] ?? (catalogue.runes[ligne.effet]?.isEmpty == false ? ligne.max : nil) else { return true }
            return ligne.valeur >= cible
        }

        //Exos voulues posées
        let exos = cibles.allSatisfy { cible in objet.ligne(cible.key).map { $0.valeur >= cible.value } ?? (cible.value <= 0) }
        return lignes && exos
    }

    // MARK: - Simulation

    /**
     * Un essai - Runes posées jusqu'aux cibles, `limite` s'il ne finit pas
     */
    private static func essai(_ depart: ConseilFM.Etat, cibles: [Int: Int], catalogue: CatalogueFM, hasard: inout Hasard) -> Int {
        //Objet de l'essai
        var etat = depart
        for runes in 0..<limite {
            if Task.isCancelled { return limite }
            //Fin aux cibles, ou sans rune à proposer
            guard !atteint(etat.objet, cibles: cibles, catalogue: catalogue) else { return runes }
            guard let proposition = ConseilFM.propositions(etat, cibles: cibles, catalogue: catalogue, nombre: 1).first else { return limite }

            //Issue tirée : la rune passe (critique ou neutre), et coûte (neutre ou échec)
            let tirage = hasard.uniforme()
            let ligne = etat.objet.ligne(proposition.rune.effet)
            if tirage < proposition.issues.passe { poser(proposition.rune, dans: &etat.objet) }
            if tirage >= proposition.issues.critique {
                let poids = proposition.rune.poids * ((ligne?.valeur ?? 0) < 0 ? 0.5 : 1)
                perdre(poids, rune: proposition.rune, etat: &etat, catalogue: catalogue, hasard: &hasard)
            }
        }
        return limite
    }

    /**
     * Rune passée - Sa ligne monte de sa puissance, une ligne absente devient une exo
     */
    private static func poser(_ rune: CatalogueFM.Rune, dans objet: inout ObjetFM) {
        //Ligne montée, ou exo ajoutée
        if let index = objet.lignes.firstIndex(where: { $0.effet == rune.effet }) {
            objet.lignes[index].valeur += rune.puissance
        } else {
            objet.lignes.append(ObjetFM.Ligne(effet: rune.effet, valeur: rune.puissance, max: nil, exo: true))
        }
    }

    /**
     * Perte d'un neutre ou d'un échec - Overs et exos des autres lignes, reliquat, puis une autre ligne
     */
    private static func perdre(_ poidsPerdu: Double, rune: CatalogueFM.Rune, etat: inout ConseilFM.Etat, catalogue: CatalogueFM,
                               hasard: inout Hasard) {
        //Reste à perdre
        var reste = poidsPerdu

        //Overs et exos des autres lignes, les plus lourds d'abord
        let exposees = etat.objet.lignes.indices
            .filter { etat.objet.lignes[$0].effet != rune.effet && (etat.objet.poidsOverExo(etat.objet.lignes[$0], catalogue) ?? 0) > 0 }
            .sorted { (etat.objet.poidsOverExo(etat.objet.lignes[$0], catalogue) ?? 0) > (etat.objet.poidsOverExo(etat.objet.lignes[$1], catalogue) ?? 0) }
        for index in exposees where reste > 0 {
            let ligne = etat.objet.lignes[index]
            guard let poids = catalogue.effets[ligne.effet]?.poids, poids > 0 else { continue }
            let plancher = ligne.exo ? 0 : (ligne.max ?? 0)
            let points = Swift.min(ligne.valeur - plancher, Int((reste / poids).rounded(.up)))
            etat.objet.lignes[index].valeur -= points
            reste -= Double(points) * poids
        }

        //Reliquat
        let pris = Swift.min(etat.reliquat, Swift.max(0, reste))
        etat.reliquat -= pris
        reste -= pris
        guard reste > 1e-9 else { return }

        //Autre ligne, d'autant plus exposée que la rune pèse face à elle
        let candidates = etat.objet.lignes.indices.filter { etat.objet.lignes[$0].effet != rune.effet && etat.objet.lignes[$0].valeur > 0 }
        let expositions = candidates.map { index -> Double in
            let poids = catalogue.effets[etat.objet.lignes[index].effet]?.poids ?? 0
            return poids > 0 ? Swift.min(1, rune.poids / poids) : 0
        }
        guard let index = hasard.choisir(candidates, poids: expositions),
              let poids = catalogue.effets[etat.objet.lignes[index].effet]?.poids, poids > 0 else { return }

        //Points perdus ; l'excédent de poids devient du reliquat (100 au plus)
        let points = Swift.min(etat.objet.lignes[index].valeur, Int((reste / poids).rounded(.up)))
        etat.objet.lignes[index].valeur -= points
        etat.reliquat = Swift.min(100, etat.reliquat + Swift.max(0, Double(points) * poids - reste))
    }
}

/**
 * Hasard reproductible - SplitMix64 : la même graine donne la même difficulté, l'affichage ne tremble pas
 */
struct Hasard: Sendable {
    /** État courant **/
    private var etat: UInt64

    init(graine: UInt64) { etat = graine }

    /**
     * Entier suivant - 64 bits
     */
    mutating func suivant() -> UInt64 {
        //Pas de SplitMix64
        etat &+= 0x9E37_79B9_7F4A_7C15
        var z = etat
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /**
     * Réel dans [0, 1[
     */
    mutating func uniforme() -> Double {
        //53 bits de mantisse
        Double(suivant() >> 11) / Double(UInt64(1) << 53)
    }

    /**
     * Élément tiré au poids - `nil` si tous les poids sont nuls
     */
    mutating func choisir<T>(_ elements: [T], poids: [Double]) -> T? {
        //Somme des poids
        let total = poids.reduce(0, +)
        guard total > 0 else { return nil }

        //Tirage cumulé
        var seuil = uniforme() * total
        for (element, p) in zip(elements, poids) {
            seuil -= p
            if seuil < 0 { return element }
        }
        return elements.last
    }
}
