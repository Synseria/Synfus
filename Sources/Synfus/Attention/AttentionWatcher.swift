import AppKit
import Combine
import os

/// Ce que Synfus fait quand un perso réclame l'attention.
enum AttentionAction: String, Codable, CaseIterable, Identifiable {
    case ignore
    case highlight
    case focus

    var id: String { rawValue }

    var label: String {
        switch self {
        case .ignore: return L("attention.ignorer")
        case .highlight: return L("attention.signaler")
        case .focus: return L("attention.basculer")
        }
    }

    var explanation: String {
        switch self {
        case .ignore:
            return L("attention.ignorer.aide")
        case .highlight:
            return L("attention.signaler.aide")
        case .focus:
            return L("attention.basculer.aide")
        }
    }

    /// Le Dock n'est relevé que s'il y a un perso à signaler et une suite à
    /// donner : sinon le minuteur ne tourne même pas.
    func veilleLeDock(persos: Int) -> Bool {
        self != .ignore && persos > 0
    }
}

/// Détecte qu'un perso réclame l'attention, par deux sources.
///
/// La première, quand macOS la fournit : la demande elle-même, lue chez
/// LaunchServices (`DemandesAttention`). Le processus est connu exactement, et
/// la demande arrive avant même que l'icône ne saute.
///
/// La seconde, toujours relevée : les rebonds d'icône dans le Dock, à la
/// cadence que le détecteur demande (`BounceDetector.cadence`). Aucune API
/// publique ne signale qu'une *autre* app réclame l'attention ; en revanche le
/// Dock anime l'icône, et il expose sa position animée via l'Accessibilité :
/// `AXPosition.y` chute le temps du saut, puis revient. Tant que la première
/// source parle, ce saut n'est qu'un témoin, comparé à la demande ; il reprend
/// la main si elle manque ou se tait. Dans les deux cas, le jeu lui-même n'est
/// ni lu ni sollicité.
@MainActor
final class AttentionWatcher: ObservableObject {
    static let shared = AttentionWatcher()

    /// Persos actuellement en train de réclamer l'attention.
    @Published private(set) var alerting: Set<String> = []

    /// Le lecteur du Dock, hors main, qui garde les éléments AX d'un tour à
    /// l'autre : en régime permanent, le tour ne relit que positions et tailles.
    private let dockReader = DockGeometryReader()
    private let diagnostics = AttentionDiagnostics.shared

    /// Persos triés par pid croissant, tenus à jour par abonnement plutôt que
    /// retriés à chaque tour : la liste ne change qu'à l'inventaire, bien
    /// moins souvent que ce tour ne passe.
    private var sortedClients: [DofusClient] = []
    /// Le réglage tel qu'émis : `@Published` publie avant d'affecter.
    private var action: AttentionAction = .ignore
    private var subscriptions: Set<AnyCancellable> = []

    /// Relevé du tour précédent. Les chaînes du Diagnostic ne sont recomposées
    /// que si les valeurs numériques ont bougé.
    private var lastInventory: DockInspector.Inventory?

    private var timer: Timer?
    /// Un relevé à la fois : un Dock lent fait sauter des tours plutôt que
    /// d'empiler des lectures.
    private var readInFlight = false
    private var detector = BounceDetector()
    /// Le dernier déclenchement par processus : la demande lue chez macOS et le saut vu au Dock
    /// désignent le même tour, une seule réaction.
    private var lastTrigger: [pid_t: Date] = [:]

    /// Délai de garde d'un saut vu au Dock : un saut dure environ une seconde, et une demande
    /// critique le répète. Une demande lue chez macOS n'a besoin que de `gardeMacOS` : la
    /// notification et la sonde sont déjà fondues en une (`DemandesAttention`), et un vrai tour
    /// du même client peut suivre de près.
    private let cooldown: TimeInterval = 4
    private let gardeMacOS: TimeInterval = 1.5

    /// La demande d'attention lue là où macOS la pose. Quand l'écoute est en place, le saut de
    /// l'icône dans le Dock n'est plus qu'un témoin, journalisé et comparé.
    private let demandes = DemandesAttention.shared
    /// Les demandes récentes reçues de macOS, par processus : un saut vu au Dock se compare à
    /// celle de *son* processus (deux persos peuvent demander à moins d'une seconde d'écart).
    private var demandesRecentes: [pid_t: TimeInterval] = [:]
    /// Demandes reçues depuis le lancement, et sauts du Dock d'affilée sans aucune demande de macOS
    /// autour : si macOS se tait (un futur système qui ne lève plus le drapeau), le Dock reprend.
    private var demandesRecues = 0
    private var sautsOrphelins = 0
    /// Heure de démarrage de chaque client : l'ordre des icônes du Dock, mieux que les pid.
    private var lancements: [pid_t: TimeInterval] = [:]
    /// Lisible par `log show --predicate 'subsystem == "fr.synseria.Synfus" AND category == "attention"'`.
    private static let journal = Logger(subsystem: "fr.synseria.Synfus", category: "attention")

    /// D'où vient un déclenchement.
    private enum Origine: String {
        case macOS
        case dock
    }

    private init() {}

    func start() {
        demandes.quandDemande = { [weak self] pid, source in self?.demande(pid: pid, source: source) }
        // `@Published` émet la nouvelle valeur avant de l'affecter : c'est bien
        // elle que l'on trie, pas la précédente.
        WindowManager.shared.$clients.sink { [weak self] clients in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.sortedClients = clients.sorted { $0.pid < $1.pid }
                // Un perso qui se ferme en pleine alerte n'a plus de raison d'y
                // rester : sans cette purge, `alerting` grossirait d'un
                // `slotKey` mort à chaque fermeture pendant un rebond.
                let vivants = Set(clients.map(\.slotKey))
                let purge = self.alerting.intersection(vivants)
                if purge != self.alerting { self.alerting = purge }
                self.reviewArming()
            }
        }
        .store(in: &subscriptions)
        Preferences.shared.$attentionAction.removeDuplicates().sink { [weak self] action in
            MainActor.assumeIsolated {
                self?.action = action
                self?.reviewArming()
            }
        }
        .store(in: &subscriptions)
        // Un client que l'utilisateur active lui-même (clic, ⌘-Tab) a été regardé : ses alertes
        // s'éteignent, comme après une bascule de Synfus (`clear(_:)`). `@Published` émet avant
        // d'affecter : on lit le pid émis, pas `frontmostPID`.
        WindowManager.shared.$frontmostPID.removeDuplicates().sink { [weak self] pid in
            MainActor.assumeIsolated {
                guard let self, let pid else { return }
                self.clear(pid: pid)
            }
        }
        .store(in: &subscriptions)
    }

    /// Le perso vient d'être regardé : on éteint son alerte.
    func clear(_ client: DofusClient) {
        guard alerting.contains(client.slotKey) else { return }
        alerting.remove(client.slotKey)
    }

    /// Les alertes de tous les persos d'un processus.
    private func clear(pid: pid_t) {
        let cles = Set(sortedClients.filter { $0.pid == pid }.map(\.slotKey))
        if !alerting.isDisjoint(with: cles) { alerting.subtract(cles) }
    }

    /// Sans perso connecté, ou réglage sur « Ignorer », le minuteur s'arrête :
    /// cinq réveils par seconde pour ne rien relever.
    private func reviewArming() {
        guard action.veilleLeDock(persos: sortedClients.count) else { return disarm() }
        guard timer == nil else { return }
        let ecoute = demandes.demarrer()
        diagnostics.update(sourceMacOS: ecoute)
        arm(every: detector.cadence)
    }

    /// La tolérance, un cinquième du pas, laisse le système grouper ce réveil
    /// sans rien manquer.
    private func arm(every interval: TimeInterval) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer?.tolerance = interval / 5
    }

    private func disarm() {
        guard let timer else { return }
        timer.invalidate()
        self.timer = nil
        demandes.suspendre()
        // Au réarmement, les positions de repos d'avant ne disent plus rien.
        detector = BounceDetector()
        lastInventory = nil
        diagnostics.update(pairing: [])
        diagnostics.update(pairingReliable: true)
        diagnostics.update(decalageDock: false)
        sautsOrphelins = 0
        if !alerting.isEmpty { alerting.removeAll() }
    }

    private func tick() {
        guard !readInFlight else { return }
        readInFlight = true
        // Un processus, une icône : les processus vivants périment la structure
        // en cache dès qu'un client se lance ou se ferme. `clients` ne suffirait
        // pas : un client au login sur un autre bureau a une icône sans avoir
        // de perso, et le cache serait périmé à jamais.
        let pids = WindowManager.shared.liveDofusPIDs
        demandes.surveiller(pids: pids)
        Task {
            let inventory = await dockReader.read(pids: pids)
            readInFlight = false
            // Désarmé pendant la lecture : plus rien à signaler.
            guard timer != nil else { return }
            ingest(inventory, pids: pids)
        }
    }

    private func ingest(_ inventory: DockInspector.Inventory, pids: Set<pid_t>) {
        let items = inventory.items
        // Une lecture du Dock en échec rend un relevé vide alors que des clients vivent : le
        // donner au détecteur effaçait ses repères (≈ 0,6 s d'aveuglement, de quoi manquer un
        // saut entier). On saute simplement ce tour.
        if items.isEmpty, !pids.isEmpty { return }
        retenirLancements(pids)

        // Les icônes du Dock s'ajoutent dans l'ordre de lancement des apps : on
        // les apparie rang à rang avec les processus triés par heure de démarrage
        // (les pid, eux, rebouclent). C'est une hypothèse, d'où son affichage dans
        // l'onglet Diagnostic — et elle porte sur les **processus**, pas sur les
        // persos : un client resté à l'écran de connexion a son icône sans avoir
        // de perso, et zipper les deux listes décalait tous les rangs suivants
        // (cf. `DockPairing`). Quand macOS fournit les demandes, l'appariement ne
        // sert plus qu'au témoin.
        //
        // Ce tour de boucle passe cinq à dix fois par seconde : rien n'est republié
        // sans avoir changé, et les chaînes du Diagnostic ne sont même pas
        // recomposées tant que le relevé est numériquement le même.
        let apparies = DockPairing.apparier(nombreIcones: items.count, pidsVivants: pids,
                                            clients: sortedClients, lancements: lancements)
        let pidsDesIcones = DockPairing.pids(nombreIcones: items.count, pidsVivants: pids,
                                             lancements: lancements)
        diagnostics.update(pairing: zip(items, apparies).map {
            AttentionDiagnostics.Pair(dock: $0.key, character: $1?.name ?? L("attention.appariement.sansPerso"))
        })
        diagnostics.update(pairingReliable: DockPairing.fiable(nombreIcones: items.count,
                                                               pidsVivants: pids))
        if inventory != lastInventory {
            lastInventory = inventory
            diagnostics.update(reading: Self.describe(inventory))
        }

        let snapshot = BounceDetector.Snapshot(
            keys: items.map(\.key),
            y: items.reduce(into: [:]) { $0[$1.key] = $1.position.y },
            size: items.reduce(into: [:]) { $0[$1.key] = $1.size },
            dockTop: inventory.strip?.minY,
            mouseInDock: isMouseOverDock(inventory)
        )

        // Les processus disparus n'ont plus de délai de garde à porter.
        if lastTrigger.keys.contains(where: { !pids.contains($0) }) {
            lastTrigger = lastTrigger.filter { pids.contains($0.key) }
        }

        for rank in detector.ingest(snapshot, at: ProcessInfo.processInfo.systemUptime) where rank < items.count {
            sautAuDock(rang: rank, pid: pidsDesIcones[rank], client: apparies[rank])
        }
        if let timer, timer.timeInterval != detector.cadence { arm(every: detector.cadence) }
    }

    /// Une ligne lisible : où est le bandeau, et de combien chaque icône s'en
    /// écarte. Au repos les écarts sont constants ; pendant un rebond, celui de
    /// l'icône qui saute — et lui seul — se creuse.
    private static func describe(_ inventory: DockInspector.Inventory) -> String {
        guard let strip = inventory.strip else {
            return L("attention.releve.sansBandeau")
        }
        let ecarts = inventory.items
            .map { String(format: "%+.0f\u{00A0}px", $0.position.y - strip.minY) }
            .joined(separator: ", ")
        return L("attention.releve.bandeau", strip.minY, strip.height)
            + (ecarts.isEmpty ? L("attention.releve.aucune") : ecarts)
    }

    /// Le curseur survole-t-il le Dock ?
    ///
    /// `NSEvent.mouseLocation` compte depuis le bas de l'écran principal, alors
    /// que l'Accessibilité compte depuis le haut : il faut retourner l'ordonnée
    /// avant de comparer les deux.
    private func isMouseOverDock(_ inventory: DockInspector.Inventory) -> Bool {
        guard let box = inventory.mouseZone, let reference = NSScreen.screens.first
        else { return false }

        let mouse = NSEvent.mouseLocation
        let y = LayoutComputer.flipY(mouse.y, hauteurPrincipale: reference.frame.maxY)
        return box.contains(CGPoint(x: mouse.x, y: y))
    }

    // MARK: - Les deux sources

    /// Une demande lue chez macOS : le processus est connu, le perso aussi.
    private func demande(pid: pid_t, source: DemandesAttention.Source) {
        demandesRecentes[pid] = ProcessInfo.processInfo.systemUptime
        demandesRecues += 1
        sautsOrphelins = 0
        diagnostics.update(macOSMuet: false)
        guard timer != nil else { return }
        guard let client = sortedClients.first(where: { $0.pid == pid }) else {
            Self.journal.notice("macOS : pid \(pid, privacy: .public) demande l'attention, sans perso en jeu (écran de connexion ?)")
            return
        }
        trigger(client, action: action, origine: .macOS)
    }

    /// Un saut conclu au Dock. Quand l'écoute macOS est active, il n'est qu'un témoin : on note
    /// s'il désigne un processus qui vient de demander, ce qui vérifie l'appariement. Des sauts
    /// sans aucune demande de macOS autour, plusieurs fois d'affilée : macOS s'est tu, le Dock
    /// reprend la main (et le Diagnostic le dit).
    private func sautAuDock(rang: Int, pid: pid_t?, client: DofusClient?) {
        let maintenant = ProcessInfo.processInfo.systemUptime
        let pidTexte = pid.map(String.init) ?? "?"
        if demandes.actif {
            let recente: (pid_t) -> Bool = { self.demandesRecentes[$0].map { maintenant - $0 < 3 } ?? false }
            let pourCePid = pid.map(recente) ?? false
            let autres = demandesRecentes.keys.filter { $0 != pid && recente($0) }
            if pourCePid {
                sautsOrphelins = 0
                Self.journal.notice("Dock (témoin) : saut au rang \(rang, privacy: .public) → pid \(pidTexte, privacy: .public), d'accord avec macOS")
                return
            }
            if let autre = autres.first {
                sautsOrphelins = 0
                diagnostics.update(decalageDock: true)
                Self.journal.notice("Dock (témoin) : saut au rang \(rang, privacy: .public) → pid \(pidTexte, privacy: .public) ; macOS : pid \(autre, privacy: .public) — DÉCALÉ")
                return
            }
            sautsOrphelins += 1
            let muet = sautsOrphelins >= 3 || (demandesRecues == 0 && sautsOrphelins >= 2)
            guard muet else {
                Self.journal.notice("Dock (témoin) : saut au rang \(rang, privacy: .public) → pid \(pidTexte, privacy: .public), sans demande macOS (\(self.sautsOrphelins, privacy: .public) d'affilée)")
                return
            }
            diagnostics.update(macOSMuet: true)
            Self.journal.notice("macOS ne signale plus les demandes : le Dock reprend la main")
        }
        guard let client else {
            Self.journal.notice("Dock : saut au rang \(rang, privacy: .public) → pid \(pidTexte, privacy: .public), sans perso")
            return
        }
        Self.journal.notice("Dock : saut au rang \(rang, privacy: .public) → pid \(pidTexte, privacy: .public)")
        trigger(client, action: action, origine: .dock)
    }

    /// L'heure de démarrage de chaque client, lue une fois par processus au noyau
    /// (`proc_pidinfo`) : `NSRunningApplication.launchDate` est vide pour les clients lancés par
    /// le launcher Ankama, qui ne passent pas par LaunchServices.
    private func retenirLancements(_ pids: Set<pid_t>) {
        if lancements.keys.contains(where: { !pids.contains($0) }) {
            lancements = lancements.filter { pids.contains($0.key) }
        }
        if demandesRecentes.keys.contains(where: { !pids.contains($0) }) {
            demandesRecentes = demandesRecentes.filter { pids.contains($0.key) }
        }
        for pid in pids where lancements[pid] == nil {
            var info = proc_bsdinfo()
            let taille = Int32(MemoryLayout<proc_bsdinfo>.size)
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, taille) == taille else { continue }
            lancements[pid] = Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1_000_000
        }
    }

    private func trigger(_ client: DofusClient, action: AttentionAction, origine: Origine) {
        let pid = client.pid
        let garde = origine == .macOS ? gardeMacOS : cooldown
        if let last = lastTrigger[pid], Date().timeIntervalSince(last) < garde {
            Self.journal.notice("\(origine.rawValue, privacy: .public) : pid \(pid, privacy: .public) ignoré (délai de garde)")
            return
        }

        // Inutile de signaler le perso qu'on est déjà en train de regarder. Une demande lue chez
        // macOS, elle, fait foi : AppKit n'en émet jamais pour l'app au premier plan — si Synfus
        // croit ce perso devant, c'est son état qui est en retard.
        if origine == .dock, WindowManager.shared.isFrontmost(client) {
            Self.journal.notice("dock : pid \(pid, privacy: .public) jugé déjà devant, ignoré")
            return
        }
        // Pour une demande de macOS, l'état réel du processus : l'utilisateur a pu l'activer
        // lui-même entre la demande et son traitement.
        if origine == .macOS, NSRunningApplication(processIdentifier: pid)?.isActive == true {
            Self.journal.notice("macOS : pid \(pid, privacy: .public) déjà actif, ignoré")
            return
        }
        // Le délai de garde ne part que d'une décision prise : un saut écarté ne masque plus le
        // vrai tour qui suit.
        lastTrigger[pid] = Date()
        Self.journal.notice("\(origine.rawValue, privacy: .public) : pid \(pid, privacy: .public) → \(action.rawValue, privacy: .public)")

        switch action {
        case .ignore:
            break
        case .highlight:
            alerting.insert(client.slotKey)
        case .focus:
            alerting.insert(client.slotKey)
            UsageStore.shared.compter(.basculeAttention)
            WindowManager.shared.focus(client)
        }
    }
}
