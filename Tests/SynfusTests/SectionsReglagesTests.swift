import Testing
@testable import Synfus

/// La structure des onglets : chacun une liste de sections, « Avancé » en dernier.
@MainActor
struct SectionsReglagesTests {
    @Test("Chaque onglet de Synfus a des sections, et « Avancé » ferme sa liste")
    func listes() {
        for onglet in SettingsSection.allCases {
            let sections = SectionReglages.de(onglet)
            #expect(!sections.isEmpty, "\(onglet)")
            #expect(sections.allSatisfy { $0.onglet == onglet })
            #expect(sections.dropLast().allSatisfy { !$0.estAvance }, "\(onglet) : Avancé n'est pas le dernier")
        }
        #expect(SettingsSection.allCases.map { SectionReglages.de($0).count } == [4, 2, 5, 3, 3])
    }

    @Test("La section ouverte est retenue par onglet, la première à défaut")
    func memoire() {
        let memoire = OngletReglages()
        #expect(memoire.section(de: .raccourcis) == .touchesPersos)
        memoire.ouvrir(.copier)
        memoire.ouvrir(.pnj)
        #expect(memoire.section(de: .raccourcis) == .copier)
        #expect(memoire.section(de: .lieux) == .pnj)
        #expect(memoire.section(de: .barre) == .affichage)
        memoire.aller(a: .lectureEtTrajets)
        #expect(memoire.onglet == .propre(.enJeu))
    }
}
