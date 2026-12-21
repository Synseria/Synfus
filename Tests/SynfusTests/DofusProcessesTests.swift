import Foundation
import Testing
@testable import Synfus

/// Ce que `DofusProcesses` lit d'un processus sans passer par LaunchServices.
struct DofusProcessesTests {
    @Test("L'heure de démarrage d'un processus vivant est lue au noyau, celle d'un pid libre est nil")
    func demarrage() throws {
        let moi = try #require(DofusProcesses.demarrage(getpid()))
        #expect(moi <= Date().timeIntervalSince1970)
        #expect(moi > Date().timeIntervalSince1970 - 24 * 3600)
        #expect(DofusProcesses.demarrage(-1) == nil)
    }
}
