import AppKit
import SwiftUI
import SynseriaDesign

/// Les onglets propres à Synfus, dans l'ordre de leur barre ; Général et Thème, communs, la trousse les
/// range après eux (`CadreDesReglages`). Chacun a sa liste de sections à gauche (`SectionReglages`).
enum SettingsSection: String, CaseIterable, Identifiable {
    case personnages, barre, raccourcis
    case enJeu, lieux

    var id: String { rawValue }

    var label: String {
        switch self {
        case .personnages: return L("reglages.personnages")
        case .barre: return L("reglages.barre")
        case .raccourcis: return L("reglages.raccourcis")
        case .enJeu: return L("reglages.enJeu")
        case .lieux: return L("reglages.lieux")
        }
    }

    var icon: String {
        switch self {
        case .personnages: return "person.2.fill"
        case .barre: return "line.3.horizontal"
        case .raccourcis: return "keyboard.fill"
        case .enJeu: return "gamecontroller.fill"
        case .lieux: return "map.fill"
        }
    }
}

/// Un onglet de la fenêtre : ceux de Synfus, puis Général et Thème.
typealias OngletSynfus = OngletDesReglages<SettingsSection>

/// La fenêtre des réglages, celle de toutes les apps Synseria (`CadreDesReglages`) : l'en-tête en verre et
/// ses onglets, puis le volet sur sa plaque. Synfus n'y met que ses volets et ses mots.
struct SettingsView: View {
    @ObservedObject private var onglet: OngletReglages
    @ObservedObject private var prefs = Preferences.shared
    private let hauteur: CGFloat?

    /// `hauteur` : les captures, hors fenêtre, fixent la leur ; dans la fenêtre, la vue la remplit.
    init(onglet: OngletReglages = .shared, hauteur: CGFloat? = nil) {
        self.onglet = onglet
        self.hauteur = hauteur
    }

    /// Les mots communs, dans la langue où Synfus s'affiche.
    static var libelles: Jetons.LibellesDesReglages { .langue(L10n.courante.langue.rawValue) }

    var body: some View {
        CadreDesReglages(propres: SettingsSection.allCases.map { .init(valeur: $0, libelle: $0.label, symbole: $0.icon) },
                         selection: $onglet.onglet, theme: $prefs.themeDeLApp, libelles: Self.libelles,
                         libellesDuTheme: .synfus, colonne: Jetons.largeurColonne) {
            GeneralSettings()
        } volet: { section in
            switch section {
            case .personnages: CharactersSettings()
            case .barre: BarreSettings()
            case .raccourcis: ShortcutsSettings()
            case .enJeu: EnJeuSettings()
            case .lieux: LieuxSettings()
            }
        }
        .environmentObject(onglet)
        .frame(width: hauteur == nil ? nil : FenetreDeReglages.taille.width, height: hauteur)
    }
}
