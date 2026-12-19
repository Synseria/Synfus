import AppKit
import Combine
import SwiftUI
import SynseriaDesign

@MainActor
final class SettingsWindowController: NSObject {
    static let shared = SettingsWindowController()
    private var window: NSWindow?

    private override init() { super.init() }

    /// Le premier lancement et tant que l'accessibilité manque : les autorisations sont le premier bloc de Général.
    nonisolated static func ouvreAuLancement(premierLancement: Bool, accessibiliteAccordee: Bool) -> Bool {
        premierLancement || !accessibiliteAccordee
    }

    /// Sur cette section, dans son onglet.
    func show(section: SectionReglages) {
        OngletReglages.shared.aller(a: section)
        show()
    }

    /// Sur cet onglet, s'il est donné.
    func show(onglet: OngletSynfus? = nil) {
        UsageStore.shared.compter(.reglages)
        if let onglet { OngletReglages.shared.onglet = onglet }
        if window == nil {
            let window = Self.batir(SettingsView())
            // La taille commune, bornée à la place utile de l'écran (sans le Dock ni la barre des menus).
            if let utile = ecran?.visibleFrame {
                window.setContentSize(FenetreDeReglages.taille(de: window, dans: utile))
            }
            self.window = window
            NotificationCenter.default.addObserver(self, selector: #selector(windowWillClose),
                                                   name: NSWindow.willCloseNotification, object: window)
            // Le verre prend la teinte du thème : à reposer quand il change.
            themeSuivi = Preferences.shared.$themeDeLApp.dropFirst().sink { [weak window] _ in
                MainActor.assumeIsolated {
                    DispatchQueue.main.async { window.map(Self.poserLeVerre) }
                }
            }
        }
        guard let window else { return }

        // À chaque (ré)ouverture, la fenêtre se place sous la barre flottante : c'est de là qu'on
        // l'invoque. Ouverte, on ne la déplace pas. Sa taille est la même pour tous les onglets.
        if !window.isVisible {
            window.layoutIfNeeded()
            position(window)
        }

        // L'app tourne en accessory : sans activation explicite, la fenêtre
        // s'ouvrirait derrière le jeu.
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private var themeSuivi: AnyCancellable?

    /// La fenêtre autour de `contenu`, l'unique façon de la bâtir : les captures jugent celle que
    /// l'utilisateur voit. La fenêtre commune (`FenetreDeReglages`), le volet suit sa taille, jamais
    /// l'inverse ; son verre unique dessous.
    static func batir(_ contenu: some View) -> NSWindow {
        let hote = NSHostingController(rootView: contenu.racineSynfus())
        hote.sizingOptions = []
        let window = FenetreDeReglages.batir(hote, titre: SettingsView.libelles.reglages)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isReleasedWhenClosed = false
        poserLeVerre(window)
        return window
    }

    private static func poserLeVerre(_ window: NSWindow) {
        VerreDeLaFenetre.poser(dans: window, teinte: ThemeCourant.teinteDuVerre)
    }

    /// L'écran de la barre flottante, sinon le principal.
    private var ecran: NSScreen? {
        FloatingBarController.shared.visibleBarFrame.flatMap { barre in NSScreen.screens.first { $0.frame.intersects(barre) } }
            ?? NSScreen.main
    }

    /// La sonde d'attention se démarre à la main depuis l'onglet Diagnostic et
    /// n'a pas d'autre point d'arrêt : sans celui-ci, fermer les réglages sans
    /// l'éteindre la laisserait tourner à 4 Hz — Dock interrogé, journal
    /// grossissant — indéfiniment en arrière-plan. Une vue de carte agrandie
    /// ne survit pas non plus à la fenêtre de sa vignette.
    @objc private func windowWillClose() {
        if AttentionProbe.shared.running { AttentionProbe.shared.stop() }
        ApercuCarte.shared.cacher()
    }

    /// Au milieu de l'écran, sous la barre flottante, bornée à l'écran.
    ///
    /// Le centrage horizontal se fait sur l'écran et non sur la barre : celle-ci
    /// se déplace à la main, la fenêtre de réglages n'a pas à la suivre de biais.
    /// Et sur `frame` plutôt que `visibleFrame`, comme le fait la barre — un Dock
    /// posé sur un côté décalerait sinon les deux ensemble.
    private func position(_ window: NSWindow) {
        let bar = FloatingBarController.shared.visibleBarFrame
        let screen = bar.flatMap { rect in NSScreen.screens.first { $0.frame.intersects(rect) } }
            ?? NSScreen.main
        guard let screen else { return }

        let size = window.frame.size
        let visible = screen.visibleFrame

        var origin = CGPoint(
            x: (screen.frame.midX - size.width / 2).rounded(),
            // Sous la barre quand elle est là ; à mi-hauteur sinon.
            y: ((bar.map { $0.minY - Self.gap } ?? visible.midY + size.height / 2) - size.height)
                .rounded()
        )
        origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
        origin.y = min(max(origin.y, visible.minY + 8), visible.maxY - size.height - 8)

        window.setFrameOrigin(origin)
    }

    /// Écart entre la barre et le haut de la fenêtre de réglages.
    private static let gap: CGFloat = 12
}
