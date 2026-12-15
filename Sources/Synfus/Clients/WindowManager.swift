import AppKit
import ApplicationServices
import Combine
import os

@MainActor
final class WindowManager: ObservableObject {
    static let shared = WindowManager()

    /// Persos connectés, déjà triés selon l'ordre de préférence — **tous**.
    /// C'est la liste de l'inventaire, de la fermeture et de l'attention.
    @Published private(set) var clients: [DofusClient] = []

    /// Ce que la barre, les raccourcis, le rangement et l'aperçu voient :
    /// `clients` restreint à l'équipe active, dans le même ordre. Sans équipe,
    /// c'est `clients` tel quel. Recalculé à chaque publication de `clients`
    /// et à chaque changement d'équipe — jamais republié sans avoir changé.
    @Published var effectif: [DofusClient] = []

    /// L'équipe active — un état de session, jamais persisté : Synfus démarre
    /// toujours sur « Tous » (`nil`).
    @Published var equipeActive: Int?
    @Published var frontmostPID: pid_t?
    /// L'app au premier plan est-elle un client Dofus ? Tenu à jour en même temps
    /// que `frontmostPID`, pour que la barre puisse décider de sa visibilité sans
    /// refaire le tour des applications.
    @Published var frontmostIsDofus = false
    @Published private(set) var accessibilityGranted = false

    /// La pastille qui clignote : le perso sur lequel Synfus vient de
    /// basculer, pendant `dureeSignal`. Cf. `SwitchBlink`.
    @Published var basculeSignalee: String?
    /// Chaque signal de bascule : une nouvelle bascule vers la même pastille recrée son contour
    /// (`SwitchBlink`), qui rebat au lieu de rester fixe.
    @Published var generationSignal = 0
    var finSignal: DispatchWorkItem?
    static let dureeSignal: TimeInterval = 1.5

    /// Clients en cours de fermeture. Tant qu'un pid y figure, l'inventaire ne
    /// l'interroge plus — questionner l'Accessibilité d'un mourant, c'est payer
    /// la borne d'une seconde à chaque tour — et sa pastille porte l'indicateur
    /// d'attente. Le pid en sort quand le processus meurt.
    @Published var closingPIDs: Set<pid_t> = []

    /// Processus à qui l'on ne pose plus de question Accessibilité par un
    /// **geste** : ceux qui se ferment, et ceux que le veilleur de gel tient
    /// pour suspects. `focus()` se contente alors d'activer le processus, et
    /// l'arrangeur les écarte. L'inventaire, lui, resonde un suspect à
    /// l'échéance — c'est lui qui peut le blanchir — et applique donc sa
    /// propre liste (voir `refresh`).
    var unreachablePIDs: Set<pid_t> {
        closingPIDs.union(FreezeWatcher.shared.suspects)
    }

    /// Un client sur lequel un geste AX a un sens : ni dormant, ni injoignable.
    func isReachable(_ client: DofusClient) -> Bool {
        !client.dormant && !unreachablePIDs.contains(client.pid)
    }

    /// Réévalue la visibilité de la barre flottante (`force` : réordonner le
    /// panneau même s'il paraît déjà juste). Posé par `AppDelegate` : le modèle
    /// dit **quand**, sans dépendre de la vue ; l'ordre reste celui de la règle
    /// « visibilité décidée avant l'inventaire ».
    var visibiliteARevoir: (_ force: Bool) -> Void = { _ in }

    private var timer: Timer?
    let prefs = Preferences.shared
    private var equipesSubscription: AnyCancellable?

    /// Fin du dernier inventaire, et inventaire différé en attente, avec son
    /// échéance. Cf. `refreshSoon(after:)`.
    private var lastRefresh = Date.distantPast
    private var pendingRefresh: DispatchWorkItem?
    private var pendingDeadline = Date.distantPast

    /// Délai minimal entre deux inventaires déclenchés par notification.
    private static let refreshInterval: TimeInterval = 0.2

    /// Délai minimal entre deux inventaires quand c'est le timer qui parle :
    /// une notification arrivée juste avant lui a déjà fait le travail.
    private static let timerMinimumGap: TimeInterval = 1.0

    /// Délai laissé à une bascule faite par Synfus avant l'inventaire qui la
    /// suit : le temps que la transition d'espace s'achève, plutôt que de
    /// questionner l'Accessibilité au beau milieu.
    private static let selfActivationSettle: TimeInterval = 1.0

    /// Le pid qu'une bascule de Synfus vient d'activer. La notification
    /// d'activation qui en découle n'est pas une nouvelle de l'extérieur : elle
    /// n'a pas besoin d'un inventaire dans les 200 ms.
    var selfActivatedPID: pid_t?
    /// Quand Synfus a basculé pour la dernière fois : un `selfActivatedPID` resté collé (activation
    /// refusée, client mort) ne doit pas retarder les inventaires des désactivations suivantes, et
    /// la barre ne se fie à la cible plutôt qu'à `frontmostApplication` que pendant
    /// `selfActivationSettle`.
    var selfActivatedDepuis = Date.distantPast
    /// Début de la dernière bascule demandée (horloge monotone), pour les mesures du journal.
    var basculeLanceeA: TimeInterval = 0
    /// Le processus visé par la dernière bascule de Synfus.
    var basculeCible: pid_t?
    /// Lisible par `log show --predicate 'subsystem == "fr.synseria.Synfus" AND category == "bascule"'`.
    static let journalBascule = Logger(subsystem: "fr.synseria.Synfus", category: "bascule")
    /// Tous les processus Dofus vivants, persos ou non : un client resté au
    /// login sur un autre bureau n'est pas dans `clients` mais a bien son icône
    /// dans le Dock, et c'est ce compte-là qui périme le cache de structure.
    private(set) var liveDofusPIDs: Set<pid_t> = []

    /// Dernière lecture de CGWindowList pour un pid sans mémoire. Un client
    /// resté au login sur un autre bureau n'a rien à livrer et le resterait à
    /// chaque tour : le tour de toutes les fenêtres du système ne se paie donc
    /// qu'une fois par `crossSpaceInterval` pour un même pid.
    private var crossSpaceChecked: [pid_t: Date] = [:]
    private static let crossSpaceInterval: TimeInterval = 10

    /// Derniers persos vus pour chaque processus. La clé est le pid : il vit
    /// aussi longtemps que le client, alors que la fenêtre, elle, va et vient
    /// au gré des espaces.
    private var rememberedClients: [pid_t: [DofusClient]] = [:]

    /// L'inventaire lui-même, hors main ; sa politique de lancement ; et ceux
    /// qui attendent qu'une génération soit appliquée (`refreshed()`).
    private let engine = ClientInventoryEngine()
    private var scheduling = InventoryScheduling()
    private var waiters: [Int: [CheckedContinuation<Void, Never>]] = [:]

    private init() {}

    #if DEBUG
    /// Des persos fictifs pour les captures de la documentation
    /// (`CapturesTests`) : sans inventaire, la barre ne dirait qu'« aucun perso ».
    func poserPourCaptures(_ clients: [DofusClient]) {
        accessibilityGranted = true
        self.clients = clients
        effectif = clients
        // Comme l'inventaire : un personnage vu entre dans la liste des personnages connus.
        prefs.registerIfNeeded(names: clients.map(\.name))
    }
    #endif

    func start() {
        accessibilityGranted = AXIsProcessTrusted()

        // Borne l'attente de tous les appels AX du processus : un client gelé
        // ne répond jamais, et sans cette borne chaque inventaire resterait
        // suspendu plusieurs secondes sur lui — barre comprise. Les clients
        // simplement occupés tiennent bien en deçà de la seconde.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 1.0)

        // Les versions du client et les homonymes suffixés ont pu s'enregistrer
        // avant que le filtre n'existe : ils encombreraient la liste indéfiniment.
        prefs.purgeOrder(keeping: WindowTitle.isPersistableName)

        // Une composition change : l'effectif suit. La valeur est prise sur
        // l'émission — `@Published` publie **avant** d'affecter,
        // `prefs.equipes` serait encore l'ancienne.
        equipesSubscription = prefs.$equipes
            .dropFirst()
            .sink { [weak self] equipes in
                MainActor.assumeIsolated { self?.republierEffectif(equipes: equipes) }
            }

        let center = NSWorkspace.shared.notificationCenter

        // L'application au premier plan change : la barre doit suivre *tout de
        // suite*. On lit l'app dans la notification plutôt que `frontmostApplication`,
        // qui est encore en retard d'un tour à cet instant précis, et on décide de
        // la visibilité avant de rafraîchir — l'inventaire des fenêtres passe par
        // l'Accessibilité, dont un client occupé met parfois plusieurs centaines de
        // millisecondes à répondre. La barre n'a pas à attendre cela.
        for note in [NSWorkspace.didActivateApplicationNotification,
                     NSWorkspace.didDeactivateApplicationNotification] {
            // swiftlint:disable:next discarded_notification_center_observer - singleton, observé toute la vie de l'app
            center.addObserver(forName: note, object: nil, queue: .main) { [weak self] notification in
                // La notification elle-même ne peut pas franchir la frontière du
                // main actor sous concurrence stricte : on en tire tout de suite
                // les deux valeurs utiles, qui sont, elles, des types simples.
                let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                let pid = app?.processIdentifier
                let bundleID = app?.bundleIdentifier
                let activated = note == NSWorkspace.didActivateApplicationNotification

                MainActor.assumeIsolated {
                    guard let self else { return }
                    let depuisBascule = Int((ProcessInfo.processInfo.systemUptime - self.basculeLanceeA) * 1000)
                    let basculeRecente = Date().timeIntervalSince(self.selfActivatedDepuis) < Self.selfActivationSettle
                    if activated, let pid {
                        self.setFrontmost(pid: pid, bundleID: bundleID)
                        if pid == self.selfActivatedPID {
                            Self.journalBascule.notice("pid \(pid, privacy: .public) : activation confirmée par macOS (+\(depuisBascule, privacy: .public) ms)")
                        }
                    } else if self.selfActivatedPID != nil, basculeRecente {
                        // La désactivation de l'app quittée, arrivée avant l'activation de la
                        // cible d'une bascule de Synfus : `frontmostApplication` désigne encore
                        // l'app quittée, et la relire ramenait la barre sur l'ancien perso
                        // jusqu'à l'activation. La barre reste sur la cible ; l'activation la
                        // confirme, et le timer de 2 s corrige une activation refusée.
                        Self.journalBascule.notice("pid \(pid ?? 0, privacy: .public) désactivé pendant la bascule (+\(depuisBascule, privacy: .public) ms) : barre gardée sur la cible")
                    } else {
                        // Une désactivation ne dit pas qui prend la relève : on le demande à
                        // `frontmostApplication`. Mais elle arrive souvent *après* l'activation
                        // de l'app suivante, et `frontmostApplication` désigne alors encore l'app
                        // qui vient de se désactiver : la croire ramenait la barre sur l'ancien
                        // perso jusqu'à l'inventaire suivant, une seconde plus tard. Une réponse
                        // qui nomme l'app désactivée elle-même est périmée, donc ignorée ; de
                        // même, dans la seconde qui suit une bascule de Synfus arrivée à sa
                        // cible, la barre garde la cible.
                        let devant = NSWorkspace.shared.frontmostApplication
                        let perimee = pid != nil && devant?.processIdentifier == pid
                        let cibleTenue = basculeRecente && self.basculeCible != nil
                            && self.frontmostPID == self.basculeCible
                        if perimee || cibleTenue {
                            Self.journalBascule.notice("pid \(pid ?? 0, privacy: .public) désactivé (+\(depuisBascule, privacy: .public) ms) ; macOS donne devant pid \(devant?.processIdentifier ?? 0, privacy: .public) — \(perimee ? "réponse périmée" : "bascule récente", privacy: .public), barre inchangée")
                        } else {
                            self.setFrontmost(devant)
                        }
                    }
                    self.visibiliteARevoir(true)

                    // Une activation que Synfus a lui-même provoquée n'apprend
                    // rien : la barre est déjà à jour, et l'inventaire peut
                    // attendre la fin de la transition d'espace. La désactivation
                    // qui la précède non plus : sans la même attente, un
                    // inventaire partirait en pleine transition.
                    if activated, let pid, pid == self.selfActivatedPID {
                        self.selfActivatedPID = nil
                        self.refreshSoon(after: Self.selfActivationSettle)
                    } else if !activated, self.selfActivatedPID != nil, basculeRecente {
                        self.refreshSoon(after: Self.selfActivationSettle)
                    } else {
                        self.refreshSoon()
                    }
                }
            }
        }

        for note in [NSWorkspace.didLaunchApplicationNotification,
                     NSWorkspace.didTerminateApplicationNotification] {
            // swiftlint:disable:next discarded_notification_center_observer - singleton, observé toute la vie de l'app
            center.addObserver(forName: note, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.refreshSoon()
                    self?.visibiliteARevoir(true)
                }
            }
        }

        // Passer en plein écran ou changer de bureau ne réactive aucune app : sans
        // cette notification, la barre resterait derrière le nouvel espace.
        // swiftlint:disable:next discarded_notification_center_observer - singleton, observé toute la vie de l'app
        center.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.visibiliteARevoir(true) }
        }

        // Les titres de fenêtres changent sans émettre de notification système
        // (reconnexion, changement de perso), d'où ce rafraîchissement régulier.
        // Il sert aussi de filet : une notification manquée figerait sinon la
        // barre dans un état faux jusqu'au prochain changement d'application.
        //
        // La visibilité est réévaluée à chaque tour ; l'inventaire, lui, est
        // sauté si une notification vient d'en faire un — deux inventaires
        // collés, c'est deux fois le gel pour rien.
        //
        // Sans `force` : le filet ne corrige qu'un état faux, il ne réordonne
        // pas un panneau déjà visible toutes les 2 s. Remonter la barre
        // au-dessus d'un espace fraîchement activé reste l'affaire des
        // notifications, qui gardent le comportement franc.
        timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.visibiliteARevoir(false)
                guard let self,
                      Date().timeIntervalSince(self.lastRefresh) >= Self.timerMinimumGap
                else { return }
                self.refresh()
            }
        }
        // Rien ici n'exige la seconde près : laisser le système regrouper ce
        // réveil avec d'autres épargne des réveils.
        timer?.tolerance = 0.3
        refresh()
    }

    // MARK: - Découverte

    /// Inventaire regroupé, pour les rafales de notifications.
    ///
    /// Passer d'une application à l'autre en émet deux — une désactivation et
    /// une activation —, chacune réclamant un inventaire. Or celui-ci passe par
    /// l'Accessibilité, dont un client occupé met parfois plusieurs centaines de
    /// millisecondes à répondre : en enchaîner deux, c'est doubler ce gel au
    /// moment précis où l'utilisateur bascule. Le second est donc retardé, et
    /// fondu dans le premier s'ils se suivent de près.
    ///
    /// La visibilité de la barre, elle, n'attend pas : elle se décide sur le pid
    /// que porte la notification, sans rien demander à l'Accessibilité.
    ///
    /// `after` impose une attente minimale à partir de maintenant, en plus du
    /// délai entre inventaires. Si un inventaire différé est déjà programmé
    /// plus tôt, il est repoussé : une seule échéance, la plus tardive — c'est
    /// ce qui permet à une bascule faite par Synfus de laisser passer la
    /// transition d'espace avant d'interroger l'Accessibilité.
    func refreshSoon(after delay: TimeInterval = 0) {
        let elapsed = Date().timeIntervalSince(lastRefresh)
        let wait = max(delay, Self.refreshInterval - elapsed)
        guard wait > 0 else {
            refresh()
            return
        }

        let deadline = Date().addingTimeInterval(wait)
        if let pendingRefresh, !pendingRefresh.isCancelled {
            guard deadline > pendingDeadline else { return }
            pendingRefresh.cancel()
        }
        let item = DispatchWorkItem {
            MainActor.assumeIsolated {
                self.pendingRefresh = nil
                self.refresh()
            }
        }
        pendingRefresh = item
        pendingDeadline = deadline
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: item)
    }

    /// Demande un inventaire. Ne bloque jamais : la lecture Accessibilité part
    /// dans `ClientInventoryEngine`, et `apply` publie le résultat à son retour.
    /// Un inventaire déjà en vol absorbe la demande — un tour de plus partira
    /// à sa suite.
    func refresh() {
        guard prepareRefresh() else { return }
        if case .launch(let generation) = scheduling.request() {
            launch(generation)
        }
    }

    /// Demande un inventaire et rend la main quand un inventaire lancé après
    /// cet appel a été appliqué — le geste « range ce qui est là, pas ce qu'on
    /// croyait ». Sans Accessibilité, il n'y a rien à attendre.
    func refreshed() async {
        guard prepareRefresh() else { return }
        if case .launch(let generation) = scheduling.request() {
            launch(generation)
        }
        let target = scheduling.nextToApply
        await withCheckedContinuation { continuation in
            waiters[target, default: []].append(continuation)
        }
    }

    /// Ce qu'un inventaire fait avant de partir : le premier plan et
    /// l'autorisation, lus sur main. Rend `false` sans Accessibilité — il n'y a
    /// alors rien à inventorier, et plus rien à afficher.
    private func prepareRefresh() -> Bool {
        lastRefresh = Date()
        let granted = AXIsProcessTrusted()
        if granted != accessibilityGranted { accessibilityGranted = granted }
        // Juste après une bascule de Synfus, `frontmostApplication` peut encore désigner l'app
        // quittée ; un inventaire qui tombait à ce moment ramenait la barre sur l'ancien perso.
        // Dans la seconde qui suit, seule une réponse qui nomme la cible est reprise.
        let devant = NSWorkspace.shared.frontmostApplication
        let basculeRecente = Date().timeIntervalSince(selfActivatedDepuis) < Self.selfActivationSettle
            && basculeCible != nil && frontmostPID == basculeCible
        if !basculeRecente || devant?.processIdentifier == basculeCible {
            setFrontmost(devant)
        }

        guard granted else {
            if !clients.isEmpty {
                clients = []
                republierEffectif()
                PreviewPanelController.shared.reconcile(with: clients)
            }
            return false
        }
        return true
    }

    /// Compose la requête sur main — avec l'état de cet instant — et l'envoie
    /// à l'acteur. Le `Task` hérite du main actor : seul `engine.inventory`
    /// saute sur l'exécuteur de l'acteur, `apply` revient ici.
    private func launch(_ generation: Int) {
        let freezes = FreezeWatcher.shared
        let pids = DofusProcesses.running().map(\.processIdentifier)

        // Un client en cours de fermeture n'est plus interrogé : sa mémoire le
        // maintient dans la barre, avec l'indicateur, jusqu'à sa mort. Un
        // client déjà pris en défaut n'est réinterrogé qu'à l'échéance de la
        // sonde, mais avec la **même** borne d'une seconde que les autres :
        // une borne plus courte lui ôterait tout moyen de se blanchir, et un
        // client vivant mais lent — chargement, combat chargé — finirait
        // abattu. Entre deux échéances, la mémoire l'affiche atténué.
        let skipped = closingPIDs.union(freezes.suspects.filter { !freezes.shouldProbe($0) })

        // Un client déjà sur un espace inactif au démarrage de Synfus n'a
        // jamais livré son titre à l'Accessibilité. Quand l'enregistrement de
        // l'écran est accordé (celui des aperçus), CGWindowList voit à travers
        // les espaces et lève cette limite ; la lecture n'a lieu que pour les
        // pids sans aucune mémoire, puis la mémoire prend le relais. Un pid qui
        // n'a rien livré — client au login sur un autre bureau — le resterait à
        // chaque tour : on ne le relit qu'à l'échéance.
        let now = Date()
        let candidates = Set(pids).filter { pid in
            guard rememberedClients[pid] == nil else { return false }
            guard let checked = crossSpaceChecked[pid] else { return true }
            return now.timeIntervalSince(checked) >= Self.crossSpaceInterval
        }

        let request = InventoryRequest(generation: generation, pids: pids,
                                       skippedPIDs: skipped, crossSpaceCandidates: candidates)
        Task {
            let result = await engine.inventory(request)
            apply(result)
        }
    }

    /// Le résultat revient sur main : mémoire, veilleur de gel, préférences et
    /// publication se font ici, avec l'état **courant** — pas celui du départ.
    private func apply(_ result: InventoryResult) {
        guard case .apply(let relaunch) = scheduling.completed(generation: result.generation) else { return }
        defer {
            for continuation in waiters.removeValue(forKey: result.generation) ?? [] {
                continuation.resume()
            }
            if let relaunch { launch(relaunch) }
        }
        WindowManagerDiagnostics.shared.lastInventoryDuration = result.duration
        // L'autorisation a pu être retirée pendant le vol : le relevé est vide
        // de sens, `prepareRefresh` a déjà vidé la barre.
        guard accessibilityGranted else { return }

        // Un client dont l'espace plein écran n'est pas actif ne rend plus
        // *aucune* fenêtre à l'Accessibilité : il retire la sienne de l'ordre
        // d'affichage, et `kAXWindows` ne liste que ce qui s'y trouve. Sans
        // mémoire, le perso disparaîtrait de la barre à chaque fois qu'on le
        // quitte — et son icône du Dock, elle, resterait, décalant l'appariement
        // de la détection d'attention.
        let consolidated = ClientMemory.consolidate(
            result, remembered: rememberedClients, crossSpaceChecked: crossSpaceChecked, now: Date()
        )
        rememberedClients = consolidated.remembered
        crossSpaceChecked = consolidated.crossSpaceChecked
        if liveDofusPIDs != result.livePIDs { liveDofusPIDs = result.livePIDs }
        let stillClosing = closingPIDs.intersection(result.livePIDs)
        if stillClosing != closingPIDs { closingPIDs = stillClosing }

        // Un processus vivant, sans fenêtre et muet à l'Accessibilité est un
        // client gelé à la fermeture : le veilleur l'achève, que la fermeture
        // soit passée par Synfus ou par le jeu lui-même. Il est nourri à
        // chaque tour, réglage ou non : les strikes épargnent à l'inventaire
        // la borne pleine, seul le coup de grâce dépend du réglage.
        let names = Dictionary(uniqueKeysWithValues: rememberedClients.compactMap {
            pid, list in list.first.map { (pid, $0.name) }
        })
        // Les fermetures en cours ont déjà leur escalade.
        FreezeWatcher.shared.inspect(silentPIDs: consolidated.silentPIDs.subtracting(closingPIDs),
                                     mutePIDs: result.mutePIDs,
                                     probedPIDs: result.probedPIDs,
                                     names: names,
                                     achever: prefs.killFrozenClients)

        // Seuls les vrais noms de persos entrent dans la liste ; les clients au
        // login et les homonymes suffixés restent dans la barre sans s'y inscrire.
        var found = consolidated.clients
        prefs.registerIfNeeded(names: found.map(\.name).filter(WindowTitle.isPersistableName))

        found = ClientMemory.sorted(found, by: prefs.characterOrder)

        if found != clients {
            clients = found
            republierEffectif()
            // Les vignettes des persos déconnectés n'ont plus de sens, et leur
            // `slotKey` sera repris par un autre client au prochain lancement.
            WindowPreviewService.shared.prune(keeping: found)
            // Et l'aperçu ouvert sur l'un d'eux n'a plus rien à montrer.
            PreviewPanelController.shared.reconcile(with: found)
        }
    }

    /// Retrie les persos déjà connus selon l'ordre de préférence, sans
    /// inventaire. Réordonner dans la barre ou les réglages ne change rien à ce
    /// qui est connecté : refaire le tour de l'Accessibilité à chaque
    /// permutation paierait un inventaire complet pour un tri.
    func resort() {
        let sorted = ClientMemory.sorted(clients, by: prefs.characterOrder)
        if sorted != clients {
            clients = sorted
            republierEffectif()
        }
    }

    /// Ouvre le panneau Accessibilité, en demandant d'abord à macOS d'afficher
    /// sa propre invite si l'app n'a jamais été autorisée.
    func requestAccessibility() {
        // `kAXTrustedCheckOptionPrompt` est déclaré `extern CFStringRef` côté C,
        // donc vu comme une variable globale mutable que la concurrence stricte
        // refuse de lire. Sa valeur est une constante d'API : on la cite.
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        AXIsProcessTrustedWithOptions(options)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// Ce que le Diagnostic seul regarde de l'inventaire — sur le modèle
/// d'`AttentionDiagnostics`/`DiagnosticLecture` : tenir `lastInventoryDuration`
/// sur `WindowManager` republiait cette valeur, à chaque inventaire, vers tout
/// ce qui observe `WindowManager` comme `ObservableObject` — la barre flottante
/// en premier —, pour un chiffre que seul l'onglet Diagnostic affiche.
@MainActor
final class WindowManagerDiagnostics: ObservableObject {
    static let shared = WindowManagerDiagnostics()

    /// Durée du dernier inventaire, côté acteur — c'est là qu'un client gelé
    /// coûte sa seconde, et le Diagnostic la montre pour qu'on le voie.
    @Published var lastInventoryDuration: TimeInterval = 0

    private init() {}
}
