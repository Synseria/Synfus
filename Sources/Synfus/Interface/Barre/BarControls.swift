import SwiftUI
import SynseriaDesign

/// Poignée de déplacement adossée à AppKit — et, avec `menu`, bouton de menu
/// qu'on peut aussi glisser (le titre des quêtes).
///
/// `performDrag(with:)` confie le déplacement au gestionnaire de fenêtres du
/// système : la fenêtre suit le curseur au rythme du compositeur. Une version
/// SwiftUI à base de `DragGesture` qui repositionne la fenêtre à chaque
/// évènement reste toujours un cran derrière la souris — c'est ce qui rendait
/// la barre poussive.
///
/// Avec un menu, l'appui ne dit pas encore ce qu'il veut : une courte boucle
/// d'évènements attend le relâchement (le menu s'ouvre) ou un mouvement franc
/// (`estUnGlisser`), puis remet l'appui **d'origine** à `performDrag` — AppKit
/// prévoit ce passage de main après examen de l'appui, ce qui garde un seul
/// mécanisme de déplacement plutôt qu'une boucle qui déplacerait la fenêtre
/// elle-même. Le menu est un `NSMenu` en `popUp` plutôt qu'un `Menu` SwiftUI :
/// il suit la souris dans un panneau jamais clé d'une app inactive sans
/// activer Synfus, comme le menu de la barre de menus.
///
/// La vue est posée **par-dessus** ce qu'elle rend saisissable (`overlay`) :
/// une image, un texte ou un `glassEffect` au-dessus d'elle garderaient le
/// clic. Et le panneau n'est jamais fenêtre clé : sans `acceptsFirstMouse`, le
/// premier clic ne servirait qu'à le « réveiller » et le glisser ne partirait pas.
struct WindowDragArea: NSViewRepresentable {
    /// Le menu qu'ouvre un clic sans glisser, sous la zone.
    var menu: (@MainActor () -> NSMenu)?
    /// Ce que fait un clic sans glisser, à la place d'un menu.
    var clic: (@MainActor () -> Void)?

    /// En deçà, un appui qui tremble reste un clic : le menu s'ouvre plutôt
    /// que le panneau ne parte à la dérive.
    nonisolated static let seuilGlisser: CGFloat = 3

    nonisolated static func estUnGlisser(depuis depart: NSPoint, jusqua point: NSPoint) -> Bool {
        hypot(point.x - depart.x, point.y - depart.y) > seuilGlisser
    }

    func makeNSView(context _: Context) -> DragView { DragView(fabriqueMenu: menu, clic: clic) }
    func updateNSView(_ nsView: DragView, context _: Context) {
        nsView.fabriqueMenu = menu
        nsView.clic = clic
    }

    final class DragView: VueACurseur {
        var fabriqueMenu: (@MainActor () -> NSMenu)?
        var clic: (@MainActor () -> Void)?

        init(fabriqueMenu: (@MainActor () -> NSMenu)?, clic: (@MainActor () -> Void)?) {
            self.fabriqueMenu = fabriqueMenu
            self.clic = clic
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder _: NSCoder) { nil }

        /// Main ouverte au survol, fermée pendant le glisser.
        override var curseur: NSCursor { .openHand }

        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            guard fabriqueMenu != nil || clic != nil else { return glisser(window, appui: event) }
            let depart = NSEvent.mouseLocation
            while let suivant = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
                if suivant.type == .leftMouseUp {
                    if let clic { return clic() }
                    fabriqueMenu?().popUp(positioning: nil, at: NSPoint(x: 0, y: isFlipped ? bounds.maxY + 2 : -2), in: self)
                    return
                }
                if WindowDragArea.estUnGlisser(depuis: depart, jusqua: NSEvent.mouseLocation) {
                    return glisser(window, appui: event)
                }
            }
        }

        /// `performDrag` rend la main tout de suite, le serveur de fenêtres
        /// menant le glisser : la main fermée reste jusqu'au premier mouvement
        /// sans bouton, qui rend la main ouverte.
        private func glisser(_ window: NSWindow, appui: NSEvent) {
            NSCursor.closedHand.set()
            window.performDrag(with: appui)
        }
    }
}

/// Une vue qui pose son curseur dans un panneau jamais clé d'une app inactive
/// — zone de glisser, poignées du panneau des quêtes. Ni `cursorRects` ni
/// `cursorUpdate` n'y sont livrés : une zone de suivi active en permanence
/// pose `curseur` à l'entrée et le repose à chaque mouvement (le jeu, au
/// premier plan, réimpose le sien en continu), la flèche à la sortie. Le
/// premier clic agit (`acceptsFirstMouse`) : sans lui, il ne servirait qu'à
/// « réveiller » le panneau.
class VueACurseur: NSView {
    var curseur: NSCursor { .arrow }

    override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { CurseurArrierePlan.autoriser() }
    }

    override func mouseEntered(with event: NSEvent) { poserLeCurseur(event) }
    override func mouseMoved(with event: NSEvent) { poserLeCurseur(event) }
    override func mouseExited(with _: NSEvent) { NSCursor.arrow.set() }

    /// Le curseur de la zone — sauf si un contrôle est posé au-dessus au même
    /// point : il garde le sien, la zone de glisser ne lui vole pas. C'est le cas
    /// des pastilles de persos, au-dessus du fond de la barre : une autre zone
    /// de curseur (une poignée) garde **son** curseur, pas celui de celle-ci ;
    /// tout autre contrôle vaut un clic : main pointée.
    private func poserLeCurseur(_ event: NSEvent) {
        guard let contenu = window?.contentView,
              let touche = contenu.hitTest(contenu.convert(event.locationInWindow, from: nil)) else { return curseur.set() }
        if touche == self || isDescendant(of: touche) {
            curseur.set()
        } else if let zone = touche as? VueACurseur {
            zone.curseur.set()
        } else {
            NSCursor.pointingHand.set()      // un contrôle au-dessus de la zone : c'est un clic
        }
    }
}

/// Permet à Synfus de poser le curseur alors qu'il n'est pas l'app active.
///
/// C'est le cas de la barre en permanence : l'app est en mode accessory, le
/// panneau n'est jamais clé, le jeu reste devant. Or macOS ignore
/// `NSCursor.set()` venu d'une app d'arrière-plan — la main ouverte de la
/// poignée n'apparaissait jamais. Aucune API publique ne lève la limite ; la
/// propriété de connexion `SetsCursorInBackground` du serveur de fenêtres le
/// fait, celle qu'utilisent les utilitaires de barre de menus. Résolue par
/// `dlsym` : si elle disparaît d'une version de macOS, on retombe
/// silencieusement sur le curseur du système, rien ne casse.
enum CurseurArrierePlan {
    private static let fait: Bool = {
        typealias Connexion = @convention(c) () -> Int32
        typealias Propriete = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
        guard let lien = dlopen(nil, RTLD_LAZY),
              let connexion = dlsym(lien, "_CGSDefaultConnection"),
              let propriete = dlsym(lien, "CGSSetConnectionProperty")
        else { return false }
        let cid = unsafeBitCast(connexion, to: Connexion.self)()
        let resultat = unsafeBitCast(propriete, to: Propriete.self)(
            cid, cid, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
        return resultat == 0
    }()

    /// Une fois par processus, au premier appel.
    static func autoriser() { _ = fait }
}

/// Un outil de la barre : le bouton-icône de la trousse, allumé quand son mode ou son panneau est
/// ouvert (le fond du choix, l'accent en texte).
struct ModeButton: View {
    let icone: String
    let actif: Bool
    let aide: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(aide, systemImage: icone).contentTransition(.symbolEffect(.replace))
        }
        .boutonIcone(allume: actif)
        // Pas `.help` : en haut de l'écran l'infobulle système y serait rognée —
        // l'infobulle de la barre se pose en fenêtre dédiée, sous le bouton.
        .accessibilityLabel(aide)
        .accessibilityAddTraits(actif ? .isSelected : [])
    }
}

/// Les entrées du menu de rangement — les mêmes sous le bouton de la barre et
/// dans son menu contextuel, écrites une fois. La disposition en cours est
/// cochée : un `Toggle` de menu, dont la seule écriture est le rangement.
struct ArrangementMenuItems: View {
    @ObservedObject private var prefs = Preferences.shared

    var body: some View {
        let enCours = Disposition.enCours(derniere: prefs.lastArrangement)
        ForEach(Disposition.allCases) { disposition in
            Toggle(isOn: Binding(
                get: { disposition == enCours },
                set: { _ in Task { await WindowArranger.shared.appliquer(disposition) } }
            )) {
                Label(disposition.label, systemImage: disposition.symbolName)
            }
        }
        Divider()
        Button(L("rangement.toutPleinEcran")) { Task { await WindowArranger.shared.toutEnPleinEcran() } }
        Button(L("rangement.toutSortirPleinEcran")) { Task { await WindowArranger.shared.toutSortirDuPleinEcran() } }
    }
}

/// Le menu de rangement des fenêtres, au gabarit des bascules de mode. Un menu
/// et non une bascule : il propose des gestes, il ne porte pas d'état.
struct ArrangeMenuButton: View {
    @ObservedObject private var prefs = Preferences.shared

    var body: some View {
        let aide = BoutonBarre.rangement.infobulle(touche: BoutonBarre.rangement.raccourci(prefs)?.displayString)
        Menu {
            ArrangementMenuItems()
            Divider()
            Button(L("menu.lancerSession")) { WindowManager.shared.lancerSession() }
            // Un `Menu` n'a pas de clic droit à lui : l'entrée va dans le menu même.
            Divider()
            MasquerBouton(bouton: .rangement)
        } label: {
            Label(aide, systemImage: BoutonBarre.rangement.symbole)
        }
        .menuIcone()
        .accessibilityLabel(aide)
    }
}

/// L'entrée « Masquer ce bouton » du menu d'un bouton de la barre ; il revient
/// par Réglages › Barre.
struct MasquerBouton: View {
    let bouton: BoutonBarre

    var body: some View {
        Button(L("barre.masquerBouton")) { Preferences.shared.montrer(bouton, false) }
    }
}

/// L'engrenage d'accès aux réglages : une porte, jamais allumée.
struct GearButton: View {
    var body: some View {
        Button {
            SettingsWindowController.shared.show()
        } label: {
            Label(L("barre.reglagesAide"), systemImage: "gearshape")
        }
        .boutonIcone()
        .accessibilityLabel(L("barre.reglagesAide"))
    }
}

/// Contour d'alerte qui pulse autour d'une pastille dont le perso réclame
/// l'attention.
///
/// L'animation est portée par cette vue, et cette vue n'existe que le temps de
/// l'alerte : `repeatForever` ne tourne donc que quand il y a quelque chose à
/// montrer. Une version antérieure posait la boucle au `onAppear` de la barre
/// et l'appliquait, invisible, à toutes les pastilles — la barre se redessinait
/// deux fois par seconde en permanence, alerte ou pas.
struct AlertPulse: View {
    var body: some View {
        RoundedRectangle(cornerRadius: Jetons.rayon1, style: .continuous)
            .strokeBorder(Color.jeton(\.avertissement), lineWidth: Jetons.epaisseurFocus)
            .modifier(Battement(bas: 0.2, demiPeriode: Jetons.dureeLente * 2))
    }
}

/// L'opacité d'un signal qui bat, pleine sous « Réduire les animations ». Remettre
/// `haut` à vrai sans animation est ce qui arrête un `repeatForever` en cours.
/// `battements` : un nombre de demi-périodes, après quoi le signal reste plein ;
/// absent, il bat tant que la vue existe.
private struct Battement: ViewModifier {
    let bas: Double
    let demiPeriode: TimeInterval
    var battements: Int?
    @Environment(\.accessibilityReduceMotion) private var sansMouvement
    @State private var haut = true

    func body(content: Content) -> some View {
        content
            .opacity(haut ? 1 : bas)
            .onChange(of: sansMouvement, initial: true) {
                if sansMouvement {
                    haut = true
                } else if let battements {
                    // Un nombre impair de demi-périodes finit en bas : le retour à
                    // plein est animé lui aussi, sinon il saute d'une image à l'autre.
                    withAnimation(Jetons.courbeStandard.animation(demiPeriode)
                        .repeatCount(battements, autoreverses: true)) {
                        haut = false
                    } completion: {
                        withAnimation(Jetons.courbeStandard.animation(demiPeriode)) { haut = true }
                    }
                } else {
                    withAnimation(Jetons.courbeStandard.animation(demiPeriode).repeatForever(autoreverses: true)) {
                        haut = false
                    }
                }
            }
    }
}


/// Le témoin d'une invitation copiée : un presse-papiers en coin de pastille,
/// le temps que `InvitationClipboard` l'efface. En overlay, il ne change rien
/// à la taille de la barre.
struct CopiedBadge: View {
    var body: some View {
        RoundedRectangle(cornerRadius: Jetons.rayon1, style: .continuous)
            .strokeBorder(Color.jeton(\.accent), lineWidth: Jetons.epaisseurFocus)
            .overlay(alignment: .topTrailing) {
                Image(systemName: "doc.on.clipboard.fill")
                    .font(Jetons.typoMicro.font)
                    .foregroundStyle(Color.jeton(\.texteSurAccent))
                    .padding(Jetons.espace1)
                    .background(Circle().fill(Color.jeton(\.accent)))
                    .offset(x: Jetons.espace1, y: -Jetons.espace1)
            }
            .transition(.opacity)
            .allowsHitTesting(false)
    }
}


/// Le perso sur lequel Synfus vient de basculer : sa pastille clignote, puis
/// garde son contour le temps que `WindowManager.basculeSignalee` la désigne,
/// et la vue disparaît. Une nouvelle bascule vers la même pastille la recrée
/// (`generationSignal`) : elle rebat au lieu de rester fixe.
///
/// En enchaînant au fn-clic, l'œil est sur la carte : la seule surbrillance
/// de la pastille active ne se remarquait pas, et l'on perdait le fil. Un
/// contour qui clignote se voit du coin de l'œil, sans rien poser sur le jeu.
struct SwitchBlink: View {
    var body: some View {
        // Trois battements, puis un contour fixe le reste du signal : une boucle redessinait
        // la barre sur toute sa durée, pile pendant le changement d'espace de la bascule.
        RoundedRectangle(cornerRadius: Jetons.rayon1, style: .continuous)
            .strokeBorder(Color.jeton(\.texteSurAccent), lineWidth: Jetons.epaisseurFocus)
            .modifier(Battement(bas: 0.1, demiPeriode: Jetons.dureeNormale, battements: 3))
            .allowsHitTesting(false)
    }
}

/// L'état de combat d'un perso sur sa pastille, en overlay — la barre ne
/// change pas de taille. À son tour : un contour au rose du bouton « Fin de
/// tour » et le décompte, tenu localement à partir de l'échéance lue une fois
/// (`EtatCombat.monTour`). En combat sans que ce soit son tour : une épée.
///
/// Le `TimelineView` n'existe que pendant le tour du perso : rien ne se
/// redessine chaque seconde en dehors.
struct CombatBadge: View {
    let etat: EtatCombat

    /// Le rose du bouton « Fin de tour » du jeu : la barre répète la couleur qu'on lit à l'écran, elle
    /// n'est pas à nous.
    static let rose = Color(red: 0.76, green: 0.44, blue: 0.73)

    var body: some View {
        switch etat {
        case .monTour(let fin):
            TimelineView(.periodic(from: .now, by: 1)) { contexte in
                let reste = fin.map { max(0, Int($0.timeIntervalSince(contexte.date).rounded())) }
                ZStack(alignment: .topTrailing) {
                    contourDuTour(critique: reste.map(Self.estCritique) ?? false)
                    pastille(reste.map(String.init))
                        .help(L("barre.combat.monTour", reste ?? 0))
                }
            }
            .allowsHitTesting(false)
        case .placement, .pasMonTour:
            // En combat, pas son tour : le cadre en retrait, l'épée grise.
            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: Jetons.rayon1, style: .continuous)
                    .strokeBorder(Color.jeton(\.encre3), lineWidth: Jetons.epaisseurFocus)
                pastille(nil)
            }
            .help(L("barre.combat.enCombat"))
            .allowsHitTesting(false)
        case .horsCombat:
            EmptyView()
        }
    }

    /// En deçà, un tour qui expire se remarque sans lire le chiffre : le contour bat.
    static let secondesCritiques = 5

    static func estCritique(_ reste: Int) -> Bool { reste <= secondesCritiques }

    /// Le battement ne vit que dans les dernières secondes : hors de là, rien ne s'anime.
    @ViewBuilder
    private func contourDuTour(critique: Bool) -> some View {
        let contour = RoundedRectangle(cornerRadius: Jetons.rayon1, style: .continuous)
            .strokeBorder(Self.rose, lineWidth: Jetons.epaisseurFocus)
        if critique {
            contour.modifier(Battement(bas: 0.3, demiPeriode: Jetons.dureeNormale))
        } else {
            contour
        }
    }

    /// Le rose du jeu marque mon tour ; hors de là, la pastille est neutre.
    private var surRose: Bool {
        if case .monTour = etat { return true }
        return false
    }

    /// Le décompte s'il est connu, l'épée sinon.
    @ViewBuilder
    private func pastille(_ texte: String?) -> some View {
        Group {
            if let texte {
                Text(texte)
                    .font(Jetons.typoMicro.font)
                    .monospacedDigit()
                    .padding(.horizontal, Jetons.espace1)
            } else {
                Image(systemName: "figure.fencing")
                    .font(Jetons.typoMicro.font)
                    .padding(Jetons.espace1)
            }
        }
        // Le blanc ne vaut que sur le rose du jeu ; sur l'encre du thème, c'est la couleur de la fenêtre qui contraste.
        .foregroundStyle(surRose ? Color.white : Color.jeton(\.fondFenetre))
        .background(Capsule().fill(surRose ? Self.rose : Color.jeton(\.encre2)))
        .offset(x: Jetons.espace1, y: -Jetons.espace1)
    }
}
