import CoreGraphics
import Foundation
import Testing
@testable import Synfus

@Suite("Objet reconnu sur l'atelier")
struct ObjetConnuTests {
    private let catalogue = ForgemagieTests.catalogue
    private typealias R = ObjetConnu.Reponse

    /// Les Ailes en bois améliorées (DofusDB, objet 8919) : Vitalité 36–45, Initiative et Pods 151–200.
    private var ailes: ObjetConnu {
        ObjetConnu(R(id: 8919, name: ["fr": "Ailes en bois améliorées", "en": "Improved Wooden Wings", "de": "Flügel"],
                     level: 30, iconId: 17022,
                     effects: [.init(effectId: 125, from: 36, to: 45), .init(effectId: 174, from: 151, to: 200),
                               .init(effectId: 158, from: 151, to: 200)]), catalogue: catalogue)
    }

    /// Un rival qui partage la ligne de Vitalité.
    private var rival: ObjetConnu {
        ObjetConnu(R(id: 712, name: ["fr": "Gulliver"], level: 60, iconId: nil,
                     effects: [.init(effectId: 125, from: 36, to: 45), .init(effectId: 118, from: 20, to: 30),
                               .init(effectId: 2, from: 10, to: 15)]), catalogue: catalogue)
    }

    private func lu(_ textes: [DetectionZones.TexteVu]) throws -> AtelierFM {
        try #require(AtelierFM.lire(textes, catalogue: catalogue))
    }

    @Test("Tiré de DofusDB : les jets des effets à rune, les noms en fr, en, es")
    func depuisDofusDB() {
        #expect(ailes.jets == [.init(effet: 125, min: 36, max: 45), .init(effet: 174, min: 151, max: 200),
                               .init(effet: 158, min: 151, max: 200)])
        #expect(ailes.noms.keys.sorted() == ["en", "fr"])
        #expect(ailes.nom("es") == "Ailes en bois améliorées")
        // Les dommages d'une arme (effet 2, sans rune) ne sont pas des jets.
        #expect(rival.jet(2) == nil)
    }

    @Test("Un malus se lit en négatif par l'effet opposé ; une valeur fixe a ses deux bornes égales")
    func malusEtFixe() {
        let effets = [CatalogueFM.EffetDofusDB(id: 123, effectPowerRate: 1, description: ["fr": "#1{{~1~2 à }}#2 Chance"],
                                               characteristic: 13, oppositeId: 152),
                      CatalogueFM.EffetDofusDB(id: 111, effectPowerRate: 100, description: ["fr": "#1{{~1~2 à }}#2 PA"],
                                               characteristic: 1, oppositeId: 168)]
        let runes = [CatalogueFM.ObjetDofusDB(name: ["fr": "Rune Cha"], effects: [.init(effectId: 123, from: 1)]),
                     CatalogueFM.ObjetDofusDB(name: ["fr": "Rune Ga Pa"], effects: [.init(effectId: 111, from: 1)])]
        let petit = CatalogueFM(effets: effets, runes: runes)
        let objet = ObjetConnu(R(id: 1, name: nil, level: 200, iconId: nil,
                                 effects: [.init(effectId: 152, from: 5, to: 10), .init(effectId: 111, from: 1, to: 0)]),
                               catalogue: petit)
        #expect(objet.jets == [.init(effet: 123, min: -10, max: -5), .init(effet: 111, min: 1, max: 1)])
        #expect(ObjetConnu.correspond(objet.jets[0], .init(effet: 123, min: -5, max: -10)))
    }

    @Test("Reconnu sur trois captures : les Ailes, pas le rival qui partage la Vitalité")
    func surCaptures() throws {
        for textes in [FixturesAtelierFM.ecranEntier, FixturesAtelierFM.apresTroisRunes] {
            let lues = try lu(textes).lignesLues
            #expect(lues.count == 3)
            #expect(ObjetConnu.reconnaitre(lues, parmi: [rival, ailes]) == ailes)
        }
    }

    @Test("Sur les Ailes lues, le conseil suit le jet parfait puis les objectifs du joueur")
    func conseilSurAiles() throws {
        let atelier = try lu(FixturesAtelierFM.apresTroisRunes)
        let objet = try #require(ObjetConnu.reconnaitre(atelier.lignesLues, parmi: [rival, ailes]))
        let etat = ConseilFM.Etat(objet: atelier.objet, mins: atelier.mins, reliquat: try #require(atelier.reliquat), niveau: objet.niveau)
        let parfait = ConseilFM.propositions(etat, cibles: [:], catalogue: catalogue)
        #expect(Set(parfait.map { $0.rune.effet }) == [125, 174])
        let cible = ConseilFM.propositions(etat, cibles: [174: 49], catalogue: catalogue)
        #expect(cible.map { $0.rune.effet } == [125])
        #expect(ConseilFM.propositions(etat, cibles: [174: 49, 125: 34], catalogue: catalogue).isEmpty)
    }

    @Test("Un min mal lu sur trois lignes est toléré ; deux objets qui conviennent autant, aucun")
    func tolerance() {
        let lues: [ObjetConnu.LigneLue] = [.init(effet: 125, min: 36, max: 45), .init(effet: 174, min: 157, max: 200),
                                           .init(effet: 158, min: 151, max: 200)]
        #expect(ObjetConnu.reconnaitre(lues, parmi: [ailes]) == ailes)
        let jumeau = ObjetConnu(id: 9999, noms: [:], niveau: 30, icone: nil, jets: ailes.jets)
        #expect(ObjetConnu.reconnaitre(lues, parmi: [ailes, jumeau]) == nil)
        // Une seule ligne lue, partagée : rien de sûr.
        #expect(ObjetConnu.reconnaitre([.init(effet: 125, min: 36, max: 45)], parmi: [ailes, rival]) == nil)
    }

    @Test("Contredit : toutes les lignes sur une ou deux, deux au moins au-delà")
    func contredit() {
        #expect(!ailes.contreditPar([.init(effet: 125, min: 36, max: 45), .init(effet: 174, min: 15, max: 200)]))
        #expect(ailes.contreditPar([.init(effet: 125, min: 300, max: 400)]))
        #expect(ailes.contreditPar([.init(effet: 125, min: 300, max: 400), .init(effet: 118, min: 20, max: 30),
                                    .init(effet: 158, min: 151, max: 200)]))
    }

    @Test("Séance : l'objet reconnu donne ses bornes, et les lignes sorties de la vue gardent leur valeur")
    func lignesHorsDeLaVue() {
        func atelier(_ lignes: [ObjetFM.Ligne], mins: [Int: Int] = [:]) -> AtelierFM {
            AtelierFM(objet: ObjetFM(lignes: lignes), inconnues: [], mins: mins, reliquat: 0, historique: [], cadre: .zero, cadreTable: .zero)
        }
        var suivi = SuiviFM()
        suivi.lu(atelier([.init(effet: 125, valeur: 40, max: 4), .init(effet: 174, valeur: 180, max: 200)],
                         mins: [125: 36, 174: 151]), catalogue: catalogue, sure: true)
        suivi.reconnu(ailes)
        #expect(!suivi.lectureComplete)
        #expect(suivi.jetsJamaisVus == [.init(effet: 158, min: 151, max: 200)])
        // La table défile : la Vitalité sort de la vue, les Pods y entrent ; un max mal lu est corrigé.
        suivi.lu(atelier([.init(effet: 174, valeur: 180, max: 20), .init(effet: 158, valeur: 160, max: 200)],
                         mins: [174: 151, 158: 151]), catalogue: catalogue, sure: true)
        #expect(suivi.atelier?.objet.lignes == [.init(effet: 125, valeur: 40, max: 45), .init(effet: 158, valeur: 160, max: 200),
                                               .init(effet: 174, valeur: 180, max: 200)])
        #expect(suivi.lectureComplete)
        #expect(suivi.jetsJamaisVus.isEmpty)
        #expect(suivi.comptes.isEmpty)
        // Un autre objet sur l'atelier : tout repart de zéro.
        let objet = suivi.objet
        suivi.lu(atelier([.init(effet: 118, valeur: 25, max: 30), .init(effet: 125, valeur: 300, max: 400)],
                         mins: [118: 20, 125: 300]), catalogue: catalogue, sure: true)
        #expect(suivi.objetConnu == nil && suivi.objet == objet + 1)
        #expect(suivi.atelier?.objet.lignes.count == 2)
    }

    @Test("La requête : les lignes positives les plus lourdes, par caractéristique et bornes")
    func requete() throws {
        let effets = [CatalogueFM.EffetDofusDB(id: 125, effectPowerRate: 0.2, description: ["fr": "#1{{~1~2 à }}#2 Vitalité"],
                                               characteristic: 11),
                      CatalogueFM.EffetDofusDB(id: 174, effectPowerRate: 0.1, description: ["fr": "#1{{~1~2 à }}#2 Initiative"],
                                               characteristic: 44),
                      CatalogueFM.EffetDofusDB(id: 111, effectPowerRate: 100, description: ["fr": "#1{{~1~2 à }}#2 PA"],
                                               characteristic: 1)]
        let petit = CatalogueFM(effets: effets, runes: [])
        let lues: [ObjetConnu.LigneLue] = [.init(effet: 125, min: 36, max: 45), .init(effet: 174, min: 151, max: 200),
                                           .init(effet: 111, min: 1, max: 1), .init(effet: 999, min: 1, max: 2)]
        let requete = try #require(ObjetsConnusDofusDB.requete(lues, catalogue: petit))
        // PA (100) puis Initiative (20) puis Vitalité (9) ; l'effet inconnu ne compte pas ; PA fixe : pas de `to`.
        #expect(requete.filtres.map { "\($0.name)=\($0.value ?? "")" } == [
            "$and[0][effects][$elemMatch][characteristic]=1", "$and[0][effects][$elemMatch][from]=1",
            "$and[1][effects][$elemMatch][characteristic]=44", "$and[1][effects][$elemMatch][from]=151",
            "$and[1][effects][$elemMatch][to]=200",
            "$and[2][effects][$elemMatch][characteristic]=11", "$and[2][effects][$elemMatch][from]=36",
            "$and[2][effects][$elemMatch][to]=45"])
        #expect(requete.cle == "11:36-45 1:1-1 44:151-200")
        let replis = requete.replis(catalogue: petit)
        #expect(Set(replis.map(\.cle)) == ["11:36-45 44:151-200", "11:36-45 1:1-1", "1:1-1 44:151-200"])
        #expect(replis.allSatisfy { $0.replis(catalogue: petit).isEmpty })
        // Un malus seul : rien à demander.
        #expect(ObjetsConnusDofusDB.requete([.init(effet: 125, min: -10, max: -5)], catalogue: petit) == nil)
    }

    @Test("Épingler : un exemplaire par objet, le dernier en tête ; ses cibles suivent")
    func epingler() {
        var liste = ObjetFMEpingle.basculer(rival, cibles: [:], dans: [])
        liste = ObjetFMEpingle.basculer(ailes, cibles: [125: 50], dans: liste)
        #expect(liste.map(\.objet.id) == [8919, 712])
        liste = ObjetFMEpingle.cibles([125: 55], de: 8919, dans: liste)
        #expect(liste.first?.cibles == [125: 55])
        #expect(ObjetFMEpingle.cibles([125: 60], de: 1, dans: liste) == liste)
        #expect(ObjetFMEpingle.basculer(ailes, cibles: [:], dans: liste).map(\.objet.id) == [712])
    }

    /// `SYNFUS_RESEAU=1` : la reconnaissance par DofusDB, en vrai, sur une capture.
    @Test("Reconnu par DofusDB sur une capture", .enabled(if: ProcessInfo.processInfo.environment["SYNFUS_RESEAU"] != nil))
    func parDofusDB() async throws {
        var gardees = CatalogueFMDofusDB.gardees()
        if gardees?.aCompleter ?? true { gardees = try await CatalogueFMDofusDB.telecharger() }
        let vrai = try #require(gardees).catalogue
        let lues = try #require(AtelierFM.lire(FixturesAtelierFM.apresTroisRunes, catalogue: vrai)).lignesLues
        let requete = try #require(ObjetsConnusDofusDB.requete(lues, catalogue: vrai))
        let candidats = try await ObjetsConnusDofusDB.candidats(requete, catalogue: vrai)
        let objet = try #require(ObjetConnu.reconnaitre(lues, parmi: candidats))
        Sortie.dire("\(objet.nom("fr")) niveau \(objet.niveau), \(candidats.count) candidat(s), icônes \(vrai.icones.count)")
        #expect(objet.id == 8919)
        let erreur = lues.map { ligne in
            ligne.effet == 174 ? ObjetConnu.LigneLue(effet: 174, min: 157, max: 200) : ligne
        }
        let incertaine = try #require(ObjetsConnusDofusDB.requete(erreur, catalogue: vrai))
        let possibles = try await ObjetsConnusDofusDB.candidats(incertaine, catalogue: vrai)
        #expect(ObjetConnu.reconnaitre(erreur, parmi: possibles)?.id == 8919)
        #expect(vrai.icone(125)?.absoluteString == "https://dofusdb.fr/icons/characteristics/tx_vitality.png")
        // Les exos lourdes : PA, PM, PO.
        #expect(ProbabilitesFM.exosLourdes.map { vrai.effets[$0]?.nom ?? "?" }.sorted() == ["PA", "PM", "Portée"])
    }

    @Test("Après un clic, la table défilée se compare complétée : « Lecture… » ne tombe pas trop tôt")
    func attenteSurTableDefilee() {
        func atelier(_ lignes: [ObjetFM.Ligne], mins: [Int: Int]) -> AtelierFM {
            AtelierFM(objet: ObjetFM(lignes: lignes), inconnues: [], mins: mins, reliquat: 0, historique: [], cadre: .zero, cadreTable: .zero)
        }
        var suivi = SuiviFM()
        suivi.lu(atelier([.init(effet: 125, valeur: 40, max: 45), .init(effet: 174, valeur: 180, max: 200)], mins: [125: 36, 174: 151]),
                 catalogue: catalogue, sure: true)
        suivi.reconnu(ailes)
        let t0 = Date(timeIntervalSinceReferenceDate: 0)
        let attente = SuiviFM.AttenteClic(le: t0, avant: suivi.atelier)
        // La Vitalité est sortie de la vue, rien n'a fusionné : brute, la lecture différerait.
        let brute = atelier([.init(effet: 174, valeur: 180, max: 200)], mins: [174: 151])
        #expect(attente.lu(brute, sure: true, a: t0.addingTimeInterval(0.1)))
        #expect(!attente.lu(suivi.completer(brute), sure: true, a: t0.addingTimeInterval(0.1)))
        #expect(attente.plausible(suivi.completer(brute), catalogue: catalogue))
    }

    @Test("Une cible sur une ligne pas encore lue n'est ni conseillée ni une exo")
    func cibleHorsDeLaVue() throws {
        var suivi = SuiviFM()
        suivi.lu(AtelierFM(objet: ObjetFM(lignes: [.init(effet: 125, valeur: 40, max: 45)]), inconnues: [], mins: [125: 36], reliquat: 0,
                           historique: [], cadre: .zero, cadreTable: .zero), catalogue: catalogue, sure: true)
        suivi.reconnu(ailes)
        let cibles = suivi.ciblesLues([174: 190, 123: 3])
        let etat = ConseilFM.Etat(objet: try #require(suivi.atelier).objet)
        #expect(cibles == [123: 3])
        #expect(!ConseilFM.propositions(etat, cibles: cibles, catalogue: catalogue).contains { $0.rune.effet == 174 })
    }
}
