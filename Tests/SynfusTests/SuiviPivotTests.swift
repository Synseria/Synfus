import Testing
@testable import Synfus

@Suite("Pivot suivi sur le plateau")
struct SuiviPivotTests {
    private typealias Case = GrilleIso.Case

    @Test("Deux relevés de suite sur la même case : elle devient le pivot")
    func confirmation() {
        var suivi = SuiviPivot()
        #expect(suivi.lu(contour: Case(3, 4), chevron: nil, pivot: nil, sortArme: false) == nil)
        #expect(suivi.lu(contour: Case(3, 4), chevron: nil, pivot: nil, sortArme: false) == Case(3, 4))
        // Déjà le pivot : rien à refaire.
        #expect(suivi.lu(contour: Case(3, 4), chevron: nil, pivot: Case(3, 4), sortArme: false) == nil)
    }

    @Test("Le perso bouge : le pivot reste jusqu'à trois lectures de la nouvelle case")
    func deplacement() {
        var suivi = SuiviPivot()
        #expect(suivi.lu(contour: Case(3, 4), chevron: nil, pivot: Case(3, 4), sortArme: false) == nil)
        #expect(suivi.lu(contour: Case(5, 4), chevron: nil, pivot: Case(3, 4), sortArme: false) == nil)
        #expect(suivi.lu(contour: Case(5, 4), chevron: nil, pivot: Case(3, 4), sortArme: false) == nil)
        #expect(suivi.lu(contour: Case(5, 4), chevron: nil, pivot: Case(3, 4), sortArme: false) == Case(5, 4))
    }

    @Test("La case voisine lue deux fois puis le perso revu : le pivot ne saute pas")
    func voisineFugace() {
        var suivi = SuiviPivot()
        let joueur = Case(20, 19)
        _ = suivi.lu(contour: nil, chevron: joueur, pivot: joueur, sortArme: true)
        #expect(suivi.lu(contour: nil, chevron: Case(20, 18), pivot: joueur, sortArme: true) == nil)
        #expect(suivi.lu(contour: nil, chevron: Case(20, 18), pivot: joueur, sortArme: true) == nil)
        #expect(suivi.lu(contour: nil, chevron: joueur, pivot: joueur, sortArme: true) == nil)
        #expect(!suivi.enAttente(joueur))
    }

    @Test("Un liseré vu une seule fois ailleurs ne déplace pas le pivot")
    func lectureIsolee() {
        var suivi = SuiviPivot()
        #expect(suivi.lu(contour: Case(3, 4), chevron: nil, pivot: Case(3, 4), sortArme: false) == nil)
        #expect(suivi.lu(contour: Case(8, 1), chevron: nil, pivot: Case(3, 4), sortArme: false) == nil)
        #expect(suivi.lu(contour: Case(3, 4), chevron: nil, pivot: Case(3, 4), sortArme: false) == nil)
        #expect(suivi.lu(contour: Case(9, 2), chevron: nil, pivot: Case(3, 4), sortArme: false) == nil)
    }

    @Test("En marche, le contour disparaît : rien ne change, et la confirmation reprend après")
    func enMarche() {
        var suivi = SuiviPivot()
        #expect(suivi.lu(contour: Case(5, 4), chevron: nil, pivot: Case(3, 4), sortArme: false) == nil)
        #expect(suivi.lu(contour: nil, chevron: nil, pivot: Case(3, 4), sortArme: false) == nil)
        #expect(suivi.lu(contour: Case(5, 4), chevron: nil, pivot: Case(3, 4), sortArme: false) == nil)
        #expect(suivi.lu(contour: Case(5, 4), chevron: nil, pivot: Case(3, 4), sortArme: false) == Case(5, 4))
    }

    @Test("Oubli : une autre grille, un autre tour repart de zéro")
    func oubli() {
        var suivi = SuiviPivot()
        _ = suivi.lu(contour: Case(3, 4), chevron: nil, pivot: nil, sortArme: false)
        suivi.oublier()
        #expect(suivi.lu(contour: Case(3, 4), chevron: nil, pivot: nil, sortArme: false) == nil)
    }

    @Test("Sort armé, puis le temps du lancer : le liseré plein ne compte pas, les chevrons purs si")
    func sortArme() {
        var suivi = SuiviPivot()
        // La case visée, cernée d'un liseré plein : jamais le pivot.
        #expect(suivi.lu(contour: Case(8, 1), chevron: nil, pivot: Case(3, 4), sortArme: true) == nil)
        #expect(suivi.lu(contour: Case(8, 1), chevron: nil, pivot: Case(3, 4), sortArme: true) == nil)
        for _ in 0..<SuiviPivot.relevesApresSort {
            #expect(suivi.lu(contour: Case(8, 1), chevron: nil, pivot: Case(3, 4), sortArme: false) == nil)
        }
        // Puis le contour reprend.
        #expect(suivi.lu(contour: Case(5, 4), chevron: nil, pivot: Case(3, 4), sortArme: false) == nil)
        #expect(suivi.lu(contour: Case(5, 4), chevron: nil, pivot: Case(3, 4), sortArme: false) == nil)
        #expect(suivi.lu(contour: Case(5, 4), chevron: nil, pivot: Case(3, 4), sortArme: false) == Case(5, 4))
    }

    @Test("Déplacé puis sort armé aussitôt : les chevrons du perso déplacent le pivot")
    func chevronsSortArme() {
        var suivi = SuiviPivot()
        #expect(!suivi.enAttente(Case(3, 4)))
        #expect(suivi.lu(contour: Case(8, 1), chevron: Case(5, 4), pivot: Case(3, 4), sortArme: true) == nil)
        #expect(suivi.enAttente(Case(3, 4)))
        #expect(suivi.lu(contour: Case(8, 1), chevron: Case(5, 4), pivot: Case(3, 4), sortArme: true) == nil)
        #expect(suivi.lu(contour: Case(8, 1), chevron: Case(5, 4), pivot: Case(3, 4), sortArme: true) == Case(5, 4))
        #expect(!suivi.enAttente(Case(5, 4)))
    }

    @Test("Les chevrons purs l'emportent sur un contour vu ailleurs")
    func chevronsDAbord() {
        var suivi = SuiviPivot()
        #expect(suivi.lu(contour: Case(8, 1), chevron: Case(5, 4), pivot: Case(3, 4), sortArme: false) == nil)
        #expect(suivi.lu(contour: Case(8, 1), chevron: Case(5, 4), pivot: Case(3, 4), sortArme: false) == nil)
        #expect(suivi.lu(contour: Case(8, 1), chevron: Case(5, 4), pivot: Case(3, 4), sortArme: false) == Case(5, 4))
    }

    @Test("Une marque ancienne ou un liseré de cible ne confirment pas le joueur")
    func marquePerdue() {
        var suivi = SuiviPivot()
        let caseVue = Case(1, 2)
        _ = suivi.lu(contour: caseVue, chevron: nil, pivot: nil, sortArme: false)
        for _ in 0..<SuiviPivot.manquesAvantPerte { _ = suivi.lu(contour: nil, chevron: nil, pivot: nil, sortArme: false) }
        #expect(suivi.lu(contour: caseVue, chevron: nil, pivot: nil, sortArme: false) == nil)
        #expect(suivi.lu(contour: nil, chevron: caseVue, pivot: nil, sortArme: true) == nil)
        #expect(suivi.lu(contour: nil, chevron: caseVue, pivot: nil, sortArme: true) == caseVue)
    }

    @Test("Trois images sans joueur suspendent la visée jusqu'à son retour ou au marquage manuel")
    func perteDuJoueur() {
        let joueur = Case(3, 4)
        var suivi = SuiviPivot()
        _ = suivi.lu(contour: nil, chevron: joueur, pivot: joueur, sortArme: true)
        for _ in 1..<SuiviPivot.manquesAvantPerte {
            _ = suivi.lu(contour: nil, chevron: nil, pivot: joueur, sortArme: true)
            #expect(!suivi.enAttente(joueur))
        }
        _ = suivi.lu(contour: nil, chevron: nil, pivot: joueur, sortArme: true)
        #expect(suivi.enAttente(joueur))
        // Ses chevrons revus sur le pivot : retrouvé sans seconde lecture.
        _ = suivi.lu(contour: nil, chevron: joueur, pivot: joueur, sortArme: true)
        #expect(!suivi.enAttente(joueur))
        _ = suivi.lu(contour: nil, chevron: Case(5, 4), pivot: joueur, sortArme: true)
        suivi.oublier()
        #expect(!suivi.enAttente(joueur))
    }

    @Test("Perso immobile dont la marque clignote : le cercle reste ; un liseré sur le pivot ne le retrouve pas")
    func marqueQuiClignote() {
        let joueur = Case(3, 4)
        var suivi = SuiviPivot()
        for _ in 0..<5 {
            _ = suivi.lu(contour: nil, chevron: joueur, pivot: joueur, sortArme: false)
            _ = suivi.lu(contour: nil, chevron: nil, pivot: joueur, sortArme: false)
            _ = suivi.lu(contour: nil, chevron: nil, pivot: joueur, sortArme: false)
            #expect(!suivi.enAttente(joueur))
        }
        for _ in 0..<SuiviPivot.manquesAvantPerte { _ = suivi.lu(contour: nil, chevron: nil, pivot: joueur, sortArme: false) }
        _ = suivi.lu(contour: joueur, chevron: nil, pivot: joueur, sortArme: false)
        #expect(suivi.enAttente(joueur))
    }
}
