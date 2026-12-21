import AppKit
import Combine
import SwiftUI
import SynseriaDesign

/// Le calque de visée contre le Comte Harebourg : posé exactement sur le
/// contenu de la fenêtre du perso devant, il dessine, sort préparé et case
/// visée à portée, où le sort retombera (`ViseeHarebourg.arrivees`) et le
/// pivot. Grille, pivot et portée sont relus sur l'écran pendant le tour. Il ne
/// fait que dessiner : `ignoresMouseEvents`, jamais clé — les clics vont au jeu.
///
/// Pas un `PanneauDeJeu` : il n'a ni place à garder ni hauteur de contenu, il
/// prend le cadre du contenu (`CalqueSurJeu`), caché dès que le pointeur passe
/// sur une fenêtre de Synfus.
@MainActor
final class ViseePanel: ObservableObject {
    static let shared = ViseePanel()

    /// Ce que le calque dessine, en cases ; la vue le projette par la grille.
    struct Dessin: Equatable {
        let grille: GrilleIso
        let lanceur: GrilleIso.Case
        let survolee: GrilleIso.Case
        let arrivees: [ViseeHarebourg.Arrivee]
    }

    /// Pourquoi rien n'est dessiné (onglet Diagnostic) ; `nil` : le calque dessine.
    @Published private(set) var inactive: ViseeHarebourg.Inactive? = .reglage
    @Published private(set) var dessin: Dessin?

    // Paresseux : la vue observe `shared`, qui ne doit pas se construire pendant sa propre initialisation.
    private lazy var calque = CalqueSurJeu(ViseeVue())
    /// Le relevé lent : cadre de la fenêtre, tour, pivot — tant que le réglage est allumé.
    private var veille: Timer?
    /// Le suivi du pointeur, seulement quand le calque peut dessiner.
    private var suivi: Timer?
    private var abonnements: Set<AnyCancellable> = []
    /// La fenêtre du perso devant, relue par la veille.
    private var cible: FenetreJeu?

    /** Boucle des relevés du plateau, tant que c'est le tour du perso devant contre le Comte **/
    private var releves: Task<Void, Never>?
    /// Cadence de lecture, capture et analyse comprises. Une seule lecture à la fois.
    private static let intervalleReleve: Duration = .milliseconds(120)
    private static let intervalleConfirmation: Duration = .milliseconds(60)
    /// La grille du plateau, retrouvée sur l'écran : jamais réglée à la main.
    private var grille: GrilleIso?
    /// Le tour pour lequel la grille a été retrouvée : chaque tour la recale (la carte change d'un combat à l'autre).
    private var tourCale: (perso: String, tour: Int?)?
    /// La portée du sort préparé, sur la grille en place, chez ce perso.
    private var portee = PorteeSort()
    private var persoPortee: String?
    /** Case cernée du perso suivi, et le perso **/
    private var pivotVu = SuiviPivot()
    private var persoPivot: String?
    /** Pointeur au relevé précédent, en fraction du contenu : la case visée par un sort a pu être tracée depuis **/
    private var pointeurPrecedent: CGPoint?

    private static let intervalleVeille: TimeInterval = 0.5
    private static let intervalleSuivi: TimeInterval = 1.0 / 30

    private init() {}

    func start() {
        let prefs = Preferences.shared
        let revoir: (Any) -> Void = { _ in MainActor.assumeIsolated { ViseePanel.shared.revoir() } }
        // Après l'affectation : `@Published` publie avant d'écrire.
        prefs.$harebourgVisee.receive(on: DispatchQueue.main).sink { valeur in
            revoir(valeur)
            // Le raccourci « Marquer ma case » ne tient sa combinaison que visée allumée.
            MainActor.assumeIsolated { HotKeyManager.shared.rebind() }
        }.store(in: &abonnements)
        prefs.$bossChoisi.receive(on: DispatchQueue.main).sink(receiveValue: revoir).store(in: &abonnements)
    }

    /// Deux combats peuvent commencer au même numéro de tour pour le même personnage.
    func nouveauCombat() {
        releves?.cancel()
        releves = nil
        tourCale = nil
        grille = nil
        pivotVu.oublier()
        portee = PorteeSort()
        suivi?.invalidate()
        suivi = nil
        montrer(nil, cible: nil)
    }

    /**
     * Recalage forcé de la grille - Le prochain relevé la retrouve et cherche de nouveau la case
     * du perso, comme en début de tour
     */
    func recaler() {
        //Grille à retrouver, puis relevé sans attendre la veille
        tourCale = nil
        revoir()
    }

    /// Avec les panneaux du jeu (`PanneauxJeu.revoir`) : au changement d'app.
    func revoirVisibilite(force _: Bool) { revoir() }

    /// La veille ne tourne que réglage allumé, contre le Comte ; elle relit tout aussitôt.
    func revoir() {
        let prefs = Preferences.shared
        let veillee = prefs.harebourgVisee && AideBoss.shared.boss == .special(.harebourg)
        if veillee, veille == nil {
            veille = Timer.scheduledTimer(withTimeInterval: Self.intervalleVeille, repeats: true) { _ in
                MainActor.assumeIsolated { ViseePanel.shared.veiller() }
            }
        } else if !veillee {
            veille?.invalidate()
            veille = nil
        }
        veiller()
    }

    // MARK: - Relevés

    private func veiller() {
        cible = FenetreJeu.devant()
        // La fenêtre a changé de proportions : la grille ne vaut plus, on la recherche.
        if let grille, let cible, !grille.valable(pour: cible.contenu.size) { tourCale = nil }
        let entrees = entrees()
        if entrees.reglage, entrees.harebourg, entrees.sonTour, cible != nil {
            demarrerReleves()
        } else {
            releves?.cancel()
            releves = nil
        }
        suivre()
    }

    private func reglerSuivi(_ entrees: ViseeHarebourg.Entrees) {
        let pointeurSuivi = ViseeHarebourg.suivrePointeur(entrees)
        if pointeurSuivi, suivi == nil {
            suivi = Timer.scheduledTimer(withTimeInterval: Self.intervalleSuivi, repeats: true) { _ in
                MainActor.assumeIsolated { ViseePanel.shared.suivre() }
            }
        } else if !pointeurSuivi {
            suivi?.invalidate()
            suivi = nil
        }
    }

    /// Le pointeur est-il sur une fenêtre de Synfus qui prend les clics (panneau,
    /// barre, réglages) ? Pas celles qui les laissent passer au jeu (tableau de
    /// l'Huppermage, infobulle, vue de carte), ni une fenêtre d'un autre bureau.
    private func surSynfus() -> Bool {
        let souris = NSEvent.mouseLocation
        return NSApp.windows.contains {
            $0.isVisible && $0.isOnActiveSpace && !$0.ignoresMouseEvents && $0.frame.contains(souris)
        }
    }

    private func entrees() -> ViseeHarebourg.Entrees {
        let prefs = Preferences.shared
        let aide = AideBoss.shared
        var e = ViseeHarebourg.Entrees()
        e.reglage = prefs.harebourgVisee
        e.harebourg = aide.boss == .special(.harebourg)
        e.panneauMontre = BossPanel.shared.montre
        guard let cible else { return e }
        if case .monTour = LecteurEcran.shared.combats[cible.perso] { e.sonTour = true }
        let taille = cible.contenu.size
        e.contenu = taille
        e.grille = grille.flatMap { $0.valable(pour: taille) ? $0 : nil }
        let pivot = aide.visee.lanceur(cible.perso)
        e.lanceur = persoPivot == cible.perso && pivotVu.enAttente(pivot) ? nil : pivot
        e.confusion = aide.suivi.estimation(cible.perso) != nil
        e.sortPrepare = persoPortee == cible.perso && portee.sortPrepare
            && tourCale?.perso == cible.perso && tourCale?.tour == aide.tours.tour(cible.perso)
        let fraction = cible.pointeur()
        e.pointeurSurLeJeu = fraction != nil && !surSynfus()
        if let fraction, let grille = e.grille {
            e.survoleeVisable = ViseeHarebourg.visable(portee.teinte(grille.caseSous(fraction: fraction, contenu: taille)))
        }
        return e
    }

    /// Un marquage au clavier lève le doute sur la position sans attendre les chevrons.
    func marquageManuel() {
        pivotVu.oublier()
        suivre()
    }

    /// Le perso au premier plan et la case sous le pointeur, sur la grille
    /// retrouvée et valable pour sa fenêtre ; `nil` sinon (raccourci « Marquer ma
    /// case »). Le même relevé que le calque : le pivot va au perso qu'il dessine.
    func caseSousLePointeur() -> (perso: String, position: GrilleIso.Case)? {
        guard let cible = FenetreJeu.devant(), let grille,
              let fraction = cible.pointeur(), !surSynfus() else { return nil }
        let taille = cible.contenu.size
        guard grille.valable(pour: taille) else { return nil }
        return (cible.perso, grille.caseSous(fraction: fraction, contenu: taille))
    }

    // MARK: - Relevé du plateau

    /// Ce qu'une capture donne, lu hors du fil principal.
    struct Lecture: Sendable {
        /// La grille utilisée pour ce relevé.
        var trouvee: GrilleIso?
        /// Le centre de la case cernée de blanc, en fractions du contenu.
        var pivot: CGPoint?
        /// Le centre de la case marquée de chevrons purs, sans liseré plein : sûre sort armé.
        var chevron: CGPoint?
        /// La portée mesurée sur la même grille que les chevrons.
        var portee: PorteeSort
    }

    /**
     * Démarrage de la boucle des relevés - Un relevé, une courte pause, tant que le tour dure
     */
    private func demarrerReleves() {
        //Arrêt si la boucle tourne déjà
        guard releves == nil else { return }

        //Pointeur d'une boucle passée : sans rapport avec la case visée de celle-ci
        pointeurPrecedent = nil

        //Relevés enchaînés jusqu'à la fin du tour ou de la visée
        releves = Task { [weak self] in
            //Relevé du perso devant, puis pause
            while !Task.isCancelled, let self, let perso = self.persoReleve() {
                let debut = ContinuousClock.now
                await self.relever(perso)
                let pivot = AideBoss.shared.visee.lanceur(perso)
                let confirmer = self.pivotVu.vue != nil && self.pivotVu.enAttente(pivot)
                let intervalle = confirmer ? Self.intervalleConfirmation : Self.intervalleReleve
                let prochain = max(debut + intervalle, ContinuousClock.now + .milliseconds(16))
                try? await Task.sleep(until: prochain, clock: .continuous)
            }

            //Fin de la boucle, sauf si une autre l'a remplacée
            if !Task.isCancelled { self?.releves = nil }
        }
    }

    /**
     * Perso dont le plateau se relève - `nil` hors de son tour, visée éteinte ou autre boss
     */
    private func persoReleve() -> String? {
        //Fenêtre devant et entrées du moment
        cible = FenetreJeu.devant()
        let e = entrees()

        //Perso devant, tant que les conditions tiennent
        guard e.reglage, e.harebourg, e.sonTour else { return nil }
        return cible?.perso
    }

    /**
     * Relevé du plateau - Grille, portée du sort préparé et case du perso
     *
     * La grille est vérifiée au début du tour et à l'apparition de la portée.
     * La case cernée de blanc par le jeu suit le perso (`SuiviPivot`), hors des cases que le
     * pointeur a survolées depuis le relevé précédent : la case visée par un
     * sort porte le même liseré. Le raccourci « Marquer ma case » reste le recours.
     */
    private func relever(_ perso: String) async {
        //Grille à recaler à chaque nouveau tour, ou pour un autre perso
        let tour = AideBoss.shared.tours.tour(perso)
        let recaler = tourCale.map { $0.perso != perso || $0.tour != tour } ?? true
        let connue = grille
        let precedente = persoPortee == perso ? portee : PorteeSort()

        //Pointeur avant la capture, depuis le relevé précédent
        let avant = cible?.pointeur()
        let precedent = recaler ? nil : pointeurPrecedent

        //Capture, pointeur après elle, puis lecture hors du fil principal, chronométrées
        let debut = Date()
        guard let capture = await LecteurEcran.shared.imageDevant(region: .entiere, perso: perso), !Task.isCancelled else { return }
        let capturee = Date()
        let apres = cible?.pointeur()
        pointeurPrecedent = apres
        let trajet = [precedent, avant, apres].compactMap(\.self)
        let lu = await Task.detached(priority: .userInitiated) {
            Self.lirePlateau(capture, recaler: recaler, connue: connue, pointeur: trajet, portee: precedente)
        }.value
        guard !Task.isCancelled, LecteurEcran.shared.persoAuPremierPlan == perso,
              AideBoss.shared.tours.tour(perso) == tour, cible?.perso == perso,
              case .monTour = LecteurEcran.shared.combats[perso] else { return }
        let taille = CGSize(width: capture.width, height: capture.height)
        DiagnosticVisee.shared.releve(perso: perso, tour: tour, capture: capturee.timeIntervalSince(debut),
                                      calcul: Date().timeIntervalSince(capturee), contour: lu.pivot != nil)

        portee = lu.portee
        persoPortee = perso
        guard let trouvee = lu.trouvee, let cible, cible.perso == perso, trouvee.valable(pour: cible.contenu.size) else {
            tourCale = nil
            suivre()
            return
        }
        tourCale = (perso, tour)
        if trouvee != connue {
            grille = trouvee
            AideBoss.shared.oublierPivots()
        }
        //Case cernée, suivie pour ce perso
        if recaler || trouvee != connue || persoPivot != perso {
            pivotVu.oublier()
            persoPivot = perso
        }
        let grille = trouvee
        let contour = lu.pivot.map { grille.caseSous(fraction: $0, contenu: cible.contenu.size) }
        let chevron = lu.chevron.map { grille.caseSous(fraction: $0, contenu: cible.contenu.size) }
        let avantPivot = AideBoss.shared.visee.lanceur(perso)
        if let position = pivotVu.lu(contour: contour, chevron: chevron, pivot: avantPivot, sortArme: portee.sortPrepare) {
            //Case confirmée : le pivot y va, la capture qui l'a décidé gardée pour le diagnostic
            AideBoss.shared.marquer(position, perso: perso)
            DiagnosticVisee.shared.pivotTrouve()
            let survolees = PlateauCombat.casesSousLeTrajet(trajet.map { CGPoint(x: $0.x * taille.width, y: $0.y * taille.height) },
                                                            grille: grille.enPixels(image: taille))
            let constat = "\(perso) tour \(tour.map(String.init) ?? "?") : pivot \(Self.texte(avantPivot)) → \(Self.texte(position)), "
                + "sort \(portee.sortPrepare ? "armé" : "non armé"), "
                + "cases survolées \(survolees.map(Self.texte).sorted().joined(separator: " "))"
            Task.detached(priority: .utility) { DiagnosticVisee.garder(capture, constat: constat) }
        }

        //Dessin revu sans attendre la veille
        suivre()
    }

    /// Recalage et mesures hors du fil principal. Le pointeur est en fractions du contenu.
    nonisolated static func lirePlateau(_ capture: CGImage, recaler: Bool, connue: GrilleIso?, pointeur: [CGPoint],
                                        portee: PorteeSort = PorteeSort()) -> Lecture {
        var lu = Lecture(portee: portee)
        guard let image = ImageRVB(cgImage: capture) else { return lu }
        let w = CGFloat(image.width), h = CGFloat(image.height)
        lu.trouvee = lu.portee.relever(image, connue: connue, recaler: recaler)
        guard let grille = lu.trouvee else { return lu }
        let enPixels = grille.enPixels(image: CGSize(width: w, height: h))
        let trajet = pointeur.map { CGPoint(x: $0.x * w, y: $0.y * h) }
        func centre(_ position: (x: Int, y: Int)) -> CGPoint {
            let p = GrilleIso.projeter(position.x, position.y, a: CGFloat(enPixels.a), centre: enPixels.centre)
            return CGPoint(x: p.x / w, y: p.y / h)
        }
        lu.chevron = PlateauCombat.caseActive(image, grille: enPixels, pointeur: trajet, chevronsSeuls: true).map(centre)
        lu.pivot = lu.chevron
        if lu.chevron == nil, !lu.portee.sortPrepare {
            lu.pivot = PlateauCombat.caseActive(image, grille: enPixels, pointeur: trajet).map(centre)
        }
        return lu
    }

    /**
     * Case en texte - `(x, y)`, ou un tiret sans case, pour la trace du pivot
     */
    private static func texte(_ position: GrilleIso.Case?) -> String {
        //Tiret sans case
        guard let position else { return "–" }

        //Retour des coordonnées
        return "(\(position.x), \(position.y))"
    }

    // MARK: - Dessin

    private func suivre() {
        let entrees = entrees()
        reglerSuivi(entrees)
        let raison = ViseeHarebourg.inactive(entrees)
        let affichee = ViseeHarebourg.raisonAffichee(raison, avant: inactive, dofusDevant: cible != nil)
        if inactive != affichee { inactive = affichee }
        guard raison == nil, let cible, let grille = entrees.grille, let lanceur = entrees.lanceur,
              let fraction = cible.pointeur(),
              let estimation = AideBoss.shared.suivi.estimation(cible.perso)
        else { return montrer(nil, cible: nil) }
        let taille = cible.contenu.size
        let survolee = grille.caseSous(fraction: fraction, contenu: taille)
        let arrivees = ViseeHarebourg.arrivees(survolee: survolee, lanceur: lanceur, estimation: estimation, portee: portee)
        montrer(Dessin(grille: grille, lanceur: lanceur, survolee: survolee, arrivees: arrivees), cible: cible)
    }

    /// Publie au seul changement ; pose le calque sur le contenu, ou le retire.
    private func montrer(_ nouveau: Dessin?, cible: FenetreJeu?) {
        if dessin != nouveau { dessin = nouveau }
        calque.poser(sur: nouveau == nil ? nil : cible)
    }

    /// Ce que fait le calque, ou pourquoi il ne dessine pas.
    static func libelle(_ inactive: ViseeHarebourg.Inactive?) -> String {
        switch inactive {
        case nil: L("boss.visee.active")
        case .reglage: L("boss.visee.inactive.reglage")
        case .pasHarebourg: L("boss.visee.inactive.pasHarebourg")
        case .panneauCache: L("boss.visee.inactive.panneauCache")
        case .pasSonTour: L("boss.visee.inactive.pasSonTour")
        case .grilleAbsente: L("boss.visee.inactive.grilleAbsente")
        case .sansLanceur: L("boss.visee.inactive.sansLanceur")
        case .sansConfusion: L("boss.visee.inactive.sansConfusion")
        case .sansSort: L("boss.visee.inactive.sansSort")
        case .horsDuJeu: L("boss.visee.inactive.horsDuJeu")
        case .horsPortee: L("boss.visee.inactive.horsPortee")
        }
    }
}

/**
 * Mesures des relevés du plateau - Cadence, captures et délai du pivot, pour le Diagnostic
 *
 * À part de `ViseePanel` : publiées à chaque relevé, elles ne font pas redessiner le calque.
 */
@MainActor
final class DiagnosticVisee: ObservableObject {
    static let shared = DiagnosticVisee()

    /** Mesures publiées : sur les relevés de la dernière seconde, et le délai du pivot au tour en cours **/
    struct Mesures: Equatable {
        var relevesParSeconde = 0
        var partContour = 0.0
        var captureMs = 0
        var calculMs = 0
        var delaiPivot: TimeInterval?
    }

    @Published private(set) var mesures = Mesures()
    /** Relevés de la dernière seconde : date et contour vu **/
    private var recents: [(date: Date, contour: Bool)] = []
    /** Tour en cours et son début **/
    private var tour: (perso: String, numero: Int?, debut: Date)?

    private init() {}

    /**
     * Relevé fait - Cadence, part des relevés qui ont vu le contour, durées
     */
    func releve(perso: String, tour numero: Int?, capture: TimeInterval, calcul: TimeInterval, contour: Bool) {
        //Nouveau tour : son début, pivot à retrouver
        let maintenant = Date()
        if tour.map({ $0.perso != perso || $0.numero != numero }) ?? true {
            tour = (perso, numero, maintenant)
            mesures.delaiPivot = nil
        }

        //Relevés de la dernière seconde
        recents.append((maintenant, contour))
        recents.removeAll { maintenant.timeIntervalSince($0.date) > 1 }

        //Mesures publiées
        mesures.relevesParSeconde = recents.count
        mesures.partContour = Double(recents.filter(\.contour).count) / Double(recents.count)
        mesures.captureMs = Int((capture * 1000).rounded())
        mesures.calculMs = Int((calcul * 1000).rounded())
    }

    /**
     * Pivot marqué par un relevé - Délai depuis le début du tour, le premier seulement
     */
    func pivotTrouve() {
        //Arrêt hors tour ou délai déjà mesuré
        guard let tour, mesures.delaiPivot == nil else { return }

        //Délai depuis le début du tour
        mesures.delaiPivot = Date().timeIntervalSince(tour.debut)
    }

    /** `~/Library/Logs/Synfus/Visee` : les captures qui ont déplacé un pivot, visuels du jeu hors du dépôt **/
    nonisolated static let dossierTraces = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library/Logs/Synfus/Visee", directoryHint: .isDirectory)
    /** Captures gardées : les plus récentes **/
    nonisolated static let tracesGardees = 12

    /**
     * Trace d'un pivot déplacé par un relevé - La capture lue et son constat, les plus anciennes effacées
     *
     * De quoi rejouer la détection sur ce que Synfus a vu, sans le calque :
     * `pivots.log` porte une ligne par capture, sous le même horodatage.
     */
    nonisolated static func garder(_ capture: CGImage, constat: String) {
        //Dossier et horodatage
        let gestionnaire = FileManager.default
        guard (try? gestionnaire.createDirectory(at: dossierTraces, withIntermediateDirectories: true)) != nil,
              let donnees = CapturesCalibrage.png(capture) else { return }
        let horodatage = Date().formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true)
            .dateSeparator(.omitted).timeSeparator(.omitted))

        //Capture, puis sa ligne au journal
        try? donnees.write(to: dossierTraces.appending(path: "pivot-\(horodatage).png"), options: .atomic)
        let ligne = Data("\(horodatage) \(constat)\n".utf8)
        let journal = dossierTraces.appending(path: "pivots.log")
        if let poignee = try? FileHandle(forWritingTo: journal) {
            //Ajout en fin de journal
            _ = try? poignee.seekToEnd()
            try? poignee.write(contentsOf: ligne)
            try? poignee.close()
        } else {
            //Premier constat : journal créé
            try? ligne.write(to: journal, options: .atomic)
        }

        //Captures au-delà des plus récentes effacées
        let captures = ((try? gestionnaire.contentsOfDirectory(atPath: dossierTraces.path)) ?? [])
            .filter { $0.hasPrefix("pivot-") && $0.hasSuffix(".png") }.sorted()
        for ancienne in captures.dropLast(tracesGardees) {
            try? gestionnaire.removeItem(at: dossierTraces.appending(path: ancienne))
        }
    }

    /**
     * Libellé des mesures - Une ligne du Diagnostic
     */
    static func libelle(_ m: Mesures) -> String {
        //Délai du pivot, ou tiret tant qu'il n'est pas trouvé
        let pivot = m.delaiPivot.map { $0.formatted(.number.precision(.fractionLength(1))) } ?? "–"

        //Retour du libellé
        return L("boss.visee.mesures", m.relevesParSeconde, Int((m.partContour * 100).rounded()), m.captureMs, m.calculMs, pivot)
    }
}

/// Le calque tel que `ViseePanel` le publie.
struct ViseeVue: View {
    @ObservedObject private var visee = ViseePanel.shared

    var body: some View {
        if let dessin = visee.dessin { CalqueVisee(dessin: dessin) }
    }
}

/// Le dessin du calque : la case survolée d'un filet, l'arrivée pleine et
/// nommée (rouge hors de la zone du sort), la voisine en pointillés, le pivot cerclé — en Nuit quel que soit le
/// thème de l'app : posé sur le jeu, il se lit sur n'importe quel décor.
struct CalqueVisee: View {
    let dessin: ViseePanel.Dessin

    var body: some View {
        GeometryReader { geo in
            Canvas { contexte, _ in Self.dessiner(dessin, taille: geo.size, dans: contexte) } symbols: {
                Self.etiquette(L("boss.visee.tombeIci")).tag(Symbole.tombeIci)
                Self.etiquette(L("boss.visee.tombeDehors")).tag(Symbole.tombeDehors)
            }
        }
        .accessibilityHidden(true)
    }

    private enum Symbole: Hashable { case tombeIci, tombeDehors }

    private static func etiquette(_ texte: String) -> some View {
        Text(texte)
            .font(Jetons.typoMicro.font)
            .foregroundStyle(Color.jeton(\.encre, en: .nuit))
            .padding(.horizontal, Jetons.espace1)
            .background(RoundedRectangle(cornerRadius: Jetons.rayon1)
                .fill(Color.jeton(\.plaque, en: .nuit).opacity(Jetons.opacitePlaque)))
    }

    /// Assez pour voir l'arrivée d'un coup d'œil, assez peu pour voir la case du jeu dessous.
    private static let voileArrivee = 0.55

    private static func chemin(_ sommets: [CGPoint]) -> Path {
        Path { $0.addLines(sommets); $0.closeSubpath() }
    }

    /// Un trait sur un halo de la plaque : il se lit sur le damier bleu comme sur le sol clair.
    private static func tracer(_ chemin: Path, _ couleur: Color, largeur: CGFloat, pointille: Bool = false,
                               dans contexte: GraphicsContext) {
        let tirets: [CGFloat] = pointille ? [largeur * 2, largeur * 2] : []
        contexte.stroke(chemin, with: .color(Color.jeton(\.plaque, en: .nuit).opacity(Jetons.opacitePlaque)),
                        style: StrokeStyle(lineWidth: largeur * 2.5, lineJoin: .round))
        contexte.stroke(chemin, with: .color(couleur), style: StrokeStyle(lineWidth: largeur, lineJoin: .round, dash: tirets))
    }

    private static func dessiner(_ dessin: ViseePanel.Dessin, taille: CGSize, dans contexte: GraphicsContext) {
        let grille = dessin.grille
        let a = grille.a(taille)
        let trait = Jetons.epaisseurFocus
        // Le pivot : un anneau dans sa case.
        let pivot = grille.centre(dessin.lanceur, contenu: taille)
        tracer(Path(ellipseIn: CGRect(x: pivot.x - a * 0.6, y: pivot.y - a * 0.3, width: a * 1.2, height: a * 0.6)),
               Color.jeton(\.encre, en: .nuit), largeur: trait, dans: contexte)
        // La case visée.
        tracer(chemin(grille.losange(dessin.survolee, contenu: taille)), Color.jeton(\.encre, en: .nuit),
               largeur: Jetons.epaisseurFilet, dans: contexte)
        for arrivee in dessin.arrivees.reversed() {
            let losange = chemin(grille.losange(arrivee.position, contenu: taille))
            // Hors de la zone du sort, la case est rouge : le sort partirait dans le vide.
            let couleur = arrivee.dansLaZone ? Color.jeton(\.succes, en: .nuit) : Color.jeton(\.danger, en: .nuit)
            if arrivee.principale {
                contexte.fill(losange, with: .color(couleur.opacity(Self.voileArrivee)))
                tracer(losange, couleur, largeur: trait, dans: contexte)
            } else {
                tracer(losange, arrivee.dansLaZone ? Color.jeton(\.avertissement, en: .nuit) : couleur,
                       largeur: trait, pointille: true, dans: contexte)
            }
        }
        if let principale = dessin.arrivees.first(where: \.principale),
           let etiquette = contexte.resolveSymbol(id: principale.dansLaZone ? Symbole.tombeIci : Symbole.tombeDehors) {
            let centre = grille.centre(principale.position, contenu: taille)
            contexte.draw(etiquette, at: CGPoint(x: centre.x, y: centre.y - a / 2 - Jetons.espace1), anchor: .bottom)
        }
    }
}
