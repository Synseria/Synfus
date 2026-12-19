import AppKit
import SwiftUI
import SynseriaDesign

/**
 * Panneau de forgemagie - Ne prend le clavier que pour taper une cible
 *
 * Un clic sur un champ le rend clé sans activer Synfus (comme la chasse) ;
 * Entrée ou Échap prend la valeur et rend la frappe au jeu (le panneau,
 * retiré puis reposé sans devenir clé, laisse la fenêtre du jeu reprendre
 * le clavier). Un clic ailleurs dans le panneau (copier une rune, épingler)
 * laisse le clavier au jeu.
 */
private final class PanneauForgemagie: PanneauDeJeu {
    /** Un champ a été cliqué : le panneau peut prendre le clavier **/
    private var saisie = false

    override var canBecomeKey: Bool { saisie }

    override func sendEvent(_ event: NSEvent) {
        //Clic : le clavier seulement pour un champ
        if event.type == .leftMouseDown {
            let touchee = contentView?.hitTest(event.locationInWindow)
            saisie = touchee is NSTextField || touchee is NSTextView
        }

        //Entrée ou Échap : la valeur est prise, la frappe revient au jeu
        if event.type == .keyDown, [36, 76, 53].contains(event.keyCode) {
            super.sendEvent(event)
            makeFirstResponder(nil)
            saisie = false
            orderOut(nil)
            orderFrontRegardless()
            return
        }
        super.sendEvent(event)
    }
}

/// L'assistant de forgemagie, posé à côté de l'atelier du jeu : montré devant
/// Dofus seulement (`PanneauxJeu`). Ouvert, il lit l'atelier
/// (`ForgemagieModele`) ; fermé, il ne lit rien.
@MainActor
final class ForgemagiePanel: NSObject, ObservableObject {
    static let shared = ForgemagiePanel()

    @Published private(set) var ouvert = false
    /** La liste des objets épinglés tient la place de la séance **/
    @Published var liste = false
    private var impose = false
    private var panel: NSPanel?

    private override init() { super.init() }

    func ouvrir() {
        guard Preferences.shared.forgemagieActive else { return }
        ouvert = true
        impose = true
        ForgemagieModele.shared.demarrer()
        appliquer(force: true)
    }

    func fermer() {
        ouvert = false
        liste = false
        InfobulleFlottante.shared.cacher()
        ForgemagieModele.shared.arreter()
        appliquer(force: false)
    }

    func basculer() {
        if ouvert { fermer() } else { ouvrir() }
    }

    func basculerPliage() {
        PanneauxJeu.basculerPliage(.forgemagie, hauteur: panel?.frame.height ?? 0)
    }

    func revoirVisibilite(force: Bool) {
        if force { impose = false }
        appliquer(force: force)
        ForgemagieModele.shared.revoirCalque()
    }

    func recentrer() {
        if ouvert, let panel { PanneauxJeu.placer(panel, parDefaut: Self.placeParDefaut) }
    }

    private func appliquer(force: Bool) {
        PanneauxJeu.appliquer(&panel, ouvert: ouvert, impose: impose, force: force,
                              parDefaut: Self.placeParDefaut, construire: construire)
    }

    private func construire() -> NSPanel {
        PanneauxJeu.construire(PanneauForgemagie.self, nom: "ForgemagiePanel", largeur: ForgemagieVue.largeur,
                               largeurs: ForgemagieVue.largeurs, vue: ForgemagieVue(), parDefaut: Self.placeParDefaut)
    }

    /// À droite, à mi-hauteur : l'atelier du jeu s'ouvre au centre, l'inventaire à sa droite.
    private static let placeParDefaut: PanneauxJeu.PlaceParDefaut = { zone, taille in
        NSPoint(x: zone.maxX - 40 - taille.width, y: zone.midY + taille.height / 2)
    }
}

/// Ce que l'atelier montre, relu, et ce qu'il conseille : l'objet reconnu en
/// titre, le reliquat, l'issue de la dernière rune et le compte de la séance,
/// la difficulté du jet voulu, les runes conseillées ; puis chaque ligne et sa
/// cible. Ou, à la place, la liste des objets épinglés.
struct ForgemagieVue: View {
    static let largeur: CGFloat = 360
    static let largeurs: ClosedRange<CGFloat> = 320...520

    @ObservedObject private var modele = ForgemagieModele.shared
    @ObservedObject private var panneau = ForgemagiePanel.shared
    @ObservedObject private var previews = WindowPreviewService.shared
    @Environment(\.largeurPanneau) private var largeurPanneau
    // periphery:ignore - observé : le pliage du panneau (`PanneauxJeu.plie`)
    @ObservedObject private var prefs = Preferences.shared

    var body: some View {
        CadrePanneau(plie: PanneauxJeu.plie(.forgemagie)) {
            EnTetePanneau(icone: "wand.and.stars", teinte: Color.jeton(\.accentTexte)) {
                Text(titre)
                    .font(Jetons.typoTitreCarte.font)
                    .lineLimit(1)
                    .padding(.leading, Jetons.espace1)
            } boutons: {
                BoutonEnTete(icone: panneau.liste ? "list.bullet.circle.fill" : "list.bullet", aide: L("forgemagie.liste.aide")) {
                    panneau.liste.toggle()
                    InfobulleFlottante.shared.cacher()
                }
                if modele.objetConnu != nil {
                    BoutonEnTete(icone: modele.epingle ? "pin.fill" : "pin",
                                 aide: modele.epingle ? L("forgemagie.desepingler") : L("forgemagie.epingler")) { modele.basculerEpingle() }
                }
                BoutonEnTete(icone: "arrow.counterclockwise", aide: L("forgemagie.nouvelObjet.aide")) { modele.nouvelObjet() }
                BoutonPliage(plie: PanneauxJeu.plie(.forgemagie)) { ForgemagiePanel.shared.basculerPliage() }
                BoutonEnTete(icone: "xmark", aide: L("quete.fermer.simple")) { ForgemagiePanel.shared.fermer() }
            }
        } corps: {
            VStack(alignment: .leading, spacing: Jetons.espace2) { contenu }
                .padding(Jetons.espace2)
        }
        .frame(width: largeurPanneau ?? Self.largeur, alignment: .leading)
        .bordsRedimensionnables(.cotes)
    }

    /** Titre : l'objet reconnu, sinon « Forgemagie » ; son niveau est dans la liste des épinglés **/
    private var titre: String {
        modele.objetConnu?.nom(L10n.courante.langue.rawValue) ?? L("forgemagie.titre")
    }

    @ViewBuilder
    private var contenu: some View {
        if panneau.liste {
            ListeObjetsFM()
        } else if !previews.authorized {
            LigneAutorisation()
        } else if let catalogue = modele.catalogue, let atelier = modele.suivi.atelier, !modele.absent {
            SeanceForgemagie(atelier: atelier, suivi: modele.suivi, catalogue: catalogue)
        } else {
            Text(modele.catalogueIndisponible ? L("forgemagie.catalogue.echec")
                 : modele.catalogue == nil ? L("forgemagie.chargement") : L("forgemagie.attente"))
                .font(Jetons.typoMeta.font)
                .foregroundStyle(Color.jeton(\.encre2))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// L'atelier lu et ce que l'assistant en conseille : le reliquat, l'issue de
/// la dernière rune et le compte de la séance, la difficulté, les runes
/// conseillées, puis chaque ligne. Hauteurs fixes au-dessus des lignes : une
/// cible changée ne fait pas sauter la ligne qu'on règle.
struct SeanceForgemagie: View {
    let atelier: AtelierFM
    let suivi: SuiviFM
    let catalogue: CatalogueFM
    @ObservedObject private var modele = ForgemagieModele.shared
    @StateObject private var copie = SignalCopie()

    /** Runes conseillées montrées : toujours autant de rangées, pleines ou vides **/
    static let conseils = 3

    var body: some View {
        seance
        difficulte
        conseilsVoiles
        Divider()
        ForEach(lignes, id: \.effet) { ligne in
            LigneFM(ligne: ligne, objet: atelier.objet, catalogue: catalogue)
        }
        AjoutLigneFM(objet: atelier.objet, catalogue: catalogue)
        ForEach(atelier.inconnues, id: \.self) { texte in
            Text(texte).font(Jetons.typoMeta.font).foregroundStyle(Color.jeton(\.encre3))
                .infobulleSurvol(L("forgemagie.inconnue"))
        }
    }

    /**
     * Lignes montrées - Celles de l'objet, les exos voulues, puis celles jamais lues de l'objet reconnu
     */
    private var lignes: [LigneMontree] {
        //Lignes lues, à leur valeur
        var montrees = atelier.objet.lignes.map { LigneMontree(ligne: $0, lue: true, voulue: false) }

        //Exos voulues, pas encore posées : ni sur l'objet lu, ni dans ses jets pas encore lus
        for effet in modele.ciblesLues.keys.sorted() where atelier.objet.ligne(effet) == nil {
            montrees.append(LigneMontree(ligne: ObjetFM.Ligne(effet: effet, valeur: 0, max: nil, exo: true), lue: true, voulue: true))
        }

        //Lignes de l'objet reconnu que la table n'a pas encore montrées
        for jet in suivi.jetsJamaisVus {
            montrees.append(LigneMontree(ligne: ObjetFM.Ligne(effet: jet.effet, valeur: jet.min, max: jet.max), lue: false, voulue: false))
        }
        return montrees
    }

    /// Le reliquat lu, l'issue de la dernière rune, le compte de la séance.
    private var seance: some View {
        HStack(spacing: Jetons.espace2) {
            if let reliquat = atelier.reliquat {
                Text(L("forgemagie.reliquat", reliquat.formatted(.number.precision(.fractionLength(0...2)))))
                    .font(Jetons.typoCorps.font)
                    .monospacedDigit()
            }
            Spacer(minLength: 0)
            if modele.enLecture {
                HStack(spacing: Jetons.espace1) {
                    ProgressView().controlSize(.mini)
                    Text(L("forgemagie.lecture"))
                        .font(Jetons.typoMeta.font)
                        .foregroundStyle(Color.jeton(\.encre2))
                }
                .infobulleSurvol(L("forgemagie.lecture.aide"))
            } else if let derniere = suivi.derniere {
                Badge(texte: Self.libelle(derniere.issue), ton: Self.ton(derniere.issue))
                    .infobulleSurvol(Self.pertes(derniere, catalogue: catalogue))
            }
            let comptes = suivi.comptes
            if !comptes.isEmpty {
                Text(L("forgemagie.comptes", comptes[.succesCritique] ?? 0, comptes[.succesNeutre] ?? 0, comptes[.echec] ?? 0))
                    .font(Jetons.typoMeta.font)
                    .monospacedDigit()
                    .foregroundStyle(Color.jeton(\.encre2))
                    .infobulleSurvol(L("forgemagie.comptes.aide"))
            }
        }
    }

    /**
     * Difficulté du jet voulu - Pourcentage et jauge, le détail en infobulle
     */
    private var difficulte: some View {
        HStack(spacing: Jetons.espace2) {
            Text(L("forgemagie.difficulte"))
                .font(Jetons.typoMeta.font)
                .foregroundStyle(Color.jeton(\.encre2))
            if suivi.lectureComplete, let difficulte = modele.difficulte {
                JaugeFM(part: Double(difficulte.pourcent) / 100, teinte: Color.jeton(Self.teinte(difficulte)))
                Text(Self.valeur(difficulte))
                    .font(Jetons.typoCorps.font)
                    .monospacedDigit()
                    .foregroundStyle(Color.jeton(Self.teinte(difficulte)))
            } else {
                Spacer(minLength: 0)
                Text(suivi.lectureComplete ? L("forgemagie.difficulte.calcul") : L("forgemagie.difficulte.partielle"))
                    .font(Jetons.typoMeta.font)
                    .foregroundStyle(Color.jeton(\.encre3))
            }
        }
        .contentShape(Rectangle())
        .infobulleSurvol(modele.difficulte.map { Self.detail($0, catalogue: catalogue) })
    }

    /**
     * Teinte de la difficulté - Succès, avertissement ou danger selon le pourcentage
     */
    static func teinte(_ difficulte: DifficulteFM) -> ThemeCourant.Jeton {
        //Seuils de lecture : facile, sérieux, très dur
        switch difficulte.pourcent {
        case ..<35: \.succes
        case ..<70: \.avertissement
        default: \.danger
        }
    }

    /**
     * Valeur affichée de la difficulté - Le pourcentage, ou ce qui le remplace
     */
    static func valeur(_ difficulte: DifficulteFM) -> String {
        //Atteinte, impossible, ou pourcentage
        switch difficulte.verdict {
        case .atteinte: L("forgemagie.difficulte.atteinte")
        case .impossible: L("forgemagie.difficulte.impossible")
        case .estimee: L("forgemagie.pourcent", difficulte.pourcent)
        }
    }

    /**
     * Détail de la difficulté - Runes à poser, ou ce qui rend le jet impossible
     */
    static func detail(_ difficulte: DifficulteFM, catalogue: CatalogueFM) -> String {
        //Selon le verdict
        switch difficulte.verdict {
        case .atteinte:
            return L("forgemagie.difficulte.atteinte.aide")
        case .estimee(let mediane, _) where mediane >= DifficulteFM.limite:
            return L("forgemagie.difficulte.sansFin", DifficulteFM.limite) + "\n" + L("forgemagie.modele")
        case .estimee(let mediane, let p90):
            return L("forgemagie.difficulte.aide", mediane, p90) + "\n" + L("forgemagie.modele")
        case .impossible(let effet?):
            let poids = catalogue.effets[effet]?.poids ?? 0
            let plafond = ProbabilitesFM.plafondLigne(max: 0, poids: poids) ?? 0
            return L("forgemagie.difficulte.impossible.ligne", catalogue.effets[effet]?.nom ?? "#\(effet)", plafond)
        case .impossible(nil):
            return L("forgemagie.difficulte.impossible.objet")
        }
    }

    /// Les runes conseillées : voilées le temps de la lecture après un clic, elles conseillaient l'objet d'avant.
    private var conseilsVoiles: some View {
        VStack(alignment: .leading, spacing: Jetons.espace1) { listeConseils }
            .opacity(modele.enLecture || !suivi.confirme ? Jetons.opaciteDesactive : 1)
            .animation(Jetons.courbeStandard.animation(Jetons.dureeRapide), value: modele.enLecture)
    }

    /**
     * Rangées des runes conseillées - Toujours `conseils` rangées : un clic copie le nom, le survol dit pourquoi
     */
    @ViewBuilder
    private var listeConseils: some View {
        let propositions = modele.propositions(nombre: Self.conseils)
        HStack {
            Text(suivi.lectureComplete && modele.difficulte?.verdict == .atteinte
                 ? L("forgemagie.conseil.atteint") : L("forgemagie.conseil.titre"))
                .font(Jetons.typoMeta.font)
                .foregroundStyle(Color.jeton(\.encre2))
            Spacer(minLength: 0)
            Button(L("forgemagie.jetParfait")) { modele.jetParfait() }
                .buttonStyle(BoutonBorde())
                .disabled(modele.cibles.isEmpty)
                .infobulleSurvol(L("forgemagie.jetParfait.aide"))
        }
        ForEach(0..<Self.conseils, id: \.self) { rang in
            if rang < propositions.count {
                rangeeConseil(propositions[rang], rang: rang)
            } else {
                // Une rangée vide garde sa hauteur : rien ne saute sous elle.
                rangeeConseil(nil, rang: rang).hidden()
            }
        }
    }

    /**
     * Rangée d'une rune conseillée - Nom, valeur après un succès, chance de critique
     */
    private func rangeeConseil(_ proposition: ConseilFM.Proposition?, rang: Int) -> some View {
        Button {
            guard let proposition else { return }
            PressePapiers.copier(proposition.rune.nom)
            copie.signaler("\(rang)")
        } label: {
            HStack(spacing: Jetons.espace2) {
                IconeCopie(icone: "doc.on.doc", copie: copie.affiche("\(rang)"))
                    .font(Jetons.typoMicro.font)
                    .foregroundStyle(Color.jeton(\.encre3))
                Text(proposition?.rune.nom ?? " ")
                    .font(rang == 0 ? Jetons.typoSection.font : Jetons.typoCorps.font)
                    .foregroundStyle(Color.jeton(rang == 0 ? \.accentTexte : \.encre))
                    .lineLimit(1)
                Text(L("forgemagie.conseil.apres", proposition?.apres ?? 0))
                    .font(Jetons.typoMeta.font)
                    .monospacedDigit()
                    .foregroundStyle(Color.jeton(\.encre2))
                Spacer(minLength: 0)
                Text(L("forgemagie.pourcent", proposition?.critique ?? 0))
                    .font(Jetons.typoCode.font)
                    .monospacedDigit()
                    .foregroundStyle(Color.jeton((proposition?.utilite ?? 0) < 0 ? \.danger : \.encre2))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .infobulleSurvol(proposition.map { Self.raisons($0) })
    }

    static func libelle(_ issue: FusionFM.Issue) -> String {
        switch issue {
        case .succesCritique: L("forgemagie.issue.critique")
        case .succesNeutre: L("forgemagie.issue.neutre")
        case .echec: L("forgemagie.issue.echec")
        }
    }

    private static func ton(_ issue: FusionFM.Issue) -> Ton {
        switch issue {
        case .succesCritique: .succes
        case .succesNeutre: .avertissement
        case .echec: .danger
        }
    }

    /// « −4 Pods, −1 Vitalité » : ce que la dernière rune a coûté, en infobulle.
    private static func pertes(_ fusion: FusionFM, catalogue: CatalogueFM?) -> String {
        guard !fusion.pertes.isEmpty else { return L("forgemagie.sansPerte") }
        return fusion.pertes.sorted { $0.key < $1.key }
            .map { "−\($0.value) \(catalogue?.effets[$0.key]?.nom ?? "#\($0.key)")" }
            .joined(separator: ", ")
    }

    /**
     * Raisons d'une proposition - Ses chances, puis une raison par ligne
     */
    static func raisons(_ proposition: ConseilFM.Proposition) -> String {
        //Chances de la rune
        let issues = proposition.issues
        let chances = L("forgemagie.issues", Int((issues.critique * 100).rounded()), Int((issues.neutre * 100).rounded()),
                        Int((issues.echec * 100).rounded()))

        //Une raison par ligne
        let lignes = proposition.raisons.map { raison -> String in
            switch raison {
            case .comble(let points, let manque): L("forgemagie.raison.comble", points, manque)
            case .depasse(let points): L("forgemagie.raison.depasse", points)
            case .runeLegere: L("forgemagie.raison.runeLegere")
            case .seuil80: L("forgemagie.raison.seuil80")
            case .over: L("forgemagie.raison.over")
            case .exo: L("forgemagie.raison.exo")
            case .exoLourde: L("forgemagie.raison.exoLourde")
            case .reliquatCouvre: L("forgemagie.raison.reliquat")
            case .malus: L("forgemagie.raison.malus")
            case .enDernier: L("forgemagie.raison.enDernier")
            case .perteNette: L("forgemagie.raison.perteNette")
            }
        }

        //Retour des chances, des raisons et de la source du modèle
        return ([chances] + lignes + [L("forgemagie.modele")]).joined(separator: "\n")
    }
}

/**
 * Jauge de la difficulté - Dessinée : celle du système grise dans une app inactive, ce que Synfus est devant le jeu
 */
private struct JaugeFM: View {
    let part: Double
    let teinte: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.jeton(\.encre3).opacity(Jetons.opaciteDesactive))
                Capsule().fill(teinte).frame(width: geo.size.width * min(1, max(0, part)))
            }
        }
        .frame(height: Jetons.epaisseurFocus * 2)
    }
}

/** Ligne montrée dans le panneau : lue, voulue (exo à poser) ou jamais lue **/
struct LigneMontree: Equatable {
    let ligne: ObjetFM.Ligne
    /** Sa valeur vient de la table ; sinon l'objet reconnu la donne sans la valeur **/
    let lue: Bool
    /** Une exo que le joueur veut ajouter **/
    let voulue: Bool
    var effet: Int { ligne.effet }
}

/// Une ligne de l'objet : son icône et son nom, sa valeur sur son jet max, le
/// poids de son dépassement sur le plafond, et sa cible, qui se tape, se
/// règle aux flèches ou à la molette (le jet max par défaut).
private struct LigneFM: View {
    let ligne: LigneMontree
    let objet: ObjetFM
    let catalogue: CatalogueFM
    @ObservedObject private var modele = ForgemagieModele.shared

    /** Côté de l'icône de la caractéristique, et largeur du champ de cible **/
    private static let icone: CGFloat = 16
    private static let largeurCible: CGFloat = 76

    var body: some View {
        let l = ligne.ligne
        HStack(spacing: Jetons.espace2) {
            IconeEffet(url: catalogue.icone(l.effet), taille: Self.icone)
            Text(catalogue.effets[l.effet]?.nom ?? "#\(l.effet)")
                .foregroundStyle(Color.jeton(ligne.lue ? \.encre : \.encre3))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)
            if ligne.lue, let poids = objet.poidsOverExo(l, catalogue), poids > 0 {
                let texte = poids.formatted(.number.precision(.fractionLength(0...1)))
                EtiquetteFilet(texte: l.exo ? L("forgemagie.exo.poids", texte) : L("forgemagie.over.poids", texte),
                               taille: Jetons.typoMeta)
                    .fixedSize()
                    .foregroundStyle(Color.jeton(poids > ObjetFM.plafondOverExo ? \.danger
                        : poids > ObjetFM.plafondOverExo * 0.8 ? \.avertissement : \.encre2))
                    .infobulleSurvol(L("forgemagie.plafond.aide", Int(ObjetFM.plafondOverExo)))
            }
            Text(valeur)
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(Color.jeton(\.encre2))
            ChampNombre(valeur: cible, largeur: Self.largeurCible, bornes: bornes, pas: pas,
                        enDirect: false, bon: modele.cibles[l.effet] != nil ? true : nil)
                .infobulleSurvol(L("forgemagie.cible.aide", bornes.upperBound))
            if ligne.voulue {
                Button { modele.fixerCible(l, a: 0) } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.jeton(\.encre2))
                    .infobulleSurvol(L("forgemagie.ligne.retirer"))
            }
        }
        .font(Jetons.typoCorps.font)
        .contentShape(Rectangle())
        .infobulleSurvol(ligne.lue ? nil : L("forgemagie.ligne.jamaisLue"))
    }

    /** Valeur sur jet max ; « ? » pour une ligne jamais lue **/
    private var valeur: String {
        let l = ligne.ligne
        guard ligne.lue else { return l.max.map { L("forgemagie.surMax.inconnue", $0) } ?? "?" }
        return l.max.map { L("forgemagie.surMax", l.valeur, $0) } ?? "\(l.valeur)"
    }

    /** Cible de la ligne, à taper : vide, elle revient au jet max **/
    private var cible: Binding<Int?> {
        let l = ligne.ligne
        return Binding(get: { modele.cible(l) }, set: { modele.fixerCible(l, a: $0 ?? (l.max ?? l.valeur)) })
    }

    /** De zéro au plafond de la ligne (jet max, ou 101 de poids) **/
    private var bornes: ClosedRange<Int> {
        let l = ligne.ligne
        let poids = catalogue.effets[l.effet]?.poids ?? 0
        let plafond = ProbabilitesFM.plafondLigne(max: l.exo ? 0 : l.max, poids: poids) ?? Swift.max(l.max ?? 0, l.valeur)
        return 0...Swift.max(plafond, l.valeur, 1)
    }

    /** Un cran : la puissance de la plus petite rune de l'effet (5 en Vitalité) **/
    private var pas: Int { catalogue.runes[ligne.effet]?.first?.puissance ?? 1 }
}

/**
 * Icône d'une caractéristique - Celle de DofusDB, gardée dans les caches de l'utilisateur
 */
private struct IconeEffet: View {
    let url: URL?
    let taille: CGFloat
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: "circle.dotted").foregroundStyle(Color.jeton(\.encre3))
            }
        }
        .frame(width: taille, height: taille)
        .task(id: url) {
            //Image en mémoire, sinon chargée
            guard let url else { return }
            let cote = Int(taille * 2)
            image = ImagesDofusDB.shared.enMemoire(url, cote: cote)
            if image == nil { image = await ImagesDofusDB.shared.charger(url, cote: cote) }
        }
    }
}

/**
 * Ajout d'une ligne - Une exo voulue : un effet que l'objet n'a pas, à une rune
 */
private struct AjoutLigneFM: View {
    let objet: ObjetFM
    let catalogue: CatalogueFM
    @ObservedObject private var modele = ForgemagieModele.shared

    var body: some View {
        Menu {
            ForEach(effets, id: \.id) { effet in
                Button(effet.nom) {
                    let rune = catalogue.runes[effet.id]?.first?.puissance ?? 1
                    modele.fixerCible(ObjetFM.Ligne(effet: effet.id, valeur: 0, max: nil, exo: true), a: rune)
                }
            }
        } label: {
            Label(L("forgemagie.ligne.ajouter"), systemImage: "plus")
                .font(Jetons.typoMeta.font)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .foregroundStyle(Color.jeton(\.encre2))
        .infobulleSurvol(L("forgemagie.ligne.ajouter.aide"))
    }

    /** Effets à rune que l'objet n'a pas et qui ne sont pas déjà voulus, par nom **/
    private var effets: [CatalogueFM.Effet] {
        catalogue.effets.values
            .filter { catalogue.runes[$0.id]?.isEmpty == false && objet.ligne($0.id) == nil && modele.cibles[$0.id] == nil }
            .sorted { $0.nom.localizedStandardCompare($1.nom) == .orderedAscending }
    }
}

/**
 * Objets épinglés - Retrouver un objet, ses cibles, le désépingler
 *
 * Un objet épinglé reposé sur l'atelier reprend ses cibles tout seul.
 */
private struct ListeObjetsFM: View {
    @ObservedObject private var prefs = Preferences.shared
    @ObservedObject private var modele = ForgemagieModele.shared

    var body: some View {
        Text(L("forgemagie.liste.titre"))
            .font(Jetons.typoMeta.font)
            .foregroundStyle(Color.jeton(\.encre2))
        if prefs.objetsFM.isEmpty {
            Text(L("forgemagie.liste.vide"))
                .font(Jetons.typoMeta.font)
                .foregroundStyle(Color.jeton(\.encre2))
                .fixedSize(horizontal: false, vertical: true)
        }
        ForEach(prefs.objetsFM, id: \.objet.id) { epingle in
            HStack(alignment: .firstTextBaseline, spacing: Jetons.espace2) {
                VStack(alignment: .leading, spacing: Jetons.espace1) {
                    Text(L("forgemagie.objet", epingle.objet.nom(L10n.courante.langue.rawValue), epingle.objet.niveau))
                        .font(Jetons.typoCorps.font)
                        .foregroundStyle(Color.jeton(epingle.objet.id == modele.objetConnu?.id ? \.accentTexte : \.encre))
                        .lineLimit(1)
                    Text(resume(epingle))
                        .font(Jetons.typoMeta.font)
                        .foregroundStyle(Color.jeton(\.encre2))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button { prefs.objetsFM.removeAll { $0.objet.id == epingle.objet.id } } label: { Image(systemName: "pin.slash") }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.jeton(\.encre2))
                    .infobulleSurvol(L("forgemagie.desepingler"))
            }
        }
    }

    /** Cibles d'un objet épinglé, en une ligne ; le jet parfait sans cible choisie **/
    private func resume(_ epingle: ObjetFMEpingle) -> String {
        guard !epingle.cibles.isEmpty else { return L("forgemagie.liste.jetParfait") }
        return epingle.cibles.sorted { $0.key < $1.key }
            .map { L("forgemagie.liste.cible", modele.catalogue?.effets[$0.key]?.nom ?? "#\($0.key)", $0.value) }
            .joined(separator: " · ")
    }
}

/// Sur le jeu, la case de la rune conseillée entourée de vert, tant que la
/// lecture est sûre (`ForgemagieModele.revoirCalque`) ; en Nuit quel que soit
/// le thème : posé sur le jeu, il se lit sur n'importe quel décor.
struct CalqueForgemagie: View {
    @ObservedObject private var modele = ForgemagieModele.shared

    var body: some View {
        GeometryReader { geo in
            if let rune = modele.runeEntouree {
                let cote = rune.pas * geo.size.width * 0.78
                let cadre = RoundedRectangle(cornerRadius: Jetons.rayon2)
                ZStack {
                    cadre.stroke(Color.jeton(\.plaque, en: .nuit).opacity(Jetons.opacitePlaque), lineWidth: Jetons.epaisseurFocus * 2.5)
                    cadre.stroke(Color.jeton(\.succes, en: .nuit), lineWidth: Jetons.epaisseurFocus)
                }
                .frame(width: cote, height: cote)
                .position(x: rune.centre.x * geo.size.width, y: rune.centre.y * geo.size.height)
            }
        }
        .accessibilityHidden(true)
    }
}
