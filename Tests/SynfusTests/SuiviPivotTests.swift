import Testing
@testable import Synfus

@Suite("Pivot suivi sur le plateau")
struct SuiviPivotTests {
    private typealias Case = GrilleIso.Case

    @Test("Deux relevés de suite sur la même case : elle devient le pivot")
    func confirmation() {
        var suivi = SuiviPivot()
        #expect(suivi.lu(contour: Case(3, 4), pivot: nil) == nil)
        #expect(suivi.lu(contour: Case(3, 4), pivot: nil) == Case(3, 4))
        // Déjà le pivot : rien à refaire.
        #expect(suivi.lu(contour: Case(3, 4), pivot: Case(3, 4)) == nil)
    }

    @Test("Le perso bouge : le pivot reste jusqu'à ce que la nouvelle case se confirme")
    func deplacement() {
        var suivi = SuiviPivot()
        #expect(suivi.lu(contour: Case(3, 4), pivot: Case(3, 4)) == nil)
        #expect(suivi.lu(contour: Case(5, 4), pivot: Case(3, 4)) == nil)
        #expect(suivi.lu(contour: Case(5, 4), pivot: Case(3, 4)) == Case(5, 4))
    }

    @Test("Un liseré vu une seule fois ailleurs ne déplace pas le pivot")
    func lectureIsolee() {
        var suivi = SuiviPivot()
        #expect(suivi.lu(contour: Case(3, 4), pivot: Case(3, 4)) == nil)
        #expect(suivi.lu(contour: Case(8, 1), pivot: Case(3, 4)) == nil)
        #expect(suivi.lu(contour: Case(3, 4), pivot: Case(3, 4)) == nil)
        #expect(suivi.lu(contour: Case(9, 2), pivot: Case(3, 4)) == nil)
    }

    @Test("En marche, le contour disparaît : rien ne change, et la confirmation reprend après")
    func enMarche() {
        var suivi = SuiviPivot()
        #expect(suivi.lu(contour: Case(5, 4), pivot: Case(3, 4)) == nil)
        #expect(suivi.lu(contour: nil, pivot: Case(3, 4)) == nil)
        #expect(suivi.lu(contour: Case(5, 4), pivot: Case(3, 4)) == Case(5, 4))
    }

    @Test("Oubli : une autre grille, un autre tour repart de zéro")
    func oubli() {
        var suivi = SuiviPivot()
        _ = suivi.lu(contour: Case(3, 4), pivot: nil)
        suivi.oublier()
        #expect(suivi.lu(contour: Case(3, 4), pivot: nil) == nil)
    }
}
