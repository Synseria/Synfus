import AppKit
import SwiftUI
import SynseriaDesign

/// L'infobulle de Synfus, dans sa **propre fenêtre** : un panneau de jeu rogne
/// ce qu'il rend au-delà de ses bords, la barre est en haut de l'écran où
/// l'infobulle système (`.help`) serait rognée elle aussi, et un panneau posé
/// sur le jeu appartient à une app inactive, dont macOS ne montre pas les
/// infobulles. Deux formes : celle de la barre (nom à gauche, raccourci à
/// droite, sous le contrôle) et celle d'un panneau (un texte de quelques
/// lignes, sous le pointeur).
///
/// La fenêtre n'est jamais clé et ignore la souris : elle ne prend ni le clavier
/// au jeu, ni le clic. Elle se montre après un bref survol (le délai est posé par
/// l'appelant, comme l'aperçu) et se cache au départ de la souris.
@MainActor
final class InfobulleFlottante: ObservableObject {
    static let shared = InfobulleFlottante()

    /** Largeur au plus d'un texte de panneau : il passe à la ligne au-delà **/
    static let largeurTexte: CGFloat = 280

    private var fenetre: NSPanel?
    private var hosting: NSHostingController<AnyView>?

    private init() {}

    /// Montre l'infobulle de la barre sous `cadre` (coordonnées écran du contrôle).
    func montrer(nom: String, touche: String?, sous cadre: CGRect) {
        poser(AnyView(InfobulleVue(nom: nom, touche: touche).racineSynfus()),
              x: cadre.midX, y: cadre.minY - 6, centree: true, ecranDe: NSPoint(x: cadre.midX, y: cadre.midY))
    }

    /**
     * Infobulle d'un panneau - Le texte sous le pointeur, décalé pour ne pas le cacher
     */
    func montrer(texte: String, pres point: NSPoint) {
        //Sous le pointeur et à sa droite
        poser(AnyView(InfobulleTexte(texte: texte).racineSynfus()), x: point.x + 12, y: point.y - 20, centree: false, ecranDe: point)
    }

    func cacher() {
        fenetre?.orderOut(nil)
    }

    /**
     * Pose de la fenêtre - Taille au contenu, haut en `y`, dans les limites de l'écran
     */
    private func poser(_ vue: AnyView, x: CGFloat, y: CGFloat, centree: Bool, ecranDe point: NSPoint) {
        //Fenêtre et contenu
        let fenetre = fenetre ?? construire()
        guard let hosting else { return }
        hosting.rootView = vue
        let taille = hosting.view.fittingSize

        //Écran du point, sinon l'infobulle se cache
        guard let ecran = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main else { return cacher() }
        let visible = ecran.visibleFrame

        //Cadre borné à l'écran, haut en `y`
        let gauche = centree ? x - taille.width / 2 : x
        let bornee = min(max(gauche, visible.minX + 4), visible.maxX - taille.width - 4)
        fenetre.setFrame(NSRect(x: bornee, y: max(y - taille.height, visible.minY + 4), width: taille.width, height: taille.height),
                         display: true)
        fenetre.orderFrontRegardless()
    }

    private func construire() -> NSPanel {
        let hosting = NSHostingController(rootView: AnyView(InfobulleVue(nom: nil, touche: nil).racineSynfus()))
        hosting.sizingOptions = [.preferredContentSize]
        let fenetre = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 80, height: 24),
                              styleMask: [.nonactivatingPanel, .borderless],
                              backing: .buffered, defer: false)
        fenetre.contentViewController = hosting
        fenetre.level = .statusBar + 1
        fenetre.backgroundColor = .clear
        fenetre.isOpaque = false
        fenetre.hasShadow = true
        fenetre.ignoresMouseEvents = true
        fenetre.hidesOnDeactivate = false
        fenetre.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        self.hosting = hosting
        self.fenetre = fenetre
        return fenetre
    }
}

extension View {
    /// L'infobulle flottante de la barre **sous** ce contrôle, après un bref
    /// survol (0,5 s) : nom à gauche, raccourci à droite. Le cadre du contrôle
    /// se lit dans le repère de la barre, converti en coordonnées écran.
    func infobulleBarre(nom: String, touche: String?) -> some View {
        modifier(InfobulleSousBarre(nom: nom, touche: touche))
    }

    /**
     * Infobulle d'un contrôle de panneau - Le texte sous le pointeur après un bref survol ; `nil` : aucune
     */
    func infobulleSurvol(_ texte: String?) -> some View {
        modifier(InfobulleSousPointeur(texte: texte))
    }
}

private struct InfobulleSousBarre: ViewModifier {
    let nom: String
    let touche: String?
    @State private var survole = false
    @State private var cadre: CGRect = .zero
    @State private var attente: Task<Void, Never>?

    private static let delai: Duration = .milliseconds(500)

    func body(content: Content) -> some View {
        content
            .background(GeometryReader { geo in
                let cadre = geo.frame(in: .named(BarView.barSpace))
                Color.clear
                    .onAppear { self.cadre = cadre }
                    .onChange(of: cadre) { _, nouveau in self.cadre = nouveau }
            })
            .onHover { dedans in
                survole = dedans
                attente?.cancel()
                if dedans {
                    attente = Task {
                        try? await Task.sleep(for: Self.delai)
                        guard !Task.isCancelled, survole,
                              let ecran = FloatingBarController.shared.screenFrame(fromBarFrame: cadre)
                        else { return }
                        InfobulleFlottante.shared.montrer(nom: nom, touche: touche, sous: ecran)
                    }
                } else {
                    InfobulleFlottante.shared.cacher()
                }
            }
    }
}

/**
 * Infobulle sous le pointeur - Montrée après un bref survol, cachée à la sortie ou à la disparition
 */
private struct InfobulleSousPointeur: ViewModifier {
    let texte: String?
    @State private var survole = false
    @State private var attente: Task<Void, Never>?

    /** Survol avant de montrer : assez pour ne pas clignoter au passage de la souris **/
    private static let delai: Duration = .milliseconds(400)

    func body(content: Content) -> some View {
        content
            .onHover { dedans in
                //Survol noté, attente reprise
                survole = dedans
                attente?.cancel()

                //Sortie : l'infobulle se cache
                guard dedans, let texte else { return InfobulleFlottante.shared.cacher() }

                //Entrée : montrée après le délai, si la souris est restée
                attente = Task {
                    try? await Task.sleep(for: Self.delai)
                    guard !Task.isCancelled, survole else { return }
                    InfobulleFlottante.shared.montrer(texte: texte, pres: NSEvent.mouseLocation)
                }
            }
            .onDisappear {
                //Contrôle retiré sous la souris : rien ne reste en l'air
                attente?.cancel()
                if survole { InfobulleFlottante.shared.cacher() }
            }
    }
}

/// Le dessin de l'infobulle de la barre : la pastille, nom et touche.
private struct InfobulleVue: View {
    let nom: String?
    let touche: String?

    var body: some View {
        HStack(spacing: Jetons.espace3) {
            if let nom { Text(nom).lineLimit(1) }
            if let touche {
                Text(touche)
                    .font(Jetons.typoMicro.font)
                    .foregroundStyle(Color.jeton(\.encre2))
            }
        }
        .font(Jetons.typoMeta.font)
        .foregroundStyle(Color.jeton(\.encre))
        .padding(.horizontal, Jetons.espace2)
        .padding(.vertical, Jetons.espace1)
        .background(Capsule().fill(Color.jeton(\.plaque)))
        .overlay(Capsule().strokeBorder(Color.traitSurVerre, lineWidth: Jetons.epaisseurFilet))
        .fixedSize()
    }
}

/**
 * Dessin de l'infobulle d'un panneau - Quelques lignes sur la plaque, à la ligne au-delà de `largeurTexte`
 */
private struct InfobulleTexte: View {
    let texte: String

    var body: some View {
        Text(texte)
            .font(Jetons.typoMeta.font)
            .foregroundStyle(Color.jeton(\.encre))
            .frame(maxWidth: InfobulleFlottante.largeurTexte, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Jetons.espace2)
            .padding(.vertical, Jetons.espace1)
            .background(RoundedRectangle(cornerRadius: Jetons.rayon1).fill(Color.jeton(\.plaque)))
            .overlay(RoundedRectangle(cornerRadius: Jetons.rayon1).strokeBorder(Color.traitSurVerre, lineWidth: Jetons.epaisseurFilet))
            .fixedSize(horizontal: true, vertical: true)
    }
}
