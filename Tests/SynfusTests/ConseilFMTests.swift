import Testing
@testable import Synfus

@Suite("Runes conseillées")
struct ConseilFMTests {
    private let catalogue = ForgemagieTests.catalogue

    private func conseils(_ lignes: [ObjetFM.Ligne], cibles: [Int: Int] = [:], reliquat: Double = 0, mins: [Int: Int] = [:]) -> [ConseilFM.Proposition] {
        ConseilFM.propositions(ConseilFM.Etat(objet: ObjetFM(lignes: lignes), mins: mins, reliquat: reliquat), cibles: cibles, catalogue: catalogue)
    }

    @Test("Loin du max, la grosse rune ; près du max, celle qui comble l'écart sans passer en over")
    func taille() {
        #expect(conseils([.init(effet: 118, valeur: 10, max: 60)]).first?.rune.nom == "Rune Ra Fo")
        #expect(conseils([.init(effet: 118, valeur: 50, max: 60)]).first?.rune.nom == "Rune Ra Fo")
        #expect(conseils([.init(effet: 118, valeur: 57, max: 60)]).first?.rune.nom == "Rune Pa Fo")
        #expect(conseils([.init(effet: 125, valeur: 224, max: 250)]).first?.rune.nom == "Rune Pa Vi")
    }

    @Test("Rien à conseiller à la cible ; une cible au-dessus du max, jusqu'au plafond de la ligne")
    func cibles() {
        #expect(conseils([.init(effet: 118, valeur: 60, max: 60)]).isEmpty)
        #expect(conseils([.init(effet: 118, valeur: 55, max: 60)], cibles: [118: 50]).isEmpty)
        // 95 Force pour 60 : la ligne s'arrête à 101 ; une Ra passerait au-delà, pas une simple.
        let over = conseils([.init(effet: 118, valeur: 95, max: 60)], cibles: [118: 101])
        #expect(!over.isEmpty && !over.contains { $0.rune.nom == "Rune Ra Fo" })
        #expect(over.first?.raisons.contains(.over) == true)
    }

    @Test("Une exo voulue se propose, après les lignes ordinaires à finir")
    func exoVoulue() throws {
        let toutes = conseils([.init(effet: 118, valeur: 40, max: 60)], cibles: [125: 50])
        #expect(toutes.map(\.rune.effet) == [118, 125])
        let exo = try #require(toutes.last)
        #expect(exo.raisons.contains(.exo) && exo.raisons.contains(.enDernier))
        // Les lignes finies, l'exo passe devant.
        #expect(conseils([.init(effet: 118, valeur: 60, max: 60)], cibles: [125: 50]).first?.raisons.contains(.enDernier) == false)
    }

    @Test("Une exo PA : 1,5 % en critique seul")
    func exoLourde() throws {
        let pa = try #require(conseils([.init(effet: 118, valeur: 60, max: 60)], cibles: [111: 1]).first)
        #expect(pa.rune.nom == "Rune Ga Pa")
        #expect(pa.raisons.contains(.exoLourde))
        #expect(pa.issues == .init(critique: 0.015, neutre: 0))
    }

    @Test("Les malus d'abord ; le reliquat couvre la perte d'une rune légère")
    func malusEtReliquat() throws {
        let toutes = conseils([.init(effet: 118, valeur: 30, max: 60), .init(effet: 123, valeur: -5, max: 10)], reliquat: 30)
        let premiere = try #require(toutes.first)
        #expect(premiere.rune.effet == 123)
        #expect(premiere.raisons.contains(.malus))
        #expect(premiere.raisons.contains(.reliquatCouvre))
        // Une proposition par ligne.
        #expect(Set(toutes.map(\.rune.effet)).count == toutes.count)
    }

    @Test("Le palier des 80 % et la rune trop légère se disent")
    func raisons() throws {
        // 45 sur 36–45 : une Vi passe 80 % du jet ; à 224, la Vi simple est à plus de 14 fois sa puissance.
        let vi = try #require(conseils([.init(effet: 125, valeur: 40, max: 45)], mins: [125: 36]).first)
        #expect(vi.raisons.contains(.seuil80))
        let haut = ProbabilitesFM.issues(try #require(catalogue.runes[125]?.first), objet: ObjetFM(lignes: [.init(effet: 125, valeur: 224, max: 250)]),
                                         min: nil, niveau: 200, catalogue: catalogue)
        #expect(haut.critique < 0.05)
    }

    @Test("Une rune qui fait perdre plus qu'elle ne fait monter le dit")
    func perteNette() throws {
        // Force à 99 / 100, la Sagesse parfaite : critique au plancher, l'échec domine.
        let fin = try #require(conseils([.init(effet: 118, valeur: 99, max: 100), .init(effet: 124, valeur: 50, max: 50)]).first)
        #expect(fin.utilite < 0 && fin.raisons.contains(.perteNette))
        // Loin du max, non.
        let debut = try #require(conseils([.init(effet: 118, valeur: 10, max: 100)]).first)
        #expect(debut.utilite > 0 && !debut.raisons.contains(.perteNette))
    }
}
