import AppKit
import ApplicationServices
import Security

/// Poignée d'un élément Accessibilité, faite pour traverser les frontières
/// d'isolation.
///
/// Hypothèse documentée : un `AXUIElementRef` est un jeton immuable — pid,
/// identifiant distant — et le client HIServices est sûr d'un fil à l'autre,
/// chaque appel étant un message Mach indépendant. Rien n'est partagé côté
/// Synfus, seule la valeur circule ; d'où le `@unchecked Sendable`.
struct AXHandle: @unchecked Sendable, Hashable {
    let element: AXUIElement

    init(_ element: AXUIElement) { self.element = element }

    /// L'élément d'une application, par pid. Aucun IPC : c'est une adresse.
    static func application(_ pid: pid_t) -> AXHandle {
        AXHandle(AXUIElementCreateApplication(pid))
    }
}

/// L'unique foyer des lectures et écritures Accessibilité du projet.
///
/// Ni `@MainActor` ni état : tout est appelable du main comme de l'acteur
/// d'inventaire. Chaque fonction est un IPC synchrone vers le processus
/// propriétaire de l'élément, borné par `AXUIElementSetMessagingTimeout` sur
/// l'élément système — une borne **par processus**, posée dans
/// `WindowManager.start()`, qui vaut donc pour tous les fils.
enum AccessibilityReader {

    // MARK: - Lectures brutes

    static func value(_ element: AXHandle, _ attribute: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element.element, attribute as CFString, &result) == .success
        else { return nil }
        return result
    }

    static func stringAttribute(_ element: AXHandle, _ attribute: String) -> String? {
        value(element, attribute) as? String
    }

    static func boolAttribute(_ element: AXHandle, _ attribute: String) -> Bool? {
        value(element, attribute) as? Bool
    }

    static func pointAttribute(_ element: AXHandle, _ attribute: String) -> CGPoint? {
        guard let raw = value(element, attribute) else { return nil }
        return point(raw)
    }

    static func sizeAttribute(_ element: AXHandle, _ attribute: String) -> CGSize? {
        guard let raw = value(element, attribute) else { return nil }
        return size(raw)
    }

    static func children(_ element: AXHandle) -> [AXHandle] {
        guard let list = value(element, kAXChildrenAttribute) as? [AXUIElement] else { return [] }
        return list.map(AXHandle.init)
    }

    /// Tous les noms d'attributs que l'élément expose — le mode exploration.
    static func attributeNames(_ element: AXHandle) -> [String] {
        var names: CFArray?
        AXUIElementCopyAttributeNames(element.element, &names)
        return names as? [String] ?? []
    }

    // MARK: - Fenêtres d'une application

    /// Réponse à `kAXWindows`. La distinction muet / autre échec est celle du
    /// veilleur de gel : un client gelé laisse expirer la borne
    /// (`.cannotComplete`), un client sain sans fenêtre rend une liste vide.
    enum WindowsAnswer {
        case windows([AXHandle])
        case mute
        case failed(AXError)
    }

    static func windows(of app: AXHandle) -> WindowsAnswer {
        var raw: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(app.element, kAXWindowsAttribute as CFString, &raw)
        if error == .cannotComplete { return .mute }
        guard error == .success else { return .failed(error) }
        guard let list = raw as? [AXUIElement] else { return .windows([]) }
        return .windows(list.map(AXHandle.init))
    }

    /// Ce que l'inventaire veut savoir d'une fenêtre, lu en un seul appel.
    struct WindowFacts: Sendable, Equatable {
        var subrole: String?
        var size: CGSize?
        var title: String?
        /// Attribut littéral `"AXFullScreen"` : la fenêtre occupe son propre
        /// espace plein écran, sans barre de titre — ce que la lecture de
        /// l'écran doit savoir pour placer ses zones dans le contenu.
        var fullScreen: Bool?
    }

    /// Sous-rôle, taille, titre et plein écran en **un** IPC — `AXUIElementCopyMultipleAttributeValues`
    /// — là où trois lectures séparées en coûtaient trois par fenêtre et par
    /// tour. Sans `stopOnError`, un attribut absent arrive sous la forme d'un
    /// `AXValue` de type `.axError` à sa place : la fenêtre reste lue pour le
    /// reste, comme avant.
    static func windowFacts(_ window: AXHandle) -> WindowFacts {
        guard let raw = multiple(window, [kAXSubroleAttribute, kAXSizeAttribute, kAXTitleAttribute, "AXFullScreen"])
        else { return windowFactsOneByOne(window) }
        var facts = WindowFacts()
        facts.subrole = raw[0] as? String
        facts.size = size(raw[1])
        facts.title = raw[2] as? String
        facts.fullScreen = raw[3] as? Bool
        return facts
    }

    /// Repli attribut par attribut si la lecture groupée échoue en bloc : un
    /// client qui refuserait cet appel (ou une version d'AX qui le boude)
    /// verrait sinon toutes ses fenêtres prises pour « sans titre », donc
    /// écartées — le perso disparaîtrait de la barre sans explication.
    private static func windowFactsOneByOne(_ window: AXHandle) -> WindowFacts {
        WindowFacts(
            subrole: stringAttribute(window, kAXSubroleAttribute),
            size: sizeAttribute(window, kAXSizeAttribute),
            title: stringAttribute(window, kAXTitleAttribute),
            fullScreen: boolAttribute(window, "AXFullScreen")
        )
    }

    /// Position et taille en un seul IPC — le relevé du Dock, dix fois par
    /// seconde. `nil` dès qu'une des deux valeurs manque : l'élément ne répond
    /// plus comme attendu.
    static func frame(of element: AXHandle) -> CGRect? {
        guard let raw = multiple(element, [kAXPositionAttribute, kAXSizeAttribute]),
              let position = point(raw[0]), let size = size(raw[1])
        else { return nil }
        return CGRect(origin: position, size: size)
    }

    /// Une fenêtre de jeu : sous-rôle standard (ou inconnu), et assez grande.
    /// Écarte les palettes, info-bulles et fenêtres de service, toujours
    /// petites ; une taille illisible ne condamne pas. C'est le **seul** seuil :
    /// l'inventaire, les aperçus, le relevé à travers les espaces et
    /// `--dump-windows` passent tous ici.
    static func isGameWindow(subrole: String?, size: CGSize?) -> Bool {
        if let subrole, subrole != kAXStandardWindowSubrole as String {
            return false
        }
        guard let size else { return true }
        return size.width > 200 && size.height > 200
    }

    // MARK: - Écritures

    @discardableResult
    static func set(_ element: AXHandle, _ attribute: String, _ value: CFTypeRef) -> AXError {
        AXUIElementSetAttributeValue(element.element, attribute as CFString, value)
    }

    @discardableResult
    static func set(_ element: AXHandle, position: CGPoint) -> AXError {
        var point = position
        guard let value = AXValueCreate(.cgPoint, &point) else { return .failure }
        return set(element, kAXPositionAttribute, value)
    }

    @discardableResult
    static func set(_ element: AXHandle, size: CGSize) -> AXError {
        var size = size
        guard let value = AXValueCreate(.cgSize, &size) else { return .failure }
        return set(element, kAXSizeAttribute, value)
    }

    @discardableResult
    static func perform(_ element: AXHandle, action: String) -> AXError {
        AXUIElementPerformAction(element.element, action as CFString)
    }

    /// Repose une fenêtre réduite — départager ses jumelles, la ranger ou y
    /// basculer, c'est vouloir la voir. Sans effet si elle ne l'est pas.
    static func unminimize(_ window: AXHandle) {
        guard boolAttribute(window, kAXMinimizedAttribute) == true else { return }
        set(window, kAXMinimizedAttribute, kCFBooleanFalse)
    }

    // MARK: - Décodage

    /// Plusieurs attributs en un IPC. `nil` si l'appel échoue en bloc ; sinon
    /// une valeur par attribut, éventuellement un `AXValue` d'erreur.
    private static func multiple(_ element: AXHandle, _ attributes: [String]) -> [AnyObject]? {
        var values: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(
            element.element, attributes as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &values
        ) == .success,
            let raw = values as? [AnyObject], raw.count == attributes.count
        else { return nil }
        return raw
    }

    private static func point(_ raw: AnyObject) -> CGPoint? {
        guard CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
        // swiftlint:disable:next force_cast - type CF vérifié juste au-dessus ; `as?` ne s'applique pas aux types CF
        let value = raw as! AXValue
        var point = CGPoint.zero
        guard AXValueGetType(value) == .cgPoint, AXValueGetValue(value, .cgPoint, &point) else { return nil }
        return point
    }

    private static func size(_ raw: AnyObject) -> CGSize? {
        guard CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
        // swiftlint:disable:next force_cast - type CF vérifié juste au-dessus ; `as?` ne s'applique pas aux types CF
        let value = raw as! AXValue
        var size = CGSize.zero
        guard AXValueGetType(value) == .cgSize, AXValueGetValue(value, .cgSize, &size) else { return nil }
        return size
    }
}

/// Les processus Dofus. L'unique endroit qui sait reconnaître un client.
enum DofusProcesses {
    /// On teste le bundle ID en minuscules : l'Info.plist déclare
    /// « com.Ankama.Dofus », mais mieux vaut ne pas dépendre de la casse. Le
    /// launcher (com.ankama.zaap) ne contient pas « dofus », il est donc
    /// naturellement exclu.
    nonisolated static func isDofusBundle(_ bundleID: String?) -> Bool {
        guard let bundle = bundleID?.lowercased() else { return false }
        return bundle.contains("dofus")
    }

    /// Les clients lancés, dans l'ordre de `runningApplications` — c'est cet
    /// ordre qui suffixe les homonymes, il ne doit pas changer d'un tour à l'autre.
    /// Un pid sorti de la liste perd son verdict de bundle (`bundleDofus(_:)`).
    @MainActor static func running() -> [NSRunningApplication] {
        let apps = NSWorkspace.shared.runningApplications
        let vivants = Set(apps.map(\.processIdentifier))
        bundleDofusParPid = bundleDofusParPid.filter { vivants.contains($0.key) }
        return apps.filter { estUnClient($0) }
    }

    /// Un client Dofus : le bundle ID le dit, la signature le prouve. Le
    /// bundle ID n'est qu'une déclaration de l'Info.plist, n'importe quel
    /// processus peut se dire « com.evil.dofus » — et Synfus lit ses titres,
    /// lui envoie des gestes AX, peut le terminer.
    @MainActor static func estUnClient(_ app: NSRunningApplication) -> Bool {
        bundleDofus(app) && SignatureAnkama.verifie(app)
    }

    /// L'heure de démarrage d'un processus, lue au noyau : `NSRunningApplication.launchDate` est
    /// vide pour les clients lancés par le launcher Ankama, qui ne passent pas par LaunchServices.
    /// `nil` pour un processus disparu.
    nonisolated static func demarrage(_ pid: pid_t) -> TimeInterval? {
        var info = proc_bsdinfo()
        let taille = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, taille) == taille else { return nil }
        return Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1_000_000
    }

    /// Même verdict, depuis les deux valeurs qu'une notification laisse passer.
    @MainActor static func estUnClient(pid: pid_t, bundleID: String?) -> Bool {
        guard isDofusBundle(bundleID),
              let app = NSRunningApplication(processIdentifier: pid) else { return false }
        return SignatureAnkama.verifie(app)
    }

    /// Un processus lancé ou terminé : son pid pourra désigner une autre app.
    @MainActor static func oublier(pid: pid_t) {
        bundleDofusParPid[pid] = nil
    }

    @MainActor private static var bundleDofusParPid: [pid_t: Bool] = [:]

    /// `bundleIdentifier` est un aller-retour synchrone avec launchservicesd, pour chacune des
    /// apps lancées à chaque inventaire : le verdict est gardé par pid. Un verdict périmé (pid
    /// réutilisé sans notification) ne fait pas un client : `SignatureAnkama` vérifie derrière,
    /// par pid **et** date de lancement.
    @MainActor private static func bundleDofus(_ app: NSRunningApplication) -> Bool {
        let pid = app.processIdentifier
        if let connu = bundleDofusParPid[pid] { return connu }
        // Sans réponse (processus qui s'achève), rien n'est gardé : la question revient.
        guard let bundle = app.bundleIdentifier else { return false }
        let verdict = isDofusBundle(bundle)
        bundleDofusParPid[pid] = verdict
        return verdict
    }
}

/// Signature « Developer ID Application: Ankama » d'un processus en cours.
///
/// Le client (com.Ankama.Dofus) et le lanceur (com.ankama.zaap) sont signés
/// par l'équipe Ankama `L4YZ8TZY95`, notarisés, en runtime renforcé. On exige
/// un certificat Developer ID d'Apple dont la feuille porte cette équipe : un
/// processus non signé, ad hoc ou signé par un tiers n'est pas un client.
///
/// Le verdict est gardé par processus (pid + heure de démarrage, contre la
/// réutilisation d'un pid) : la vérification touche l'exécutable sur disque,
/// elle ne se refait pas à chaque tour de timer.
@MainActor enum SignatureAnkama {
    nonisolated static let equipe = "L4YZ8TZY95"

    /// `anchor apple generic` + Developer ID (1.2.840.113635.100.6.2.6 sur
    /// l'intermédiaire, …6.1.13 sur la feuille), équipe dans l'OU de la feuille.
    nonisolated static let exigence = """
        anchor apple generic \
        and certificate 1[field.1.2.840.113635.100.6.2.6] exists \
        and certificate leaf[field.1.2.840.113635.100.6.1.13] exists \
        and certificate leaf[subject.OU] = "\(equipe)"
        """

    private struct Cle: Hashable {
        let pid: pid_t
        let demarrage: TimeInterval?
    }

    private static var verdicts: [Cle: Bool] = [:]

    static func verifie(_ app: NSRunningApplication) -> Bool {
        let cle = Cle(pid: app.processIdentifier, demarrage: DofusProcesses.demarrage(app.processIdentifier))
        if let connu = verdicts[cle] { return connu }
        // Les processus terminés quittent la table : elle suit les lancés.
        if verdicts.count > 64 {
            let vivants = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier))
            verdicts = verdicts.filter { vivants.contains($0.key.pid) }
        }
        let verdict = Self.signe(pid: app.processIdentifier)
        verdicts[cle] = verdict
        return verdict
    }

    nonisolated static func signe(pid: pid_t) -> Bool {
        var code: SecCode?
        let attributs = [kSecGuestAttributePid as String: NSNumber(value: pid)] as CFDictionary
        guard SecCodeCopyGuestWithAttributes(nil, attributs, [], &code) == errSecSuccess,
              let code else { return false }
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(exigence as CFString, [], &requirement) == errSecSuccess,
              let requirement else { return false }
        return SecCodeCheckValidity(code, [], requirement) == errSecSuccess
    }
}
