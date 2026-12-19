import AppKit
import SwiftUI
import SynseriaDesign

/// Panneau qui reste au-dessus du jeu sans jamais lui prendre le focus.
private final class BarPanel: NSPanel {
    // Un overlay de jeu ne doit jamais capter le clavier : ce qui est tapé pendant
    // une partie doit toujours arriver à Dofus, même si la barre est sous la souris.
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class FloatingBarController: NSObject {
    static let shared = FloatingBarController()

    private var panel: NSPanel?
    /// Distingue un repositionnement automatique d'un déplacement à la souris :
    /// sans ce drapeau, chaque recentrage se prendrait pour un geste utilisateur
    /// et désactiverait aussitôt le centrage automatique.
    private var repositioning = false

    /// Position issue d'un déplacement à la souris, pas encore écrite dans les
    /// préférences. `didMove` arrive en continu pendant `performDrag`, et
    /// chaque écriture de `barOrigin` sérialise le JSON et réveille toutes les
    /// vues qui observent `Preferences` : l'écriture attend la fin du geste.
    private var pendingOrigin: CGPoint?
    private var originWriter: DispatchWorkItem?
    /// Silence après le dernier mouvement avant d'écrire la position.
    private static let originWriteDelay: TimeInterval = 0.25

    private override init() { super.init() }

    /// Cadre de la barre à l'écran, si elle est affichée — sert à placer la
    /// fenêtre de réglages juste en dessous.
    var visibleBarFrame: NSRect? {
        guard let panel, panel.isVisible else { return nil }
        return panel.frame
    }

    func apply() {
        Preferences.shared.barVisible ? show() : hide()
    }

    func toggle() {
        Preferences.shared.barVisible.toggle()
        apply()
    }

    func show() {
        if panel == nil { build() }
        guard shouldBeVisible else {
            conceal()
            return
        }
        panel?.orderFrontRegardless()
    }

    func hide() {
        conceal()
    }

    /// Retire la barre — et avec elle l'aperçu ancré sous l'une de ses
    /// pastilles : sans la pastille, la vignette flotterait seule à l'écran, et
    /// la barre disparue n'émet plus le `mouseExited` qui l'aurait fermée.
    private func conceal() {
        panel?.orderOut(nil)
        PreviewPanelController.shared.hideAnchored()
        InfobulleFlottante.shared.cacher()
    }

    /// La barre peut être réservée aux moments où Dofus est devant. Synfus
    /// compte comme « devant » : sans ça, ouvrir les réglages ferait disparaître
    /// la barre que l'on est en train de configurer.
    ///
    /// La décision se prend sur l'état déjà tenu par `WindowManager`, et non en
    /// interrogeant `NSWorkspace` : au moment où l'on apprend qu'une application
    /// vient de passer devant, `frontmostApplication` désigne encore la
    /// précédente, et la barre décidait donc avec un tour de retard.
    private var shouldBeVisible: Bool {
        Self.computeVisibility(
            barVisible: Preferences.shared.barVisible,
            onlyWithDofus: Preferences.shared.barOnlyWithDofus,
            frontPID: WindowManager.shared.frontmostPID,
            frontIsDofus: WindowManager.shared.frontmostIsDofus,
            ownPID: ProcessInfo.processInfo.processIdentifier
        )
    }

    static func computeVisibility(
        barVisible: Bool,
        onlyWithDofus: Bool,
        frontPID: pid_t?,
        frontIsDofus: Bool,
        ownPID: pid_t
    ) -> Bool {
        guard barVisible else { return false }
        guard onlyWithDofus else { return true }
        guard let frontPID else { return false }
        return frontPID == ownPID || frontIsDofus
    }

    /// Appelé à chaque changement d'application active, et par le timer de
    /// `WindowManager` en filet — via `WindowManager.visibiliteARevoir`.
    ///
    /// `force` distingue les deux. Une notification — activation, changement
    /// d'espace — réordonne toujours le panneau : c'est ce qui le remonte
    /// au-dessus d'un espace plein écran qui vient de s'activer, où il est
    /// « visible » tout en étant passé dessous. Le filet, lui, ne touche au
    /// panneau que si son état est faux : `orderFrontRegardless` toutes les
    /// 2 s sur une barre déjà devant, c'est un réordonnancement pour rien.
    func updateVisibility(force: Bool = true) {
        guard let panel else { return }
        if shouldBeVisible {
            if force || !panel.isVisible { panel.orderFrontRegardless() }
        } else if force || panel.isVisible {
            conceal()
        }
    }

    private func build() {
        let hosting = NSHostingController(rootView: BarView().racineSynfus())
        hosting.sizingOptions = [.preferredContentSize]

        let panel = BarPanel(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 40),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        panel.contentViewController = hosting
        panel.isFloatingPanel = true
        // `.floating` passe *sous* une app en plein écran : l'espace plein écran
        // héberge sa fenêtre à un niveau propre, et la barre y disparaissait. Le
        // niveau de la barre de menus est celui des overlays qui doivent rester
        // lisibles par-dessus un jeu, sans monter jusqu'aux alertes système.
        panel.level = .statusBar
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        // Sans lui, un panneau d'une app inactive ne reçoit que les entrées/sorties
        // de souris, pas les mouvements : le `pointerStyle` des boutons et le
        // re-posé du curseur à chaque mouvement (`VueACurseur`) resteraient muets,
        // et la main ouverte de la zone de glisser s'afficherait partout.
        panel.acceptsMouseMovedEvents = true
        // Le déplacement est confié à `performDrag(with:)` depuis la vue, ce qui
        // donne un suivi parfaitement fluide sans capter les clics sur les persos.
        panel.isMovableByWindowBackground = false
        panel.animationBehavior = .none
        // Suit l'utilisateur d'un bureau à l'autre et survit au plein écran d'une
        // autre app, sans apparaître dans Mission Control comme une vraie fenêtre.
        // `.stationary` est délibérément absent : il demande de ne pas participer
        // aux transitions d'espace, ce qui brouille le suivi lors d'un passage en
        // plein écran.
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]

        self.panel = panel
        restorePosition()

        NotificationCenter.default.addObserver(
            self, selector: #selector(panelMoved),
            name: NSWindow.didMoveNotification, object: panel
        )
        // La barre change de largeur dès qu'un perso se connecte ou se déconnecte ;
        // il faut la recentrer sur la nouvelle largeur, sinon elle dérive.
        NotificationCenter.default.addObserver(
            self, selector: #selector(panelResized),
            name: NSWindow.didResizeNotification, object: panel
        )
    }

    private func restorePosition() {
        if Preferences.shared.autoCenterBar {
            centerAtTop()
        } else if let origin = Preferences.shared.barOrigin, PanneauxJeu.surUnEcran(origin) {
            reposition(to: origin)
        } else {
            centerAtTop()
        }
    }

    /// Centre la barre sur l'écran et la colle sous la barre de menus.
    ///
    /// Le centrage se fait sur `frame` (l'écran physique) et non sur
    /// `visibleFrame` : c'est ce qui la met d'aplomb sous l'encoche, alors qu'un
    /// Dock placé sur un côté décalerait `visibleFrame` et donc la barre.
    func centerAtTop() {
        guard let panel, let screen = panel.screen ?? NSScreen.main else { return }
        let size = panel.frame.size
        // Sur un espace plein écran la barre de menus est masquée, `visibleFrame`
        // rejoint donc `frame` et la barre se colle au bord haut — là où la barre
        // de menus se déploie au survol et la recouvre. Une marge l'en dégage.
        let menuBarHidden = screen.visibleFrame.maxY >= screen.frame.maxY - 1
        let top = screen.visibleFrame.maxY - (menuBarHidden ? Self.fullScreenTopInset : 0)
        let origin = CGPoint(
            x: (screen.frame.midX - size.width / 2).rounded(),
            y: (top - size.height).rounded()
        )
        reposition(to: origin)
    }

    /// Marge sous le bord haut quand la barre de menus est masquée.
    private static let fullScreenTopInset: CGFloat = 6

    /// Convertit un cadre exprimé dans le repère de la barre — celui de SwiftUI,
    /// origine en haut à gauche — en coordonnées écran, où l'ordonnée monte.
    func screenFrame(fromBarFrame rect: CGRect) -> CGRect? {
        guard let panel, panel.isVisible else { return nil }
        return CGRect(
            x: panel.frame.minX + rect.minX,
            y: panel.frame.maxY - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }

    private func reposition(to origin: CGPoint) {
        repositioning = true
        panel?.setFrameOrigin(origin)
        topEdge = panel?.frame.maxY
        // `didMove` peut arriver au tour de boucle suivant : on ne relâche le
        // drapeau qu'une fois la notification passée.
        DispatchQueue.main.async { self.repositioning = false }
    }

    @objc private func panelMoved() {
        guard !repositioning, let panel else { return }
        // Déplacement à la souris : on cesse de recentrer — une fois, pas à
        // chaque évènement, la réaffectation d'une valeur identique passant
        // quand même par `save()`.
        if Preferences.shared.autoCenterBar { Preferences.shared.autoCenterBar = false }
        topEdge = panel.frame.maxY
        // La position, elle, attend que le geste s'achève.
        pendingOrigin = panel.frame.origin
        originWriter?.cancel()
        let writer = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.flushPendingOrigin() }
        }
        originWriter = writer
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.originWriteDelay, execute: writer)
    }

    /// Écrit tout de suite la position en attente. Appelé par le délai après le
    /// dernier mouvement, et à la fermeture de l'app pour ne rien perdre.
    func flushPendingOrigin() {
        originWriter?.cancel()
        originWriter = nil
        guard let origin = pendingOrigin else { return }
        pendingOrigin = nil
        Preferences.shared.barOrigin = origin
    }

    /// Le bord haut de la barre, tenu à jour à chaque pose. Quand la barre
    /// change de hauteur — la rangée des équipes apparaît pendant un glisser —,
    /// c'est lui qui reste en place : AppKit garde l'origine, en bas à gauche,
    /// et la rangée des pastilles descendrait sous la souris en plein geste.
    private var topEdge: CGFloat?

    @objc private func panelResized() {
        guard let panel else { return }
        if Preferences.shared.autoCenterBar {
            centerAtTop()
        } else if let top = topEdge {
            reposition(to: CGPoint(x: panel.frame.minX, y: (top - panel.frame.height).rounded()))
        }
    }

    /// Remet la barre au centre et réactive le suivi automatique.
    func recenter() {
        // Une position en attente n'a plus de sens : le centrage la remplace.
        originWriter?.cancel()
        originWriter = nil
        pendingOrigin = nil
        Preferences.shared.autoCenterBar = true
        centerAtTop()
    }

    /// Ramène la barre au premier plan après une bascule au clavier, pour que le
    /// changement d'état du bouton soit visible même si Dofus est plein écran.
    func flashAutoFocusState() {
        guard shouldBeVisible else { return }
        panel?.orderFrontRegardless()
    }
}
