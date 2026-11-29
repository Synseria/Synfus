import Testing
@testable import Synfus

@Suite("Pivot suivi sur le plateau")
struct SuiviPivotTests {
    private typealias Case = GrilleIso.Case

    @Test("Deux relevés de suite sur la même case : elle devient le pivot")
    func confirmation() {
        var suivi = SuiviPivot()
        #expect(suivi.lu(contour: Case(3, 4), pivot: nil, sortArme: false) == nil)
        #expect(suivi.lu(contour: Case(3, 4), pivot: nil, sortArme: false) == Case(3, 4))
        // Déjà le pivot : rien à refaire.
        #expect(suivi.lu(contour: Case(3, 4), pivot: Case(3, 4), sortArme: false) == nil)
    }

    @Test("Le perso bouge : le pivot reste jusqu'à ce que la nouvelle case se confirme")
    func deplacement() {
        var suivi = SuiviPivot()
        #expect(suivi.lu(contour: Case(3, 4), pivot: Case(3, 4), sortArme: false) == nil)
        #expect(suivi.lu(contour: Case(5, 4), pivot: Case(3, 4), sortArme: false) == nil)
        #expect(suivi.lu(contour: Case(5, 4), pivot: Case(3, 4), sortArme: false) == Case(5, 4))
    }

    @Test("Un liseré vu une seule fois ailleurs ne déplace pas le pivot")
    func lectureIsolee() {
        var suivi = SuiviPivot()
        #expect(suivi.lu(contour: Case(3, 4), pivot: Case(3, 4), sortArme: false) == nil)
        #expect(suivi.lu(contour: Case(8, 1), pivot: Case(3, 4), sortArme: false) == nil)
        #expect(suivi.lu(contour: Case(3, 4), pivot: Case(3, 4), sortArme: false) == nil)
        #expect(suivi.lu(contour: Case(9, 2), pivot: Case(3, 4), sortArme: false) == nil)
    }

    @Test("En marche, le contour disparaît : rien ne change, et la confirmation reprend après")
    func enMarche() {
        var suivi = SuiviPivot()
        #expect(suivi.lu(contour: Case(5, 4), pivot: Case(3, 4), sortArme: false) == nil)
        #expect(suivi.lu(contour: nil, pivot: Case(3, 4), sortArme: false) == nil)
        #expect(suivi.lu(contour: Case(5, 4), pivot: Case(3, 4), sortArme: false) == Case(5, 4))
    }

    @Test("Oubli : une autre grille, un autre tour repart de zéro")
    func oubli() {
        var suivi = SuiviPivot()
        _ = suivi.lu(contour: Case(3, 4), pivot: nil, sortArme: false)
        suivi.oublier()
        #expect(suivi.lu(contour: Case(3, 4), pivot: nil, sortArme: false) == nil)
    }

    @Test("Sort armé, puis le temps du lancer : la case visée cernée ne devient jamais le pivot")
    func sortArme() {
        var suivi = SuiviPivot()
        #expect(suivi.lu(contour: Case(8, 1), pivot: Case(3, 4), sortArme: true) == nil)
        #expect(suivi.lu(contour: Case(8, 1), pivot: Case(3, 4), sortArme: true) == nil)
        // Désarmé : le liseré de la cible reste quelques relevés, ignorés.
        for _ in 0..<SuiviPivot.relevesApresSort {
            #expect(suivi.lu(contour: Case(8, 1), pivot: Case(3, 4), sortArme: false) == nil)
        }
        // Puis la confirmation reprend, depuis zéro.
        #expect(suivi.lu(contour: Case(5, 4), pivot: Case(3, 4), sortArme: false) == nil)
        #expect(suivi.lu(contour: Case(5, 4), pivot: Case(3, 4), sortArme: false) == Case(5, 4))
    }

    @Test("Une case vue avant d'armer un sort ne se confirme pas après")
    func vueAvantLeSort() {
        var suivi = SuiviPivot()
        #expect(suivi.lu(contour: Case(5, 4), pivot: Case(3, 4), sortArme: false) == nil)
        #expect(suivi.lu(contour: nil, pivot: Case(3, 4), sortArme: true) == nil)
        for _ in 0..<SuiviPivot.relevesApresSort {
            _ = suivi.lu(contour: nil, pivot: Case(3, 4), sortArme: false)
        }
        #expect(suivi.lu(contour: Case(5, 4), pivot: Case(3, 4), sortArme: false) == nil)
    }
}
