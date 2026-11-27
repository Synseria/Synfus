import Foundation
import Testing
@testable import Synfus

@Suite("Données du jeu")
struct DonneesDuJeuTests {
    @Test("« À jour le » dit la date de la donnée la moins fraîche")
    func plusAncienne() {
        let ancienne = Date(timeIntervalSince1970: 1_000)
        let recente = Date(timeIntervalSince1970: 9_000)
        #expect(DonneesDuJeu.plusAncienne([recente, nil, ancienne]) == ancienne)
        #expect(DonneesDuJeu.plusAncienne([nil, nil]) == nil)
    }
}
