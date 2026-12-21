import Foundation
import Testing
@testable import Synfus

@MainActor
struct CachesDofusDBTests {
    @Test("Vider les caches n'efface que des données de DofusDB, sous les dossiers de Synfus")
    func listeFermee() {
        let elements = CachesDofusDB.elements
        #expect(elements.allSatisfy { CachesDofusDB.sousUneRacine($0, racines: CachesDofusDB.racines) })
        let noms = Set(elements.map(\.lastPathComponent))
        // Les icônes posées par l'utilisateur, les statistiques et le dossier lui-même restent.
        for garde in ["Classes", "usage.json", "persos.json", "Synfus"] { #expect(!noms.contains(garde), "\(garde)") }
        #expect(!elements.contains(Ressources.dossierUtilisateur))
    }

    @Test("Un chemin qui sort d'une racine par « .. », ou qui n'en a que le préfixe, est refusé")
    func horsDesRacines() {
        let racine = URL(fileURLWithPath: "/tmp/Synfus", isDirectory: true)
        #expect(CachesDofusDB.sousUneRacine(URL(fileURLWithPath: "/tmp/Synfus/Carte.json"), racines: [racine]))
        #expect(CachesDofusDB.sousUneRacine(racine, racines: [racine]))
        #expect(!CachesDofusDB.sousUneRacine(URL(fileURLWithPath: "/tmp/Synfus/../Documents/x"), racines: [racine]))
        #expect(!CachesDofusDB.sousUneRacine(URL(fileURLWithPath: "/tmp/SynfusAutre/x"), racines: [racine]))
    }

    @Test("Une donnée ne se télécharge que si elle manque : absente, ou valeur vide")
    func aTelecharger() {
        #expect(DofusDB.aTelecharger(nil))
        #expect(DofusDB.aTelecharger(CarteDuJeu.vide.date))
        #expect(DofusDB.aTelecharger(CartesInterieures.vide.date))
        #expect(!DofusDB.aTelecharger(Date(timeIntervalSince1970: 0)))
        #expect(!DofusDB.aTelecharger(Date()))
    }
}
