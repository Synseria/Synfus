import Testing
@testable import Synfus

@Suite("Pivot suivi sur le plateau")
struct SuiviPivotTests {
    private typealias Case = GrilleIso.Case

    @Test("Deux relevés de suite sur la même case : elle devient le pivot")
    func confirmation() {
        var suivi = SuiviPivot()
        #expect(suivi.lu(contour: Case(3, 4), sortPrepare: false, pivot: nil) == .rien)
        #expect(suivi.lu(contour: Case(3, 4), sortPrepare: false, pivot: nil) == .marquer(Case(3, 4)))
    }

    @Test("Le perso bouge : l'ancien pivot s'oublie au premier relevé ailleurs, le nouveau se confirme au second")
    func deplacement() {
        var suivi = SuiviPivot()
        #expect(suivi.lu(contour: Case(3, 4), sortPrepare: false, pivot: Case(3, 4)) == .rien)
        #expect(suivi.lu(contour: Case(5, 4), sortPrepare: false, pivot: Case(3, 4)) == .oublier)
        #expect(suivi.lu(contour: Case(5, 4), sortPrepare: false, pivot: nil) == .marquer(Case(5, 4)))
    }

    @Test("En marche, le contour disparaît : rien ne change")
    func enMarche() {
        var suivi = SuiviPivot()
        #expect(suivi.lu(contour: nil, sortPrepare: false, pivot: Case(3, 4)) == .rien)
        #expect(suivi.lu(contour: nil, sortPrepare: false, pivot: nil) == .rien)
    }

    @Test("Sort préparé juste après l'arrivée : la dernière case vue devient le pivot")
    func sortApresArrivee() {
        var suivi = SuiviPivot()
        #expect(suivi.lu(contour: Case(5, 4), sortPrepare: false, pivot: Case(3, 4)) == .oublier)
        #expect(suivi.lu(contour: nil, sortPrepare: true, pivot: nil) == .marquer(Case(5, 4)))
        #expect(suivi.lu(contour: nil, sortPrepare: true, pivot: Case(5, 4)) == .rien)
    }

    @Test("Sort préparé sans case vue : rien à reprendre")
    func sortSansCaseVue() {
        var suivi = SuiviPivot()
        #expect(suivi.lu(contour: Case(1, 1), sortPrepare: true, pivot: nil) == .rien)
    }

    @Test("Oubli : une autre grille repart de zéro")
    func oubli() {
        var suivi = SuiviPivot()
        _ = suivi.lu(contour: Case(3, 4), sortPrepare: false, pivot: nil)
        suivi.oublier()
        #expect(suivi.lu(contour: Case(3, 4), sortPrepare: false, pivot: nil) == .rien)
    }
}
