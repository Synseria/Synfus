import AppKit
import CoreGraphics
import ScreenCaptureKit

/// Vignettes des fenêtres de jeu.
///
/// La capture passe par ScreenCaptureKit, seule voie encore prise en charge :
/// `CGWindowListCreateImage` est déprécié depuis macOS 14. Il n'existe aucune API
/// publique pour passer d'un `AXUIElement` à une fenêtre capturable, d'où
/// l'appariement par `(pid, titre)` — les deux seules données que Synfus tient
/// déjà de chaque client.
///
/// C'est une **seconde autorisation** à accorder, distincte de l'Accessibilité :
/// l'aperçu est donc désactivé tant que l'utilisateur ne l'a pas demandé.
@MainActor
final class WindowPreviewService: ObservableObject {
    static let shared = WindowPreviewService()

    /// Dernière vignette connue de chaque client, par `slotKey`.
    @Published private(set) var previews: [String: NSImage] = [:]
    /// Autorisation « Enregistrement de l'écran ».
    @Published private(set) var authorized = CGPreflightScreenCaptureAccess()

    #if DEBUG
    /** Captures de la doc : les panneaux se dessinent comme autorisés **/
    func autoriserPourCaptures() { authorized = true }
    #endif
    /// Persos pour lesquels aucune fenêtre capturable n'a été retrouvée, exposé
    /// dans l'onglet Diagnostic : l'appariement par titre est une hypothèse.
    @Published private(set) var unmatched: Set<String> = []
    /// Pourquoi la dernière capture à la demande a échoué — le Diagnostic le
    /// montre, sinon « ça ne marche pas » n'a pas de cause.
    @Published private(set) var lastCaptureError: String?

    /// Captures en cours, pour ne pas en empiler quand le rafraîchissement est
    /// plus rapide que ScreenCaptureKit.
    private var inFlight: Set<String> = []

    /// Le moteur de capture, seul détenteur de l'inventaire ScreenCaptureKit.
    private let engine = PreviewCaptureEngine()

    private init() {}

    // MARK: - Capture

    /// Rafraîchit toutes les vignettes demandées **en un seul inventaire** — et
    /// le plus souvent sans inventaire du tout, cf. `PreviewCaptureEngine`.
    ///
    /// C'est le point important : `SCShareableContent` fait le tour de toutes les
    /// fenêtres du système, et la grille d'aperçu se rafraîchit chaque seconde.
    /// Un inventaire par perso reviendrait à en faire cinq par seconde pour cinq
    /// clients, alors qu'un seul les sert tous.
    ///
    /// L'autorisation n'est **jamais demandée** ici : sans elle, rien ne part.
    /// Le survol d'une pastille compte dessus pour préchauffer la capture.
    func refresh(_ clients: [DofusClient]) {
        guard authorized else { return }
        let requests = clients
            .filter { !inFlight.contains($0.slotKey) }
            .map { PreviewRequest(key: $0.slotKey, pid: $0.pid, title: $0.rawTitle,
                                  maxWidth: PreviewCaptureEngine.thumbnailWidth, region: nil) }
        guard !requests.isEmpty else { return }

        for request in requests { inFlight.insert(request.key) }

        Task {
            let captured = await engine.capture(requests)
            for request in requests {
                inFlight.remove(request.key)
                if let image = captured[request.key] {
                    previews[request.key] = NSImage(cgImage: image, size: .zero)
                    if unmatched.contains(request.key) { unmatched.remove(request.key) }
                } else {
                    unmatched.insert(request.key)
                }
            }
        }
    }

    func refresh(_ client: DofusClient) {
        refresh([client])
    }

    /// Une capture à la demande, hors vignettes — pour qui la traite hors du
    /// main actor, comme la lecture de l'écran : une `CGImage` est immuable et
    /// `Sendable`, rien ne la réencode en chemin. `region` limite
    /// la capture à une zone de la fenêtre, en fractions de sa largeur et de sa
    /// hauteur, origine en haut à gauche.
    ///
    /// `maxWidth` borne la largeur en pixels (`nil` : résolution native).
    /// `inventaireGarde` : se contenter de l'inventaire ScreenCaptureKit en
    /// mémoire s'il y trouve la fenêtre (`cible`) — une lecture répétée
    /// chaque seconde n'a pas à refaire le tour de toutes les fenêtres du
    /// système, qui coûte bien plus que la capture.
    /// `contenu` : la région se lit dans le **contenu** de la fenêtre, sans sa
    /// barre de titre (cf. `ZoneEcran`) ; `normaliser` ramène alors le contenu
    /// à `ZoneEcran.hauteurReference` pixels, et `maxWidth` est ignoré.
    func captureImage(_ client: DofusClient, region: CGRect?, maxWidth: Int?,
                      inventaireGarde: Bool, contenu: CaptureContenu? = nil) async -> CGImage? {
        guard authorized else { lastCaptureError = "enregistrement de l'écran non autorisé"; return nil }
        let request = PreviewRequest(key: client.slotKey, pid: client.pid, title: client.rawTitle,
                                     maxWidth: maxWidth, region: region, contenu: contenu)
        switch await engine.captureOne(request, inventaireGarde: inventaireGarde) {
        case .success(let image):
            if lastCaptureError != nil { lastCaptureError = nil }
            return image
        case .failure(let failure):
            lastCaptureError = failure.description
            return nil
        }
    }

    /// Oublie les vignettes des persos qui ne sont plus connectés.
    func prune(keeping clients: [DofusClient]) {
        let alive = Set(clients.map(\.slotKey))
        previews = previews.filter { alive.contains($0.key) }
        unmatched = unmatched.intersection(alive)
    }

    // MARK: - Appariement

    /// Ce qu'il faut savoir d'une fenêtre pour la reconnaître. Réduit à des types
    /// simples, l'appariement se teste sans écran ni autorisation.
    struct Candidate: Sendable, Equatable {
        let pid: pid_t
        let title: String?
        /// Taille de la fenêtre. Sert à écarter les fenêtres de service, pas à
        /// choisir entre deux persos. La valeur par défaut est celle d'une
        /// fenêtre de jeu : un test qui ne parle pas de taille n'en parle pas.
        var size: CGSize = CGSize(width: 1280, height: 720)
        /// À l'écran (sur un espace visible) ou non. Un client garde parfois
        /// une fenêtre de jeu fantôme hors écran, du même titre que la vraie.
        var onScreen = true
        /// L'identifiant du serveur de fenêtres, ce qui permet de la retrouver
        /// sans refaire l'inventaire.
        var windowID: CGWindowID = 0

        /// Un client de jeu occupe forcément une bonne part de l'écran. Le seuil
        /// est celui d'`AccessibilityReader.isGameWindow`, pour que les deux côtés
        /// de Synfus s'accordent sur ce qu'est une fenêtre de jeu.
        var isGameSized: Bool { AccessibilityReader.isGameWindow(subrole: nil, size: size) }
    }

    /// Retrouve la fenêtre d'un client parmi celles que le système expose.
    ///
    /// Le titre départage plusieurs persos d'un même processus. Il peut avoir
    /// changé entre l'inventaire et la capture (reconnexion, changement de
    /// perso) : dans ce cas, un processus qui n'a qu'une fenêtre ne laisse aucune
    /// place au doute.
    ///
    /// Encore faut-il savoir les compter. ScreenCaptureKit expose *toutes* les
    /// fenêtres d'un processus, y compris celles que le jeu n'affiche pas comme
    /// telles — info-bulles, panneaux hors écran. Les compter faisait passer un
    /// client parfaitement ordinaire pour ambigu, et son aperçu restait vide.
    /// Elles sont donc écartées sur la taille, exactement comme le fait
    /// l'inventaire des fenêtres AX. Deux vrais persos dans un même processus
    /// restent, eux, un cas où l'on renonce : mieux vaut aucun aperçu que celui
    /// du mauvais perso.
    ///
    /// Entre les deux, le **nom du perso** : le titre change de version ou de
    /// suffixe au fil d'une session, mais son premier segment reste le perso.
    /// Un client dont la fenêtre principale est doublée d'une seconde de
    /// taille de jeu (mesuré : le jeu en garde parfois une hors écran) était
    /// « ambigu » et son aperçu restait vide, alors que le nom tranchait.
    nonisolated static func match(pid: pid_t, title: String, among candidates: [Candidate]) -> Int? {
        let exact = candidates.indices.filter { candidates[$0].pid == pid && candidates[$0].title == title }
        if exact.count == 1 { return exact[0] }
        if exact.count > 1 {
            let visible = exact.filter { candidates[$0].onScreen }
            return visible.count == 1 ? visible[0] : exact[0]
        }
        let sameProcess = candidates.indices.filter {
            candidates[$0].pid == pid && candidates[$0].isGameSized
        }
        if sameProcess.count == 1 { return sameProcess[0] }
        let name = WindowTitle.characterName(fromTitle: title)
        var byName = sameProcess
        if !name.isEmpty {
            byName = sameProcess.filter { WindowTitle.characterName(fromTitle: candidates[$0].title ?? "") == name }
            if byName.count == 1 { return byName[0] }
        }
        // Même nom, plusieurs fenêtres : celle qui est à l'écran. Mesuré : une
        // fenêtre de jeu peut survivre hors écran dans le processus, du même
        // titre — la capture visait l'une ou l'autre, d'où un aperçu tantôt
        // bon, tantôt cassé, réparé en fermant la fenêtre.
        let visible = byName.filter { candidates[$0].onScreen }
        return visible.count == 1 ? visible[0] : nil
    }

    /// La fenêtre d'un perso dans un inventaire, et sa taille **actuelle**.
    ///
    /// L'inventaire ne se refait pas sur son âge : ce qu'il dit d'une fenêtre
    /// qui y figure ne vieillit que par sa taille, que le serveur de fenêtres
    /// rend par identifiant (`tailleActuelle`, `nil` si elle n'existe plus).
    /// `nil` — perso absent de l'inventaire (client lancé depuis, titre changé
    /// d'une fenêtre jumelle), fenêtre fermée — : l'inventaire est à refaire.
    nonisolated static func cible(pid: pid_t, title: String, among candidates: [Candidate],
                                  tailleActuelle: (CGWindowID) -> CGSize?) -> (index: Int, taille: CGSize)? {
        guard let index = match(pid: pid, title: title, among: candidates),
              let taille = tailleActuelle(candidates[index].windowID)
        else { return nil }
        return (index, taille)
    }

    // MARK: - Autorisation

    /// Demande l'autorisation d'enregistrement de l'écran, puis ouvre le panneau
    /// des Réglages Système : macOS n'affiche son invite qu'une fois, et n'y
    /// revient jamais de lui-même après un refus.
    func requestAuthorization() {
        CGRequestScreenCaptureAccess()
        authorized = CGPreflightScreenCaptureAccess()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Relit l'autorisation — elle peut avoir été accordée dans les Réglages
    /// pendant que l'app tournait.
    func refreshAuthorization() {
        let granted = CGPreflightScreenCaptureAccess()
        if granted != authorized { authorized = granted }
    }
}

// MARK: - Moteur de capture

/// Ce qu'une capture a besoin de savoir d'un client. Types simples uniquement :
/// c'est ce qui entre dans le moteur, et rien d'autre.
private struct PreviewRequest: Sendable {
    let key: String
    let pid: pid_t
    let title: String
    /// Largeur maximale de l'image ; `nil` pour la résolution native.
    let maxWidth: Int?
    /// Zone de la fenêtre à capturer, en fractions (0…1) de sa largeur et de
    /// sa hauteur, origine en haut à gauche ; `nil` pour la fenêtre entière.
    let region: CGRect?
    /// Région prise dans le contenu, et non dans la fenêtre entière.
    var contenu: CaptureContenu? = nil
}

/// Ce que la lecture de l'écran dit de la fenêtre pour y placer ses zones :
/// plein écran ou non (la barre de titre), et s'il faut ramener le contenu à
/// la hauteur de référence.
struct CaptureContenu: Sendable {
    let pleinEcran: Bool
    let normaliser: Bool
}

/// Ce qui a empêché une capture — pour le dire plutôt que rendre `nil`.
enum CaptureFailure: Error, CustomStringConvertible, Sendable {
    case inventory(String)
    case notFound(sameProcess: Int, gameSized: Int)
    case screenshot(String)

    var description: String {
        switch self {
        case .inventory(let e): return "inventaire ScreenCaptureKit impossible — \(e)"
        case .notFound(let same, let sized):
            return "fenêtre introuvable côté ScreenCaptureKit (\(same) fenêtre(s) du processus, \(sized) de taille de jeu — titre changé ? deux persos dans le même client ?)"
        case .screenshot(let e): return "capture refusée — \(e)"
        }
    }
}

/// Inventaire ScreenCaptureKit et captures, hors du main actor.
///
/// Il n'en entre que des requêtes et il n'en sort que des `CGImage`, immuables
/// et `Sendable` ; `SCWindow` et `SCShareableContent` ne franchissent jamais
/// sa frontière.
///
/// Ce qu'il apporte, c'est la **mémoire de l'inventaire**. `SCShareableContent`
/// fait le tour de toutes les fenêtres du système et coûte bien plus que la
/// capture elle-même ; l'aperçu et la lecture de l'écran capturent chaque
/// seconde. Les fenêtres de jeu ne naissent pas toutes les secondes :
/// l'inventaire est gardé tant qu'il trouve la fenêtre demandée et que le
/// serveur de fenêtres la connaît encore (`WindowPreviewService.cible`), et
/// refait sinon — un client qui vient de se connecter, une fenêtre fermée, une
/// capture refusée.
private actor PreviewCaptureEngine {
    private var content: SCShareableContent?

    /// Largeur maximale d'une vignette. Capturer en pleine résolution pour
    /// afficher 240 points coûterait cher sans rien apporter.
    static let thumbnailWidth = 480

    /// Rend les images des persos retrouvés, par clé. Un perso absent du
    /// résultat n'a pas de fenêtre capturable — l'appariement est une hypothèse.
    func capture(_ requests: [PreviewRequest]) async -> [String: CGImage] {
        var captured: [String: CGImage] = [:]
        var pending = requests

        // Premier passage sur l'inventaire en mémoire.
        if let content {
            captured = await shots(pending, in: content)
            pending = pending.filter { captured[$0.key] == nil }
        }
        guard !pending.isEmpty else { return captured }

        // Pas d'inventaire, ou un perso sans fenêtre dedans : on refait le
        // tour, une fois, pour les seuls persos qui restent.
        //
        // `onScreenWindowsOnly: false` est indispensable : un client sur un
        // autre bureau, ou en plein écran ailleurs, n'est pas « à l'écran ».
        guard let fresh = try? await SCShareableContent.excludingDesktopWindows(
            false, onScreenWindowsOnly: false
        ) else { return captured }
        content = fresh

        captured.merge(await shots(pending, in: fresh)) { _, new in new }
        return captured
    }

    /// Une capture, avec sa raison d'échec. L'inventaire est refait — c'est
    /// une demande explicite, la fraîcheur prime — sauf si `inventaireGarde`
    /// autorise celui en mémoire, s'il y trouve la fenêtre.
    func captureOne(_ request: PreviewRequest, inventaireGarde: Bool = false) async -> Result<CGImage, CaptureFailure> {
        if inventaireGarde, let content, let cible = Self.cible(request, in: content),
           let image = try? await shotThrowing(of: content.windows[cible.index], taille: cible.taille,
                                               request: request) {
            return .success(image)
        }
        let fresh: SCShareableContent
        do {
            fresh = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        } catch {
            return .failure(.inventory(error.localizedDescription))
        }
        content = fresh
        guard let cible = Self.cible(request, in: fresh) else {
            let same = Self.candidates(fresh).filter { $0.pid == request.pid }
            return .failure(.notFound(sameProcess: same.count, gameSized: same.filter(\.isGameSized).count))
        }
        do {
            return .success(try await shotThrowing(of: fresh.windows[cible.index], taille: cible.taille,
                                                   request: request))
        } catch {
            return .failure(.screenshot(error.localizedDescription))
        }
    }

    /// Les fenêtres de l'inventaire, réduites à ce que l'appariement regarde.
    private static func candidates(_ content: SCShareableContent) -> [WindowPreviewService.Candidate] {
        content.windows.map {
            WindowPreviewService.Candidate(pid: $0.owningApplication?.processID ?? -1,
                                           title: $0.title, size: $0.frame.size, onScreen: $0.isOnScreen,
                                           windowID: $0.windowID)
        }
    }

    private static func cible(_ request: PreviewRequest, in content: SCShareableContent) -> (index: Int, taille: CGSize)? {
        WindowPreviewService.cible(pid: request.pid, title: request.title, among: candidates(content),
                                   tailleActuelle: tailleActuelle)
    }

    /// La taille d'une fenêtre en ce moment, par le serveur de fenêtres —
    /// hors écran comprise, contrairement à `CGWindowListCopyWindowInfo`
    /// limité à une fenêtre ; `nil` si elle n'existe plus. Un dixième de
    /// milliseconde (mesuré), là où l'inventaire fait le tour de tout le système.
    private static func tailleActuelle(_ fenetre: CGWindowID) -> CGSize? {
        var identifiants: [UnsafeRawPointer?] = [UnsafeRawPointer(bitPattern: UInt(fenetre))]
        guard let tableau = CFArrayCreate(nil, &identifiants, 1, nil),
              let infos = CGWindowListCreateDescriptionFromArray(tableau) as? [[String: Any]],
              let bornes = infos.first?[kCGWindowBounds as String] as? NSDictionary,
              let cadre = CGRect(dictionaryRepresentation: bornes)
        else { return nil }
        return cadre.size
    }

    /// Le déroulé est séquentiel à dessein : les captures ne peuvent pas partir
    /// en parallèle sans faire traverser un `SCWindow` — qui n'est pas
    /// `Sendable` — vers une tâche fille. Ce n'est de toute façon pas là qu'est
    /// le coût, l'inventaire l'emporte de loin.
    private func shots(_ requests: [PreviewRequest], in content: SCShareableContent) async -> [String: CGImage] {
        let candidates = Self.candidates(content)

        var captured: [String: CGImage] = [:]
        for request in requests {
            guard let cible = WindowPreviewService.cible(
                pid: request.pid, title: request.title, among: candidates, tailleActuelle: Self.tailleActuelle
            ) else { continue }
            if let image = try? await shotThrowing(of: content.windows[cible.index], taille: cible.taille,
                                                   request: request) {
                captured[request.key] = image
            }
        }
        return captured
    }

    /// `taille` : celle de la fenêtre en ce moment, pas celle de l'inventaire
    /// — une fenêtre agrandie depuis décalerait toutes les zones.
    private func shotThrowing(of window: SCWindow, taille: CGSize, request: PreviewRequest) async throws -> CGImage {
        let geometrie = GeometrieCapture(fenetre: taille, region: request.region, contenu: request.contenu,
                                         maxWidth: request.maxWidth, natif: await GeometrieCapture.natif,
                                         barreTitre: await GeometrieCapture.barreTitre)
        return try await SCScreenshotManager.captureImage(
            contentFilter: SCContentFilter(desktopIndependentWindow: window),
            configuration: geometrie.configuration
        )
    }
}

/// Ce que ScreenCaptureKit capture d'une fenêtre : le rectangle source, en
/// points de la fenêtre, et la taille de l'image en pixels. Pur — le seul
/// endroit où se calcule la géométrie d'une capture, que la découpe d'une
/// capture entière (`ZoneEcran.pixels`) doit retrouver au pixel près.
struct GeometrieCapture: Equatable {
    /// `nil` : la fenêtre entière.
    let source: CGRect?
    let largeur: Int
    let hauteur: Int

    /// La zone demandée d'abord — en points de la fenêtre —, puis l'échelle :
    /// une capture d'une seule zone pèse cent fois moins qu'une fenêtre
    /// entière. La lecture de l'écran ramène le contenu à une hauteur fixe,
    /// les vignettes bornent la largeur ; sinon, résolution native.
    init(fenetre: CGSize, region: CGRect?, contenu: CaptureContenu?, maxWidth: Int?,
         natif: CGFloat, barreTitre: CGFloat) {
        var size = fenetre
        var hauteurContenu = size.height
        var source: CGRect?
        if let region {
            var cadre = CGRect(origin: .zero, size: size)
            if let contenu {
                cadre = ZoneEcran.contenu(fenetre: size, barreTitre: barreTitre, pleinEcran: contenu.pleinEcran)
                hauteurContenu = cadre.height
            }
            let rect = ZoneEcran.source(region, contenu: cadre)
            source = rect
            size = rect.size
        }
        let scale: CGFloat
        if contenu?.normaliser == true {
            scale = ZoneEcran.echelle(hauteurContenu: hauteurContenu, plafond: natif)
        } else if let maxWidth {
            scale = min(1, CGFloat(maxWidth) / max(size.width, 1))
        } else {
            scale = natif
        }
        self.source = source
        largeur = Int((size.width * scale).rounded())
        hauteur = Int((size.height * scale).rounded())
    }

    var configuration: SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        if let source { configuration.sourceRect = source }
        configuration.width = largeur
        configuration.height = hauteur
        configuration.showsCursor = false
        return configuration
    }

    /// Le facteur Retina de l'écran principal — lu sur main, `NSScreen` y vit.
    @MainActor static var natif: CGFloat {
        NSScreen.main?.backingScaleFactor ?? 2
    }

    /// Hauteur d'une barre de titre standard, telle qu'AppKit la dessine sur
    /// ce système — celle du client en fenêtré.
    @MainActor static var barreTitre: CGFloat {
        NSWindow.frameRect(forContentRect: .zero, styleMask: .titled).height
    }
}
