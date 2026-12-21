import Testing
@testable import Synfus

struct UneALaFoisTests {
    @Test("Une demande sans autre en cours part tout de suite")
    func lancementImmediat() {
        var file = UneALaFois<Int>()
        #expect(file.demander(1) == 1)
        #expect(file.enCours)
        #expect(file.terminer() == nil)
        #expect(!file.enCours)
    }

    @Test("Pendant une demande, seule la dernière arrivée attend, puis part à sa fin")
    func derniereGardee() {
        var file = UneALaFois<Int>()
        _ = file.demander(1)
        #expect(file.demander(2) == nil)
        #expect(file.demander(3) == nil)
        #expect(file.terminer() == 3)
        #expect(file.enCours)
        #expect(file.terminer() == nil)
        #expect(file.demander(4) == 4)
    }
}
