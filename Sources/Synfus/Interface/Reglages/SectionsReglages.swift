import SwiftUI
import SynseriaDesign

/// Une section d'un onglet de Synfus : une entrée de la liste de gauche, et la page qu'un clic y montre
/// seule. « Avancé » est toujours la dernière de son onglet. La table des sections est la seule source de
/// l'ordre, des titres et des comptes ; les pages (`PageASections`) ne font que les remplir.
enum SectionReglages: String, CaseIterable, Identifiable, Hashable {
    case ordre, bascule, classes, persosAvance
    case affichage, boutons
    case touchesPersos, naviguer, panneaux, copier, fenetres
    case lectureEtTrajets, surLeJeu, jeuAvance
    case zaaps, lieux, pnj

    var id: String { rawValue }

    /// L'onglet qui la range.
    var onglet: SettingsSection {
        switch self {
        case .ordre, .bascule, .classes, .persosAvance: .personnages
        case .affichage, .boutons: .barre
        case .touchesPersos, .naviguer, .panneaux, .copier, .fenetres: .raccourcis
        case .lectureEtTrajets, .surLeJeu, .jeuAvance: .enJeu
        case .zaaps, .lieux, .pnj: .lieux
        }
    }

    /// Les sections d'un onglet, dans l'ordre de leur liste.
    static func de(_ onglet: SettingsSection) -> [SectionReglages] {
        allCases.filter { $0.onglet == onglet }
    }

    /// Le repli de la page : en dernier, sous un filet, en encre atténuée.
    var estAvance: Bool { self == .persosAvance || self == .jeuAvance }

    var titre: String {
        switch self {
        case .ordre: L("persos.ordre")
        case .bascule: L("reglages.bascule")
        case .classes: L("reglages.classes")
        case .persosAvance, .jeuAvance: L("reglages.avance")
        case .affichage: L("reglages.affichage")
        case .boutons: L("barre.boutons")
        case .touchesPersos: L("raccourcis.allerAUnPerso")
        case .naviguer: L("raccourcis.naviguer")
        case .panneaux: L("raccourcis.panneaux")
        case .copier: L("raccourcis.copier")
        case .fenetres: L("raccourcis.fenetres")
        case .lectureEtTrajets: L("reglages.lectureEtTrajets")
        case .surLeJeu: L("reglages.surLeJeu")
        case .zaaps: L("reglages.zaaps")
        case .lieux: L("reglages.lieux")
        case .pnj: L("reglages.pnj")
        }
    }

    /// Ce que l'entrée dit de plus, en infobulle.
    var aide: String? {
        switch self {
        case .classes: L("classes.icones.aide")
        case .zaaps: L("zaap.liste.aide")
        case .lieux: L("palette.reglages.lieux.aide")
        case .pnj: L("pnj.aide")
        default: nil
        }
    }
}

/// L'onglet montré, et la section ouverte de chacun : changer d'onglet puis revenir retrouve la dernière
/// section vue ; d'autres écrans mènent d'un clic à une section (`SettingsWindowController.show(section:)`).
@MainActor
final class OngletReglages: ObservableObject {
    static let shared = OngletReglages()

    @Published var onglet: OngletSynfus
    @Published private var ouvertes: [SettingsSection: SectionReglages] = [:]

    init(_ onglet: OngletSynfus = .general, section: SectionReglages? = nil) {
        self.onglet = onglet
        if let section { ouvertes[section.onglet] = section }
    }

    /// La section ouverte de l'onglet : la dernière choisie, la première à défaut.
    func section(de onglet: SettingsSection) -> SectionReglages {
        ouvertes[onglet] ?? SectionReglages.de(onglet)[0]
    }

    func ouvrir(_ section: SectionReglages) { ouvertes[section.onglet] = section }

    /// Montre la section, dans son onglet.
    func aller(a section: SectionReglages) {
        ouvrir(section)
        onglet = .propre(section.onglet)
    }
}

/// La page d'un onglet : la liste de ses sections à gauche, la section choisie seule à droite, dans la
/// colonne des réglages. `entete` : ce qui vaut pour tout l'onglet, au-dessus de la liste.
struct PageASections<Contenu: View, Entete: View>: View {
    let onglet: SettingsSection
    let entete: Entete
    let contenu: (SectionReglages) -> Contenu
    @EnvironmentObject private var memoire: OngletReglages

    init(_ onglet: SettingsSection, @ViewBuilder entete: () -> Entete = { EmptyView() },
         @ViewBuilder contenu: @escaping (SectionReglages) -> Contenu) {
        self.onglet = onglet
        self.entete = entete()
        self.contenu = contenu
    }

    var body: some View {
        let section = memoire.section(de: onglet)
        HStack(spacing: 0) {
            ListeDeSections(onglet: onglet, selection: Binding(get: { section }, set: { memoire.ouvrir($0) })) { entete }
            Rectangle().fill(Color.traitSurVerre).frame(width: Jetons.epaisseurFilet)
            PageReglages { contenu(section) }
                .id(section)
        }
    }
}

/// Les sections d'un onglet, en colonne. Un seul groupe à choix unique : Tab y entre, les flèches
/// changent de section. « Avancé » ferme la liste, sous un filet.
private struct ListeDeSections<Entete: View>: View {
    let onglet: SettingsSection
    @Binding var selection: SectionReglages
    let entete: Entete
    @ObservedObject private var prefs = Preferences.shared
    @ObservedObject private var carte = CarteStore.shared
    @ObservedObject private var quetes = QuetesStore.shared

    init(onglet: SettingsSection, selection: Binding<SectionReglages>, @ViewBuilder entete: () -> Entete) {
        self.onglet = onglet
        self._selection = selection
        self.entete = entete()
    }

    var body: some View {
        let sections = SectionReglages.de(onglet)
        VStack(alignment: .leading, spacing: Jetons.espace1) {
            entete
            ForEach(sections.filter { !$0.estAvance }) { ligne($0) }
            if let avance = sections.first(where: \.estAvance) {
                Rectangle().fill(Color.traitSurVerre).frame(height: Jetons.epaisseurFilet)
                    .padding(.vertical, Jetons.espace1)
                ligne(avance)
            }
            Spacer(minLength: 0)
        }
        .padding(Jetons.espace3)
        .frame(width: Jetons.largeurNav + Jetons.espace6)
        .groupeSelection(L("reglages.sections"), selection: $selection, parmi: sections, disposition: .verticale, parent: true)
    }

    private func ligne(_ section: SectionReglages) -> some View {
        let choisie = section == selection
        return Button { selection = section } label: {
            HStack(spacing: Jetons.espace2) {
                Text(section.titre).lineLimit(1)
                Spacer(minLength: Jetons.espace2)
                if let compte = compte(section) {
                    Text(compte)
                        .font(Jetons.typoMeta.font.monospacedDigit())
                        .foregroundStyle(Color.jeton(\.encre2))
                }
            }
            .padding(.horizontal, Jetons.espace3)
            .frame(maxWidth: .infinity, minHeight: Jetons.hauteurControle, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.etat(choisi: choisie, rayon: Jetons.rayon2, nue: true))
        .elementDeGroupe()
        // Le repli s'efface derrière les sections ; choisi, il reprend l'encre du choix.
        .opacity(section.estAvance && !choisie ? Jetons.opaciteDesactive : 1)
        .infobulleSiPresente(section.aide)
        .accessibilityAddTraits(choisie ? .isSelected : [])
    }

    /// Ce qu'une liste de Lieux compte, à droite de son entrée : les zaaps actifs sur les connus, les
    /// lieux, les PNJ.
    private func compte(_ section: SectionReglages) -> String? {
        switch section {
        case .zaaps: "\(prefs.zaapsActifs.count) / \(prefs.zaapsConnus.count)"
        case .lieux: "\(carte.carte.lieux.lazy.filter { !$0.estZaap }.count)"
        case .pnj: quetes.quetes.map { "\($0.pnjs.count)" }
        default: nil
        }
    }
}
