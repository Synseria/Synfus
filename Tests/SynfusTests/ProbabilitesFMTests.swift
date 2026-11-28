import Testing
@testable import Synfus

@Suite("Chances d'une rune (modèle DoFocus) et difficulté du jet")
struct ProbabilitesFMTests {
    private let catalogue = ForgemagieTests.catalogue

    private func rune(_ effet: Int, _ rang: CatalogueFM.Rang = .simple) throws -> CatalogueFM.Rune {
        try #require(catalogue.runes[effet]?.first { $0.rang == rang })
    }

    private func pres(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.006 }

    @Test("Les exemples DoFocus : sous 80 %, au-delà, et l'objet bas niveau")
    func exemples() throws {
        // Une Fo sur une Force à 10 / 100, la Sagesse (autre ligne) à moitié : q = 0,5.
        let objet = ObjetFM(lignes: [.init(effet: 118, valeur: 10, max: 100), .init(effet: 124, valeur: 25, max: 50)])
        let sous = ProbabilitesFM.issues(try rune(118), objet: objet, min: 0, niveau: 200, catalogue: catalogue)
        #expect(pres(sous.critique, 0.475) && pres(sous.neutre, 0.5) && pres(sous.echec, 0.025))
        // Au-delà de 80 %, une Ra Fo à sa taille (85 < 14 × 10) : d = 50. Une Fo simple y serait trop légère.
        let haut = ObjetFM(lignes: [.init(effet: 118, valeur: 85, max: 100), .init(effet: 124, valeur: 25, max: 50)])
        let au = ProbabilitesFM.issues(try rune(118, .ra), objet: haut, min: 0, niveau: 200, catalogue: catalogue)
        #expect(ProbabilitesFM.issues(try rune(118), objet: haut, min: 0, niveau: 200, catalogue: catalogue).critique == 0.02)
        #expect(pres(au.critique, 0.25) && pres(au.neutre, 0.5) && pres(au.echec, 0.25))
        // Niveau 150 : d = −7 → 53,5 % ; niveau 90 : d = −22 → 61 %.
        #expect(pres(ProbabilitesFM.issues(try rune(118), objet: objet, min: 0, niveau: 150, catalogue: catalogue).critique, 0.535))
        #expect(pres(ProbabilitesFM.issues(try rune(118), objet: objet, min: 0, niveau: 90, catalogue: catalogue).critique, 0.61))
    }

    @Test("Qualité : la part du max des autres lignes ; 1 avec une exo PA")
    func qualite() {
        let objet = ObjetFM(lignes: [.init(effet: 118, valeur: 10, max: 100), .init(effet: 124, valeur: 50, max: 50),
                                     .init(effet: 125, valeur: 0, max: 100)])
        // Sagesse 50 / 50 (poids 3) et Vitalité 0 / 100 (poids 0,2) : 150 / 170.
        #expect(abs(ProbabilitesFM.qualite(objet, sauf: 118, catalogue: catalogue) - 150.0 / 170) < 1e-9)
        var exoPA = objet
        exoPA.lignes.append(.init(effet: 111, valeur: 1, max: nil, exo: true))
        #expect(ProbabilitesFM.qualite(exoPA, sauf: 118, catalogue: catalogue) == 1)
    }

    @Test("Ligne fixe (min = max) : pas de palier, le repassage d'un PA à 17,5 % sur un objet parfait")
    func repassage() throws {
        let objet = ObjetFM(lignes: [.init(effet: 111, valeur: 0, max: 1), .init(effet: 118, valeur: 100, max: 100)])
        let issues = ProbabilitesFM.issues(try rune(111), objet: objet, min: 1, niveau: 200, catalogue: catalogue)
        #expect(pres(issues.critique, 0.175))
    }

    @Test("Over : le terme d'over remplace le palier ; le neutre suit sa courbe")
    func over() throws {
        // Force 100 / 100, q = 0,9 (Sagesse 45 / 50) : une Fo en over d'un point.
        let objet = ObjetFM(lignes: [.init(effet: 118, valeur: 100, max: 100), .init(effet: 124, valeur: 45, max: 50)])
        let issues = ProbabilitesFM.issues(try rune(118), objet: objet, min: 0, niveau: 200, catalogue: catalogue)
        // d = 5 + 4 × 1 × (100 − 14) + 60 × 0,9¹² + 65 + 4 : le plancher de 2 %.
        #expect(pres(issues.critique, 0.02))
        #expect(issues.neutre >= 0.05)
    }

    @Test("Exo légère : passe surtout en neutre ; au-delà de 25 de poids, 1 % de critique seul")
    func exoLegere() throws {
        let vide = ObjetFM(lignes: [])
        let vi = ProbabilitesFM.issues(try rune(125), objet: vide, min: nil, niveau: 200, catalogue: catalogue)
        #expect(vi.critique < vi.neutre)
        let lourde = ObjetFM(lignes: [.init(effet: 118, valeur: 30, max: nil, exo: true)])
        #expect(ProbabilitesFM.issues(try rune(118), objet: lourde, min: nil, niveau: 200, catalogue: catalogue) == .init(critique: 0.01, neutre: 0))
    }

    @Test("Plafond d'une ligne : son max, ou 101 de poids")
    func plafond() {
        #expect(ProbabilitesFM.plafondLigne(max: 250, poids: 0.2) == 505)
        #expect(ProbabilitesFM.plafondLigne(max: 600, poids: 0.2) == 600)
        #expect(ProbabilitesFM.plafondLigne(max: 0, poids: 100) == 1)
        #expect(ProbabilitesFM.plafondLigne(max: nil, poids: 1) == nil)
    }

    @Test("Difficulté : atteinte, estimée et reproductible, impossible au-delà d'un plafond")
    func difficulte() {
        let etat = ConseilFM.Etat(objet: ObjetFM(lignes: [.init(effet: 118, valeur: 40, max: 60), .init(effet: 124, valeur: 20, max: 30)]),
                                  mins: [118: 41, 124: 21])
        #expect(DifficulteFM.estimer(etat, cibles: [118: 40, 124: 20], catalogue: catalogue).verdict == .atteinte)
        let facile = DifficulteFM.estimer(etat, cibles: [124: 20], catalogue: catalogue)
        #expect(facile == DifficulteFM.estimer(etat, cibles: [124: 20], catalogue: catalogue))
        guard case .estimee(let mediane, let p90) = facile.verdict else { Issue.record("\(facile)"); return }
        #expect(mediane >= 2 && p90 >= mediane)
        #expect((1...99).contains(facile.pourcent))
        // Un over plus lourd : plus difficile.
        let over = DifficulteFM.estimer(etat, cibles: [124: 20, 118: 80], catalogue: catalogue)
        #expect(over.pourcent > facile.pourcent)
        // Force au-delà de 101, ou une exo PA et un over de 10 Force sur l'objet : impossible.
        #expect(DifficulteFM.estimer(etat, cibles: [118: 102], catalogue: catalogue).verdict == .impossible(effet: 118))
        #expect(DifficulteFM.estimer(etat, cibles: [111: 1, 118: 70], catalogue: catalogue).verdict == .impossible(effet: nil))
    }

    @Test("Le hasard : reproductible, et dans [0, 1[")
    func hasard() {
        var a = Hasard(graine: 7), b = Hasard(graine: 7)
        let tirages = (0..<100).map { _ in a.uniforme() }
        #expect(tirages == (0..<100).map { _ in b.uniforme() })
        #expect(tirages.allSatisfy { (0..<1).contains($0) })
        #expect(a.choisir(["x", "y"], poids: [0, 1]) == "y")
        #expect(a.choisir(["x"], poids: [0]) == nil)
    }
}
