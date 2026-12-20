import CoreGraphics
import Foundation
import Testing
@testable import Synfus

@Suite("Atelier de forgemagie lu")
struct AtelierFMTests {
    private let catalogue = ForgemagieTests.catalogue

    private func lu(_ textes: [DetectionZones.TexteVu]) throws -> AtelierFM {
        try #require(AtelierFM.lire(textes, catalogue: catalogue))
    }

    private func ligne(_ atelier: AtelierFM, _ effet: Int) -> ObjetFM.Ligne? { atelier.objet.ligne(effet) }

    @Test("Le montant du reliquat est séparé du libellé et l’historique contient un autre chiffre")
    func reliquatSepare() throws {
        var textes = FixturesAtelierFM.apresTroisRunes.filter { $0.texte != "reliquat : 0.1" }
        textes.insert(.init(texte: "reliquat : 99", cadre: CGRect(x: 0.4, y: 0.7, width: 0.1, height: 0.02)), at: 0)
        var suivi = SuiviFM()
        suivi.lu(try lu(textes), catalogue: catalogue, sure: true)
        #expect(suivi.atelier?.reliquat == nil)
        #expect(!suivi.lectureComplete)
        textes.append(.init(texte: "0,1", cadre: CGRect(x: 0.43, y: 0.084, width: 0.02, height: 0.02)))
        textes.append(.init(texte: "reliquat :", cadre: CGRect(x: 0.377, y: 0.084, width: 0.05, height: 0.02)))
        let atelier = try lu(textes)
        #expect(atelier.reliquat == 0.1)
    }

    @Test("Seuls les mêmes pixels du même atelier permettent de confirmer sans relire")
    func lectureConfirmee() throws {
        let atelier = try lu(FixturesAtelierFM.apresTroisRunes)
        let lecture = LectureAtelierFM(perso: "A", zone: .entiere, empreinte: 12, atelier: atelier)
        #expect(lecture.identique(perso: "A", zone: .entiere, empreinte: 12))
        #expect(!lecture.identique(perso: "B", zone: .entiere, empreinte: 12))
        #expect(!lecture.identique(perso: "A", zone: .init(atelier.cadreTable), empreinte: 12))
        #expect(!lecture.identique(perso: "A", zone: .entiere, empreinte: nil))
        #expect(!lecture.identique(perso: "A", zone: .entiere, empreinte: 13))
        var suivi = SuiviFM()
        suivi.lu(atelier, catalogue: catalogue)
        #expect(!suivi.confirme)
        suivi.lu(atelier, catalogue: catalogue)
        #expect(suivi.confirme)
        suivi.lu(try lu(FixturesAtelierFM.ecranEntier), catalogue: catalogue)
        #expect(!suivi.confirme)
    }

    @Test("La table qui défile : chaque ligne vue, son jet max à côté")
    func tableQuiDefile() throws {
        let atelier = try lu(FixturesAtelierFM.tableQuiDefile)
        #expect(atelier.reliquat == 0)
        #expect(ligne(atelier, 125) == .init(effet: 125, valeur: 224, max: 150))
        #expect(ligne(atelier, 126) == .init(effet: 126, valeur: 57, max: 60))
        // « 3 46 Sagesse » : l'icône lue « 3 ».
        #expect(ligne(atelier, 124) == .init(effet: 124, valeur: 46, max: 50))
        // « - 7% Critique » : l'icône lue « - ».
        #expect(ligne(atelier, 115) == .init(effet: 115, valeur: 7, max: 7))
        #expect(ligne(atelier, 174) == .init(effet: 174, valeur: 499, max: 500))
        #expect(ligne(atelier, 210) == .init(effet: 210, valeur: 8, max: 8))
        #expect(ligne(atelier, 241) == .init(effet: 241, valeur: 12, max: 12))
        // Son max mal lu n'en fait pas une exo.
        #expect(ligne(atelier, 178) == .init(effet: 178, valeur: 4, max: nil, exo: false))
        #expect(atelier.objet.lignes.count == 14)
        // L'historique, la plus récente en bas.
        #expect(atelier.historique.last == .reliquat(gagne: false))
        #expect(atelier.historique.contains(.ligne(points: -18, nom: "Initiative", pourcent: false)))
    }

    @Test("Une exo n'a ni min ni max")
    func exo() throws {
        let atelier = try lu(FixturesAtelierFM.exoDommagesAuxSorts)
        #expect(ligne(atelier, 125) == .init(effet: 125, valeur: 341, max: 350))
        #expect(ligne(atelier, 2812) == .init(effet: 2812, valeur: 1, max: nil, exo: true))
        #expect(atelier.inconnues.isEmpty)
    }

    @Test("« Маx » en lettres cyrilliques, le reliquat à une décimale")
    func maxCyrillique() throws {
        let atelier = try lu(FixturesAtelierFM.apresTroisRunes)
        #expect(atelier.reliquat == 0.1)
        #expect(ligne(atelier, 125) == .init(effet: 125, valeur: 34, max: 45))
        #expect(ligne(atelier, 174) == .init(effet: 174, valeur: 49, max: 200))
        #expect(ligne(atelier, 158) == .init(effet: 158, valeur: 237, max: 200))
        #expect(atelier.objet.lignes.count == 3)
    }

    @Test("Les cases des runes : la colonne de chaque rang, la rangée de chaque ligne")
    func casesDesRunes() throws {
        let atelier = try lu(FixturesAtelierFM.apresTroisRunes)
        let runes = try #require(atelier.runes)
        // Au milieu des stocks lus : 550, 192, 169 dans la rangée de la Vitalité.
        let pa = try #require(runes.centre(effet: 125, rang: .pa))
        let simple = try #require(runes.centre(effet: 125, rang: .simple))
        let ra = try #require(runes.centre(effet: 158, rang: .ra))
        #expect(abs(pa.x - 0.878) < 0.004)
        #expect(abs(pa.y - 0.2511) < 0.004)
        #expect(abs(simple.x - 0.8331) < 0.004)
        #expect(abs(ra.x - 0.9244) < 0.004)
        #expect(abs(ra.y - 0.3623) < 0.004)
        #expect(runes.centre(effet: 999, rang: .simple) == nil)
    }

    @Test("L'écran entier : suivi de quêtes et infobulle n'entrent pas dans l'atelier")
    func ecranEntier() throws {
        let atelier = try lu(FixturesAtelierFM.ecranEntier)
        #expect(atelier.objet.lignes.map(\.effet) == [125, 158, 174])
        #expect(ligne(atelier, 174) == .init(effet: 174, valeur: 208, max: 200))
        // « 9 190 Pods » : l'icône lue « 9 ».
        #expect(ligne(atelier, 158) == .init(effet: 158, valeur: 190, max: 200))
        #expect(atelier.inconnues.isEmpty)
        #expect(atelier.historique.first == .ligne(points: 9, nom: "Initiative", pourcent: false))
        #expect(atelier.historique.last == .reliquat(gagne: true))
        // Le cadre couvre l'atelier, pas le suivi de quêtes à gauche ni l'inventaire à droite.
        #expect(atelier.cadre.minX > 0.12 && atelier.cadre.maxX < 0.62)
    }

    @Test("Une séance : chaque fusion comptée, sur des lectures confirmées ; un autre objet repart de zéro")
    func seance() {
        func atelier(_ lignes: [ObjetFM.Ligne], _ reliquat: Double = 0) -> AtelierFM {
            AtelierFM(objet: ObjetFM(lignes: lignes), inconnues: [], reliquat: reliquat, historique: [], cadre: .zero, cadreTable: .zero)
        }
        var suivi = SuiviFM()
        /// Deux lectures identiques de suite : une lecture sûre.
        func deuxFois(_ a: AtelierFM) -> FusionFM? {
            suivi.lu(a, catalogue: catalogue)
            return suivi.lu(a, catalogue: catalogue)
        }
        #expect(deuxFois(atelier([.init(effet: 174, valeur: 39, max: 200), .init(effet: 158, valeur: 255, max: 200)])) == nil)
        // Une lecture isolée (animation, chiffre mal lu) ne compte pas.
        suivi.lu(atelier([.init(effet: 174, valeur: 99, max: 200), .init(effet: 158, valeur: 255, max: 200)]), catalogue: catalogue)
        #expect(suivi.comptes.isEmpty)
        let sn = deuxFois(atelier([.init(effet: 174, valeur: 49, max: 200), .init(effet: 158, valeur: 251, max: 200)]))
        #expect(sn?.issue == .succesNeutre)
        let critique = deuxFois(atelier([.init(effet: 174, valeur: 59, max: 200), .init(effet: 158, valeur: 251, max: 200)]))
        #expect(critique?.issue == .succesCritique)
        #expect(suivi.comptes == [.succesNeutre: 1, .succesCritique: 1])
        // Rien de changé : pas de fusion.
        #expect(deuxFois(atelier([.init(effet: 174, valeur: 59, max: 200), .init(effet: 158, valeur: 251, max: 200)])) == nil)
        #expect(suivi.comptes.values.reduce(0, +) == 2)
        // Deux runes entre deux lectures (+40 Initiative) : pas une fusion qu'on sache lire.
        #expect(deuxFois(atelier([.init(effet: 174, valeur: 99, max: 200), .init(effet: 158, valeur: 251, max: 200)])) == nil)
        #expect(suivi.comptes.values.reduce(0, +) == 2)
        // Le max mal lu d'une ligne reste connu : pas une exo.
        _ = deuxFois(atelier([.init(effet: 174, valeur: 59, max: nil, exo: true), .init(effet: 158, valeur: 251, max: 200)]))
        #expect(suivi.atelier?.objet.ligne(174) == .init(effet: 174, valeur: 59, max: 200))
        // Un autre objet : un jet max différent.
        #expect(deuxFois(atelier([.init(effet: 174, valeur: 400, max: 500)])) == nil)
        #expect(suivi.comptes.isEmpty && suivi.derniere == nil)
    }

    @Test("La lecture bornée au cadre de l'atelier garde son historique")
    func lectureBornee() throws {
        let premiere = try lu(FixturesAtelierFM.apresTroisRunes)
        let zone = ForgemagieModele.autour(premiere.cadre)
        // Ce que la capture de la zone aurait montré : les textes dedans, en fractions de la zone.
        let r = zone.rect
        let dedans = FixturesAtelierFM.apresTroisRunes.filter { r.contains($0.cadre) }.map {
            DetectionZones.TexteVu(texte: $0.texte, cadre: CGRect(x: ($0.cadre.minX - r.minX) / r.width, y: ($0.cadre.minY - r.minY) / r.height,
                                                                width: $0.cadre.width / r.width, height: $0.cadre.height / r.height))
        }
        let seconde = try lu(ForgemagieModele.dansLeContenu(dedans, region: zone))
        #expect(seconde.objet == premiere.objet)
        #expect(seconde.historique == premiere.historique)
        #expect(!seconde.historique.isEmpty)
    }

    @Test("Bornée à la table, la lecture garde l'objet, le reliquat et les cases des runes, sans l'historique")
    func lectureTable() throws {
        let premiere = try lu(FixturesAtelierFM.apresTroisRunes)
        let zone = ForgemagieModele.autour(premiere.cadreTable)
        let r = zone.rect
        let dedans = FixturesAtelierFM.apresTroisRunes.filter { r.contains($0.cadre) }.map {
            DetectionZones.TexteVu(texte: $0.texte, cadre: CGRect(x: ($0.cadre.minX - r.minX) / r.width, y: ($0.cadre.minY - r.minY) / r.height,
                                                                width: $0.cadre.width / r.width, height: $0.cadre.height / r.height))
        }
        let seconde = try lu(ForgemagieModele.dansLeContenu(dedans, region: zone))
        #expect(seconde.objet == premiere.objet)
        #expect(seconde.reliquat == premiere.reliquat)
        // Au flottant près : la région aller-retour arrondit.
        let (a, b) = (try #require(seconde.runes), try #require(premiere.runes))
        #expect(zip(a.colonnes, b.colonnes).allSatisfy { abs($0 - $1) < 1e-9 })
        #expect(a.rangees.keys.sorted() == b.rangees.keys.sorted() && a.rangees.allSatisfy { abs($0.value - (b.rangees[$0.key] ?? 0)) < 1e-9 })
        #expect(seconde.historique.isEmpty)
        #expect(zone.largeur < ForgemagieModele.autour(premiere.cadre).largeur)
    }

    @Test("Le clic sur une case de rune la désigne ; à côté, aucune")
    func runeSousLeClic() throws {
        let runes = try #require(try lu(FixturesAtelierFM.apresTroisRunes).runes)
        let pa = try #require(runes.centre(effet: 125, rang: .pa))
        #expect(runes.rune(sous: pa).map { "\($0.effet) \($0.rang)" } == "125 pa")
        let ra = try #require(runes.centre(effet: 174, rang: .ra))
        #expect(runes.rune(sous: CGPoint(x: ra.x + runes.pas * 0.3, y: ra.y)).map { "\($0.effet) \($0.rang)" } == "174 ra")
        // Sur la colonne Modif., ou entre deux rangées éloignées : rien.
        #expect(runes.rune(sous: CGPoint(x: pa.x - 3 * runes.pas, y: pa.y)) == nil)
        #expect(runes.rune(sous: CGPoint(x: pa.x, y: 0.95)) == nil)
    }

    @Test("La région suivante entoure l'atelier lu, bornée au contenu")
    func region() {
        let zone = ForgemagieModele.autour(CGRect(x: 0.02, y: 0.3, width: 0.5, height: 0.6))
        #expect(zone.x == 0 && abs(zone.y - 0.22) < 1e-9 && abs(zone.largeur - 0.6) < 1e-9 && abs(zone.hauteur - 0.76) < 1e-9)
    }

    @Test("Sans en-tête de table, pas d'atelier")
    func absent() {
        #expect(AtelierFM.lire([DetectionZones.TexteVu(texte: "Inventaire", cadre: CGRect(x: 0.5, y: 0.1, width: 0.1, height: 0.02))],
                               catalogue: catalogue) == nil)
    }
}

@Suite("Lecture sûre après un clic dans l'atelier")
struct AttenteClicTests {
    private let catalogue = ForgemagieTests.catalogue

    private func atelier(_ valeur: Int) -> AtelierFM {
        AtelierFM(objet: ObjetFM(lignes: [.init(effet: 125, valeur: valeur, max: 45)]), inconnues: [], reliquat: 0,
                  historique: [], cadre: .zero, cadreTable: .zero)
    }

    private let t0 = Date(timeIntervalSinceReferenceDate: 0)

    private func atelier(_ lignes: [ObjetFM.Ligne], reliquat: Double = 0) -> AtelierFM {
        AtelierFM(objet: ObjetFM(lignes: lignes), inconnues: [], reliquat: reliquat, historique: [], cadre: .zero, cadreTable: .zero)
    }

    @Test("Une fusion : finie à la première lecture retenue qui change")
    func fusion() {
        let attente = SuiviFM.AttenteClic(le: t0, avant: atelier(34))
        // Le jeu n'a pas encore montré la fusion, ou la lecture n'est pas retenue.
        #expect(!attente.lu(atelier(34), sure: true, a: t0.addingTimeInterval(0.1)))
        #expect(!attente.lu(atelier(39), sure: false, a: t0.addingTimeInterval(0.15)))
        #expect(attente.lu(atelier(39), sure: true, a: t0.addingTimeInterval(0.2)))
    }

    @Test("Un clic qui ne fusionne rien : fini quand la lecture reste la même assez longtemps")
    func rienFusionne() {
        let attente = SuiviFM.AttenteClic(le: t0, avant: atelier(34))
        #expect(!attente.lu(atelier(34), sure: true, a: t0.addingTimeInterval(0.3)))
        #expect(attente.lu(atelier(34), sure: true, a: t0.addingTimeInterval(0.7)))
    }

    @Test("Rien de lu : on cesse d'attendre au bout du délai")
    func delai() {
        let attente = SuiviFM.AttenteClic(le: t0, avant: nil)
        #expect(!attente.lu(nil, sure: false, a: t0.addingTimeInterval(1)))
        #expect(attente.lu(nil, sure: false, a: t0.addingTimeInterval(2.5)))
    }

    @Test("Plausible après le clic : la même lecture, ou la rune cliquée passée, les autres lignes au plus égales")
    func plausible() {
        let avant = atelier([.init(effet: 125, valeur: 34, max: 45), .init(effet: 174, valeur: 100, max: 200)])
        let rune = SuiviFM.AttenteClic.Rune(effet: 125, puissance: 5)
        let attente = SuiviFM.AttenteClic(le: t0, avant: avant, rune: rune)
        // Rien encore.
        #expect(attente.plausible(avant, catalogue: catalogue))
        // Succès critique de la rune cliquée, puis succès neutre qui coûte de l'Initiative.
        #expect(attente.plausible(atelier([.init(effet: 125, valeur: 39, max: 45), .init(effet: 174, valeur: 100, max: 200)]), catalogue: catalogue))
        #expect(attente.plausible(atelier([.init(effet: 125, valeur: 39, max: 45), .init(effet: 174, valeur: 90, max: 200)]), catalogue: catalogue))
        // Une autre ligne qui monte : pas la rune cliquée.
        #expect(!attente.plausible(atelier([.init(effet: 125, valeur: 34, max: 45), .init(effet: 174, valeur: 110, max: 200)]), catalogue: catalogue))
        // Un chiffre mal lu (+3 Vitalité) : pas une fusion qu'on sache lire.
        #expect(!attente.plausible(atelier([.init(effet: 125, valeur: 37, max: 45), .init(effet: 174, valeur: 100, max: 200)]), catalogue: catalogue))
        // Un autre objet.
        #expect(!attente.plausible(atelier([.init(effet: 125, valeur: 300, max: 400)]), catalogue: catalogue))
    }

    @Test("Sans atelier d'avant le clic, rien n'est plausible d'emblée")
    func sansAvant() {
        let attente = SuiviFM.AttenteClic(le: t0, avant: nil)
        #expect(!attente.plausible(atelier(34), catalogue: catalogue))
    }
}
