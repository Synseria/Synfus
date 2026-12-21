import AppKit
import CoreGraphics
import Foundation

/// L'assistant de forgemagie, tant que son panneau est ouvert : le catalogue
/// des runes (DofusDB, gardé sur le disque), une séance par perso, et la cible
/// de jet voulue. L'atelier du perso devant se capture toutes les
/// `intervalle` : la première lecture le cherche dans tout le contenu ; trouvé,
/// les suivantes se bornent à sa table et son reliquat, sans l'historique.
/// Une image identique à la précédente ne repasse pas par l'OCR et confirme
/// la lecture d'avant. Après un clic du joueur dans l'atelier, la lecture
/// plausible pour ce clic est retenue d'emblée (`AttenteClic.plausible`) ; la
/// rune conseillée est entourée sur le jeu (`CalqueSurJeu`). Lire et
/// conseiller seulement : le clic est observé, jamais émis ; rien n'est posé
/// ni fusionné.
@MainActor
final class ForgemagieModele: ObservableObject {
    static let shared = ForgemagieModele()

    @Published private(set) var catalogue: CatalogueFM? {
        didSet {
            conseils = DernierCalcul()
            derniereLecture = nil
            entreesDifficulte = nil
            revoirDifficulte()
        }
    }
    /// Le téléchargement du catalogue a échoué, sans copie sur le disque.
    @Published private(set) var catalogueIndisponible = false
    @Published private(set) var suivis: [String: SuiviFM] = [:]
    @Published private(set) var perso: String?
    /// L'atelier n'est pas à l'écran, à la dernière lecture.
    @Published private(set) var absent = false
    /// La cible de jet, par effet, quand elle n'est pas le jet max (le jet parfait).
    @Published private(set) var cibles: [Int: Int] = [:]
    /// Un clic dans l'atelier attend sa lecture sûre : le conseil d'avant ne vaut plus.
    @Published private(set) var enLecture = false
    /** Difficulté d'atteindre les cibles depuis la dernière lecture retenue **/
    @Published private(set) var difficulte: DifficulteFM?

    var suivi: SuiviFM { perso.flatMap { suivis[$0] } ?? SuiviFM() }

    /** Entre deux captures de l'atelier : une image identique ne coûte qu'une empreinte **/
    static let intervalle: Duration = .milliseconds(50)
    /** Dofus pas devant : rien à lire, on regarde moins souvent **/
    static let intervalleDerriere: Duration = .milliseconds(500)
    /** L'atelier absent : l'OCR du contenu entier coûte **/
    static let intervalleAbsent: Duration = .seconds(3)
    /** Sans clic en attente, deux OCR d'images qui bougent (survol, défilement) à cet écart au moins **/
    static let ecartOCR: TimeInterval = 0.12
    /// Autour du dernier cadre lu : l'atelier se déplace peu, la table s'allonge.
    nonisolated private static let marge = 0.08
    /// Après un téléchargement manqué, le suivant attend.
    private static let delaiNouvelEssai: TimeInterval = 60

    private var tache: Task<Void, Never>?
    private var region: ZoneEcran?
    /// L'empreinte et son résultat ne sont publiés qu'ensemble, après l'OCR.
    private var derniereLecture: LectureAtelierFM?
    private var telechargement: Task<Void, Never>?
    private var dernierEssai = Date.distantPast
    /// L'observation des clics (passive : rien n'est intercepté ni émis).
    private var moniteurClic: Any?
    /// Le clic en attente de sa lecture sûre.
    private var clic: SuiviFM.AttenteClic?
    /** Fin du dernier OCR **/
    private var dernierOCR = Date.distantPast
    /** Reconnaissance de l'objet en cours, candidats de chaque requête faite, et le dernier échec réseau **/
    private var reconnaissance: Task<Void, Never>?
    private var candidats: [String: [ObjetConnu]] = [:]
    private var echecReconnaissance = Date.distantPast
    /** Après un échec réseau, la requête suivante attend **/
    private static let delaiReconnaissance: TimeInterval = 10
    /** Estimation de la difficulté en cours, et ses entrées **/
    private var estimation: Task<Void, Never>?
    private var entreesDifficulte: (ConseilFM.Etat, [Int: Int])?
    // Paresseux : la vue observe `shared`, qui ne doit pas se construire pendant sa propre initialisation.
    private lazy var calque = CalqueSurJeu(CalqueForgemagie())

    private init() {}

    func demarrer() {
        guard tache == nil else { return }
        if moniteurClic == nil {
            moniteurClic = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp]) { _ in
                MainActor.assumeIsolated { ForgemagieModele.shared.clique() }
            }
        }
        boucler(apres: .zero)
    }

    private func boucler(apres attente: Duration) {
        tache?.cancel()
        tache = Task { [weak self] in
            try? await Task.sleep(for: attente)
            while !Task.isCancelled {
                let pause = await self?.lire() ?? Self.intervalle
                try? await Task.sleep(for: pause)
            }
        }
    }

    /// Fermé, le panneau oublie tout : rouvert, il ne compare pas avec un atelier vu il y a longtemps.
    func arreter() {
        tache?.cancel()
        tache = nil
        if let moniteurClic { NSEvent.removeMonitor(moniteurClic) }
        moniteurClic = nil
        clic = nil
        enLecture = false
        calque.poser(sur: nil)
        suivis = [:]
        region = nil
        derniereLecture = nil
        cibles = [:]
        absent = false
        reconnaissance?.cancel()
        reconnaissance = nil
        estimation?.cancel()
        entreesDifficulte = nil
        difficulte = nil
    }

    // MARK: - Cible

    /// La cible d'une ligne : celle choisie, sinon son jet max, sinon sa valeur (une exo).
    func cible(_ ligne: ObjetFM.Ligne) -> Int { cibles[ligne.effet] ?? ligne.max ?? ligne.valeur }

    /**
     * Cible d'une ligne fixée - Le jet max n'est pas retenu comme choix
     */
    func fixerCible(_ ligne: ObjetFM.Ligne, a valeur: Int) {
        //Cible bornée à zéro, oubliée au jet max
        let nouvelle = max(0, valeur)
        var nouvelles = cibles
        nouvelles[ligne.effet] = nouvelle == (ligne.max ?? ligne.valeur) ? nil : nouvelle
        changerCibles(nouvelles)
    }

    /// Le jet parfait : chaque ligne vise son jet max.
    func jetParfait() { changerCibles([:]) }

    /**
     * Cibles changées - Gardées avec l'objet s'il est épinglé
     */
    private func changerCibles(_ nouvelles: [Int: Int]) {
        //Arrêt si rien ne change
        guard nouvelles != cibles else { return }

        //Cibles en place, et sur l'objet épinglé
        cibles = nouvelles
        revoirDifficulte()
        revoirCalque()
        if let id = suivi.objetConnu?.id {
            let prefs = Preferences.shared
            let liste = ObjetFMEpingle.cibles(nouvelles, de: id, dans: prefs.objetsFM)
            if liste != prefs.objetsFM { prefs.objetsFM = liste }
        }
    }

    // MARK: - Objet

    /** Objet reconnu sur l'atelier du perso devant **/
    var objetConnu: ObjetConnu? { suivi.objetConnu }

    /** L'objet reconnu est épinglé **/
    var epingle: Bool { objetConnu.map { objet in Preferences.shared.objetsFM.contains { $0.objet.id == objet.id } } ?? false }

    /**
     * Gestion du bouton d'épingle - L'objet reconnu épinglé avec ses cibles, ou désépinglé
     */
    func basculerEpingle() {
        //Arrêt sans objet reconnu
        guard let objet = objetConnu else { return }

        //Bascule dans la liste des préférences
        let prefs = Preferences.shared
        prefs.objetsFM = ObjetFMEpingle.basculer(objet, cibles: cibles, dans: prefs.objetsFM)
    }

    /**
     * Gestion du bouton « Nouvel objet » - La séance du perso repart de zéro, l'atelier se relit
     */
    func nouvelObjet() {
        //Arrêt sans perso suivi
        guard let perso else { return }

        //Séance remise à zéro, cibles oubliées, relecture complète
        var suivi = suivis[perso] ?? SuiviFM()
        suivi.nouvelObjet()
        suivis[perso] = suivi
        cibles = [:]
        derniereLecture = nil
        region = nil
        clic = nil
        enLecture = false
        reconnaissance?.cancel()
        reconnaissance = nil
        revoirDifficulte()
        revoirCalque()
        boucler(apres: .zero)
    }

    /**
     * Reconnaissance de l'objet sur l'atelier - Parmi les candidats déjà connus, sinon par DofusDB
     */
    private func reconnaitre(perso devant: String, catalogue: CatalogueFM) {
        //Arrêt si l'objet est reconnu ou une recherche en cours
        guard let suivi = suivis[devant], suivi.confirme, let atelier = suivi.atelier,
              suivi.objetConnu == nil, reconnaissance == nil else { return }

        //Parmi les candidats de la requête de ces lignes, déjà rendus
        let lues = atelier.lignesLues
        guard let requete = ObjetsConnusDofusDB.requete(lues, catalogue: catalogue) else { return }
        if let connus = candidats[requete.cle] {
            if let objet = ObjetConnu.reconnaitre(lues, parmi: connus) { reconnu(objet, perso: devant) }
            return
        }

        //Requête à DofusDB, espacée après un échec
        guard Date().timeIntervalSince(echecReconnaissance) >= Self.delaiReconnaissance else { return }
        reconnaissance = Task { [weak self] in
            //Candidats rendus, ou échec noté
            let trouves = try? await ObjetsConnusDofusDB.candidats(requete, catalogue: catalogue)
            guard let self, !Task.isCancelled else { return }
            self.reconnaissance = nil
            guard let trouves else {
                self.echecReconnaissance = Date()
                return
            }

            //Objet reconnu sur la lecture du moment
            self.candidats[requete.cle] = trouves
            if self.suivis[devant]?.confirme == true, let lues = self.suivis[devant]?.atelier?.lignesLues,
               ObjetsConnusDofusDB.requete(lues, catalogue: catalogue)?.cle == requete.cle,
               let objet = ObjetConnu.reconnaitre(lues, parmi: trouves) {
                self.reconnu(objet, perso: devant)
            }
        }
    }

    /**
     * Objet reconnu pour un perso - Ses bornes dans la séance, ses cibles épinglées reprises
     */
    private func reconnu(_ objet: ObjetConnu, perso devant: String) {
        //Séance complétée par l'objet
        guard var suivi = suivis[devant], suivi.objetConnu == nil else { return }
        suivi.reconnu(objet)
        suivis[devant] = suivi

        //Cibles de l'objet épinglé, pour le perso devant
        guard devant == perso else { return }
        if cibles.isEmpty, let epingle = Preferences.shared.objetsFM.first(where: { $0.objet.id == objet.id }) {
            cibles = epingle.cibles
        }
        revoirDifficulte()
        revoirCalque()
    }

    /** L'objet lu tel que le conseil le voit ; `nil` sans lecture retenue **/
    var etatConseil: ConseilFM.Etat? {
        //Dernière lecture retenue, niveau de l'objet reconnu
        guard let atelier = suivi.atelier else { return nil }
        return ConseilFM.Etat(objet: atelier.objet, mins: atelier.mins, reliquat: atelier.reliquat ?? 0, niveau: suivi.objetConnu?.niveau)
    }

    var ciblesLues: [Int: Int] { suivi.ciblesLues(cibles) }

    private struct EntreesConseil: Equatable {
        let etat: ConseilFM.Etat
        let cibles: [Int: Int]
    }
    private var conseils = DernierCalcul<EntreesConseil, [ConseilFM.Proposition]>()

    /// La liste et le calque partagent le même classement.
    func propositions(nombre: Int) -> [ConseilFM.Proposition] {
        guard let catalogue, let etat = etatConseil else { return [] }
        let cle = EntreesConseil(etat: etat, cibles: ciblesLues)
        let liste = conseils.valeur(pour: cle) {
            ConseilFM.propositions(etat, cibles: cle.cibles, catalogue: catalogue, nombre: .max)
        }
        return Array(liste.prefix(nombre))
    }

    /**
     * Difficulté revue - Estimée hors du fil principal quand l'objet lu ou les cibles changent
     */
    private func revoirDifficulte() {
        //Arrêt si rien n'a changé
        let entrees = suivi.lectureComplete ? etatConseil.map { ($0, ciblesLues) } : nil
        guard entrees?.0 != entreesDifficulte?.0 || entrees?.1 != entreesDifficulte?.1 else { return }
        entreesDifficulte = entrees
        estimation?.cancel()

        difficulte = nil
        guard let catalogue, let (etat, cibles) = entrees else { return }

        //Simulation annulable, publiée si les entrées sont toujours celles-là
        estimation = Task(priority: .utility) { [weak self] in
            let resultat = await DifficulteFM.simuler(etat, cibles: cibles, catalogue: catalogue)
            guard let self, !Task.isCancelled, self.entreesDifficulte?.0 == etat, self.entreesDifficulte?.1 == cibles else { return }
            self.difficulte = resultat
        }
    }

    // MARK: - Clic et calque

    /**
     * Gestion d'un clic du joueur dans l'atelier - Une fusion, peut-être : relecture immédiate
     *
     * La case de rune sous le clic, si c'en est une, borne ce que la lecture
     * suivante peut montrer pour être retenue d'emblée.
     */
    private func clique() {
        //Arrêt hors de l'atelier du perso devant
        guard tache != nil, !absent, let region, let fenetre = FenetreJeu.devant(), fenetre.perso == perso,
              let pointeur = fenetre.pointeur(), region.rect.contains(pointeur) else { return }

        //Rune sous le clic et sa puissance
        let atelier = suivi.atelier
        let rune = atelier?.runes?.rune(sous: pointeur).flatMap { cliquee in
            catalogue?.runes[cliquee.effet]?.first { $0.rang == cliquee.rang }
                .map { SuiviFM.AttenteClic.Rune(effet: $0.effet, puissance: $0.puissance) }
        }

        //Attente de la lecture, conseil voilé, relecture tout de suite
        clic = SuiviFM.AttenteClic(le: Date(), avant: atelier, rune: rune)
        DiagnosticFM.shared.clic()
        if !enLecture { enLecture = true }
        revoirCalque()
        boucler(apres: .zero)
    }

    /**
     * Lecture vue depuis le clic - Le conseil revient quand l'attente est finie
     *
     * `nil` : rien de lu ; `sure` : la lecture a été retenue.
     */
    private func suivreClic(_ atelier: AtelierFM?, sure: Bool) {
        //Arrêt sans clic en attente, ou attente pas finie
        guard let attente = clic, attente.lu(atelier, sure: sure, a: Date()) else { return }

        //Fin de l'attente, conseil rendu
        clic = nil
        enLecture = false
        DiagnosticFM.shared.conseilRendu()
    }

    /// Le calque sur le jeu : la rune conseillée entourée, tant que l'atelier
    /// du perso devant est lu, sûr, et sans clic en attente.
    func revoirCalque() {
        let fenetre = FenetreJeu.devant()
        let montre = tache != nil && !absent && !enLecture && fenetre?.perso == perso
            && derniereLecture != nil && suivi.lectureComplete && runeEntouree != nil
        calque.poser(sur: montre ? fenetre : nil)
    }

    /// La case de la meilleure rune, en fractions du contenu, et l'écart entre deux cases.
    var runeEntouree: (centre: CGPoint, pas: CGFloat)? {
        guard let rune = propositions(nombre: 1).first?.rune, let runes = suivi.atelier?.runes,
              let centre = runes.centre(effet: rune.effet, rang: rune.rang) else { return nil }
        return (centre, runes.pas)
    }

    // MARK: - Lecture

    /**
     * Oubli du catalogue en mémoire (« Vider les caches ») - Redemandé à la prochaine lecture
     */
    func oublierCatalogue() {
        //Catalogue vide, nouvel essai permis tout de suite
        catalogue = nil
        dernierEssai = .distantPast
    }

    private func chargerCatalogue() {
        guard catalogue == nil, telechargement == nil else { return }
        let gardees = CatalogueFMDofusDB.gardees()
        if let gardees { catalogue = gardees.catalogue }
        guard DofusDB.aTelecharger(gardees?.date) || gardees?.aCompleter == true,
              Date().timeIntervalSince(dernierEssai) >= Self.delaiNouvelEssai else { return }
        dernierEssai = Date()
        telechargement = Task {
            defer { telechargement = nil }
            do {
                let neuves = try await CatalogueFMDofusDB.telecharger()
                try? CatalogueFMDofusDB.garder(neuves)
                catalogue = neuves.catalogue
                catalogueIndisponible = false
            } catch {
                catalogueIndisponible = catalogue == nil
            }
        }
    }

    /**
     * Lecture de l'atelier - Pause avant la suivante
     */
    private func lire() async -> Duration {
        //Catalogue et calque, quoi qu'il arrive
        chargerCatalogue()
        defer { revoirCalque() }
        suivreClic(nil, sure: false)

        //Arrêt sans catalogue ni perso Dofus devant
        guard let catalogue, WindowManager.shared.frontmostIsDofus, let devant = LecteurEcran.shared.persoAuPremierPlan
        else { return Self.intervalleDerriere }

        if perso != devant {
            perso = devant
            region = nil
            derniereLecture = nil
            clic = nil
            enLecture = false
            cibles = Preferences.shared.objetsFM.first { $0.objet.id == suivi.objetConnu?.id }?.cibles ?? [:]
            dernierOCR = .distantPast
            revoirDifficulte()
        }

        //Capture de la table, ou du contenu entier tant que l'atelier n'est pas trouvé
        let zone = region ?? ZoneEcran.entiere
        let debut = Date()
        guard let image = await LecteurEcran.shared.imageDevant(region: zone, perso: devant) else {
            if !Task.isCancelled { derniereLecture = nil }
            return Self.intervalle
        }
        guard !Task.isCancelled else { return Self.intervalle }
        DiagnosticFM.shared.capture(Date().timeIntervalSince(debut))

        //Image inchangée : pas d'OCR, la lecture d'avant est confirmée
        let signature = await Self.empreinte(image)
        guard !Task.isCancelled, LecteurEcran.shared.persoAuPremierPlan == devant else { return Self.intervalle }
        if let derniereLecture, derniereLecture.identique(perso: devant, zone: zone, empreinte: signature) {
            confirmer(derniereLecture.atelier, perso: devant, catalogue: catalogue)
            return Self.intervalle
        }

        //Image qui bouge sans clic (survol, défilement) : OCR espacés
        DiagnosticFM.shared.changement()
        if clic == nil, Date().timeIntervalSince(dernierOCR) < Self.ecartOCR { return Self.intervalle }

        //OCR de l'image nouvelle
        let debutOCR = Date()
        let textes = Self.dansLeContenu(await LecteurEcran.shared.textes(image: image), region: zone)
        guard !Task.isCancelled, LecteurEcran.shared.persoAuPremierPlan == devant else { return Self.intervalle }
        dernierOCR = Date()
        DiagnosticFM.shared.ocr(dernierOCR.timeIntervalSince(debutOCR))
        let lecture = AtelierFM.lire(textes, catalogue: catalogue)

        //Atelier perdu : retirer le calque avant de le rechercher sur tout l'écran.
        guard let atelier = lecture else {
            derniereLecture = nil
            if !absent { absent = true }
            if region != nil {
                region = nil
                dernierOCR = .distantPast
                return Self.intervalle
            }
            return Self.intervalleAbsent
        }

        //Atelier lu : la suite se borne à sa table
        derniereLecture = signature.map { LectureAtelierFM(perso: devant, zone: zone, empreinte: $0, atelier: atelier) }
        if absent { absent = false }
        //Si le montant manque, ne pas couper la zone où il pourrait réapparaître.
        region = atelier.reliquat == nil ? nil : Self.autour(atelier.cadreTable)

        //Retenue d'emblée si plausible pour le clic en attente, comparée complétée comme l'atelier d'avant
        let complete = (suivis[devant] ?? SuiviFM()).completer(atelier)
        let sure = suivi.objetConnu?.contreditPar(atelier.lignesLues) != true
            && clic?.plausible(complete, catalogue: catalogue) == true
        appliquer(atelier, perso: devant, catalogue: catalogue, sure: sure)
        suivreClic(suivi.atelier, sure: suivi.confirme)
        return Self.intervalle
    }

    /// Des pixels identiques confirment la lecture sans republier un atelier inchangé.
    private func confirmer(_ atelier: AtelierFM, perso: String, catalogue: CatalogueFM) {
        if !suivi.confirme {
            appliquer(atelier, perso: perso, catalogue: catalogue, sure: true)
        } else if suivi.objetConnu == nil {
            reconnaitre(perso: perso, catalogue: catalogue)
        }
        suivreClic(suivi.atelier, sure: true)
    }

    /// Une lecture versée à la séance du perso. Un autre perso, ou un autre
    /// objet sur l'atelier : la cible réglée ne vaut plus.
    private func appliquer(_ atelier: AtelierFM, perso devant: String, catalogue: CatalogueFM, sure: Bool) {
        var suivi = suivis[devant] ?? SuiviFM()
        let objet = suivi.objet
        suivi.lu(atelier, catalogue: catalogue, sure: sure)
        if suivi.objet != objet { cibles = [:] }
        if suivi != suivis[devant] { suivis[devant] = suivi }

        //Objet à reconnaître
        reconnaitre(perso: devant, catalogue: catalogue)
        revoirDifficulte()
    }

    /// Les cadres des textes d'une région, ramenés au contenu entier.
    nonisolated static func dansLeContenu(_ textes: [DetectionZones.TexteVu], region: ZoneEcran) -> [DetectionZones.TexteVu] {
        let r = region.rect
        return textes.map { texte in
            let c = texte.cadre
            return DetectionZones.TexteVu(texte: texte.texte, cadre: CGRect(
                x: r.minX + c.minX * r.width, y: r.minY + c.minY * r.height, width: c.width * r.width, height: c.height * r.height))
        }
    }

    /// L'empreinte des pixels d'une capture : deux captures identiques ont la même.
    @concurrent private static func empreinte(_ image: CGImage) async -> Int? {
        guard let donnees = image.dataProvider?.data as Data? else { return nil }
        var hasher = Hasher()
        hasher.combine(image.width)
        hasher.combine(donnees)
        return hasher.finalize()
    }

    /// Le cadre lu, élargi de `marge` et borné au contenu.
    nonisolated static func autour(_ cadre: CGRect) -> ZoneEcran {
        let r = cadre.insetBy(dx: -marge, dy: -marge).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        return ZoneEcran(x: r.minX, y: r.minY, largeur: r.width, hauteur: r.height)
    }

    #if DEBUG
    /**
     * Séance d'exemple des captures - Rien ne se lit à l'écran ni ne se télécharge
     */
    func poserPourCaptures(catalogue: CatalogueFM, suivi: SuiviFM, perso: String, cibles: [Int: Int], difficulte: DifficulteFM?) {
        //Catalogue, séance du perso, cibles et difficulté posés tels quels
        self.catalogue = catalogue
        suivis = [perso: suivi]
        self.perso = perso
        self.cibles = cibles
        self.difficulte = difficulte
        absent = false
    }
    #endif
}
