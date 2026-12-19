import Foundation
import Testing
@testable import Synfus

/// Rejoue l'analyse après OCR avec le catalogue du Mac, sans réseau ni capture.
struct BancConseilTests {
    @Test("Lecture et classement des runes", .enabled(if: ProcessInfo.processInfo.environment["SYNFUS_BANC_FM"] != nil))
    func bancConseil() throws {
        let catalogue = try #require(CatalogueFMDofusDB.gardees()).catalogue
        for textes in [FixturesAtelierFM.ecranEntier, FixturesAtelierFM.apresTroisRunes,
                       FixturesAtelierFM.tableQuiDefile, FixturesAtelierFM.exoDommagesAuxSorts] {
            var temps: [Double] = []
            var rune: String?
            for _ in 0..<51 {
                let debut = ProcessInfo.processInfo.systemUptime
                let atelier = try #require(AtelierFM.lire(textes, catalogue: catalogue))
                let etat = ConseilFM.Etat(objet: atelier.objet, mins: atelier.mins, reliquat: atelier.reliquat ?? 0)
                let conseil = ConseilFM.propositions(etat, cibles: [:], catalogue: catalogue).first
                temps.append((ProcessInfo.processInfo.systemUptime - debut) * 1000)
                if let rune { #expect(conseil?.rune.nom == rune) }
                rune = conseil?.rune.nom
            }
            temps.sort()
            Sortie.dire("\(textes.count) textes, \(rune ?? "—") : médiane \(temps[25]) ms, p95 \(temps[48]) ms")
        }
    }
}
