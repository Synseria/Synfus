import Foundation
import Testing
@testable import Synfus

/// Le cache disque des images de DofusDB : un nom de fichier par adresse, jamais tiré de son chemin.
struct ImagesDofusDBTests {
    @Test("Le nom de cache ne contient ni « / » ni « .. », même pour une adresse piégée")
    func nomSansChemin() throws {
        let piegee = try #require(URL(string: "https://api.dofusdb.fr/img/a/%2F..%2F..%2F..%2FDocuments%2Ftemoin.png"))
        let nom = ImagesDofusDB.nomDeFichier(piegee)
        #expect(nom.count == 64)
        #expect(nom.allSatisfy { $0.isHexDigit })
    }

    @Test("Deux adresses donnent deux noms, une même adresse le même")
    func nomParAdresse() throws {
        let a = try #require(URL(string: "https://api.dofusdb.fr/img/items/1.png"))
        let b = try #require(URL(string: "https://api.dofusdb.fr/img/monsters/1.png"))
        #expect(ImagesDofusDB.nomDeFichier(a) != ImagesDofusDB.nomDeFichier(b))
        #expect(ImagesDofusDB.nomDeFichier(a) == ImagesDofusDB.nomDeFichier(a))
    }
}
