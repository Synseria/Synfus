import Testing
import Foundation
import ApplicationServices
@testable import Synfus

/// L'appariement icône du Dock → perso. C'est une hypothèse — l'ordre des
/// icônes suit l'ordre de lancement, comme les pid —, mais elle porte sur les
/// **processus** : un client resté à l'écran de connexion a une icône sans
/// avoir de perso, et c'est exactement ce qui décalait tout le reste.
@MainActor
struct DockPairingTests {

    private func client(pid: pid_t, nom: String, index: Int = 0) -> DofusClient {
        DofusClient(
            pid: pid, slotKey: "\(pid)#\(index)", axWindow: .application(pid),
            rawTitle: "\(nom) - Feca - 3.6.8.8 - Release", name: nom,
            characterClass: "Feca", dormant: false
        )
    }

    @Test("Un client par perso : chaque icône tombe sur le sien")
    func casSimple() {
        let clients = [client(pid: 10, nom: "Amarine"),
                       client(pid: 20, nom: "Bram"),
                       client(pid: 30, nom: "Coll")]
        let apparies = DockPairing.apparier(nombreIcones: 3, pidsVivants: [10, 20, 30],
                                            clients: clients)
        #expect(apparies.map { $0?.name } == ["Amarine", "Bram", "Coll"])
        #expect(DockPairing.fiable(nombreIcones: 3, pidsVivants: [10, 20, 30]))
    }

    @Test("Un client resté au login garde sa place sans décaler les suivants")
    func clientAuLogin() {
        // Le pid 20 est lancé mais personne n'est en jeu : pas de perso, et
        // pourtant une icône, à sa place dans l'ordre de lancement.
        let clients = [client(pid: 10, nom: "Amarine"), client(pid: 30, nom: "Coll")]
        let apparies = DockPairing.apparier(nombreIcones: 3, pidsVivants: [10, 20, 30],
                                            clients: clients)
        #expect(apparies.map { $0?.name } == ["Amarine", nil, "Coll"])
    }

    @Test("Deux persos dans un même processus n'occupent qu'une icône")
    func deuxPersosUnProcessus() {
        let clients = [client(pid: 10, nom: "Amarine"),
                       client(pid: 10, nom: "Amarine (2)", index: 1),
                       client(pid: 20, nom: "Bram")]
        let apparies = DockPairing.apparier(nombreIcones: 2, pidsVivants: [10, 20],
                                            clients: clients)
        #expect(apparies.map { $0?.name } == ["Amarine", "Bram"])
    }

    @Test("Le rang suit le pid croissant, quel que soit l'ordre de la liste")
    func ordreDesPids() {
        // La barre trie selon l'ordre de préférence, pas selon le pid : c'est
        // le pid qui fait foi côté Dock.
        let clients = [client(pid: 30, nom: "Coll"), client(pid: 10, nom: "Amarine")]
        let apparies = DockPairing.apparier(nombreIcones: 2, pidsVivants: [10, 30],
                                            clients: clients)
        #expect(apparies.map { $0?.name } == ["Amarine", "Coll"])
    }

    @Test("L'heure de lancement fait foi : un client relancé avec un plus petit pid reste à droite")
    func ordreDeLancement() {
        // Le compteur de pid a rebouclé : relancé en dernier, Coll reçoit le pid 5, mais
        // son icône s'ajoute à droite du Dock, comme son lancement.
        let clients = [client(pid: 10, nom: "Amarine"), client(pid: 20, nom: "Bram"), client(pid: 5, nom: "Coll")]
        let lancements: [pid_t: TimeInterval] = [10: 100, 20: 200, 5: 900]
        let apparies = DockPairing.apparier(nombreIcones: 3, pidsVivants: [5, 10, 20],
                                            clients: clients, lancements: lancements)
        #expect(apparies.map { $0?.name } == ["Amarine", "Bram", "Coll"])
        // Sans heure connue, un pid passe après les autres.
        #expect(DockPairing.pids(nombreIcones: 3, pidsVivants: [5, 10, 20], lancements: [10: 100, 20: 200])
                == [10, 20, 5])
    }

    @Test("Le drapeau LaunchServices : seul le passage à vrai est une demande")
    func demandeLaunchServices() {
        let cle = "LSWantsAttention"
        #expect(DemandesAttention.demandeCommence(info: [cle: true, "LSPreviousValue": false], cle: cle))
        #expect(DemandesAttention.demandeCommence(info: [cle: true], cle: cle))
        #expect(!DemandesAttention.demandeCommence(info: [cle: false, "LSPreviousValue": true], cle: cle))
        #expect(!DemandesAttention.demandeCommence(info: [cle: true, "LSPreviousValue": true], cle: cle))
        #expect(!DemandesAttention.demandeCommence(info: ["ChangeCount": 3], cle: cle))
    }

    @Test("Plus d'icônes que de processus : l'appariement se dit douteux")
    func appariementDouteux() {
        #expect(!DockPairing.fiable(nombreIcones: 4, pidsVivants: [10, 20, 30]))
        #expect(!DockPairing.fiable(nombreIcones: 2, pidsVivants: [10, 20, 30]))
        let apparies = DockPairing.apparier(nombreIcones: 4, pidsVivants: [10],
                                            clients: [client(pid: 10, nom: "Amarine")])
        #expect(apparies.map { $0?.name } == ["Amarine", nil, nil, nil])
    }

    @Test("Sans icône, rien")
    func sansIcone() {
        #expect(DockPairing.apparier(nombreIcones: 0, pidsVivants: [10], clients: []).isEmpty)
    }
}
