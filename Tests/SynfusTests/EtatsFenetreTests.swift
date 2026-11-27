import Testing
@testable import Synfus

@Suite("États d'une fenêtre détectée")
struct EtatsFenetreTests {
    @Test("Seul ce qui est allumé se dit ; l'illisible et l'introuvable sont des écarts")
    func etats() {
        #expect(EtatsFenetre.etats(position: nil, combat: nil, apercu: nil).isEmpty)
        let bien = EtatsFenetre.etats(position: .lue("[4,-12]"), combat: "hors combat", apercu: .capture)
        #expect(bien.map(\.texte) == ["[4,-12]", "hors combat", L("diagnostic.etat.apercu")])
        #expect(bien.allSatisfy { !$0.ecart })
        let ecarts = EtatsFenetre.etats(position: .illisible, combat: nil, apercu: .introuvable)
        #expect(ecarts.count == 2 && ecarts.allSatisfy(\.ecart))
    }

    @Test("Position pas encore lue et aperçu pas demandé : ni écart ni bruit")
    func attente() {
        let etats = EtatsFenetre.etats(position: .pasEncore, combat: nil, apercu: .pasDemande)
        #expect(etats == [EtatFenetre(texte: L("diagnostic.etat.positionAttendue"), ecart: false)])
    }
}

@Suite("Résultat de « Détecter »")
struct IssueDetectionTests {
    @Test("Chaque zone dit si elle est retrouvée ou pas à l'écran ; rien reconnu ou un échec : le bloc le dit")
    func parZone() {
        let issue = IssueDetection.zones([.position, .tchat])
        #expect(issue.etat(de: .position) == .retrouvee)
        #expect(issue.etat(de: .combat) == .pasAEcran)
        #expect(!issue.rienReconnu)

        #expect(IssueDetection.zones([]).rienReconnu)
        #expect(IssueDetection.zones([]).etat(de: .position) == nil)
        #expect(IssueDetection.echec("hors capture").etat(de: .position) == nil)
        #expect(!IssueDetection.echec("hors capture").rienReconnu)
    }
}
