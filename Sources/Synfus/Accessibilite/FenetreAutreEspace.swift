import AppKit
import ApplicationServices
import os

/// Met devant la fenêtre de jeu d'un client dont l'espace n'est pas affiché — en pratique, un client
/// en plein écran sur un autre espace.
///
/// Relevé sur macOS 27 : `activate()`, avec ou sans « basculer vers un espace… » de Mission Control,
/// et même par `_SLPSSetFrontProcessWithOptions`, donne le clavier au client sans afficher son espace.
/// `AXRaise` sur la fenêtre elle-même fait le voyage. La fenêtre est celle que l'inventaire a mémorisée
/// (`DofusClient.remembered()` garde `axWindow`) si c'en est bien une ; sinon — client découvert à
/// travers les espaces, dont seule l'application est connue, ou poignée périmée —, elle est retrouvée
/// par son numéro de fenêtre, comme le fait AltTab (`_AXUIElementCreateWithRemoteToken`, API privée
/// résolue par `dlsym` : absente, on s'en tient à l'activation, rien ne casse).
/// Aucun clic, aucune touche : seulement des actions d'Accessibilité, comme le reste de Synfus.
@MainActor
enum FenetreAutreEspace {
    private typealias ParJeton = @convention(c) (CFData) -> Unmanaged<AXUIElement>?
    private typealias NumeroDeFenetre = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError

    private static let fonctions: (parJeton: ParJeton, numero: NumeroDeFenetre)? = {
        guard let lien = dlopen(nil, RTLD_LAZY),
              let parJeton = dlsym(lien, "_AXUIElementCreateWithRemoteToken"),
              let numero = dlsym(lien, "_AXUIElementGetWindow")
        else { return nil }
        return (unsafeBitCast(parJeton, to: ParJeton.self), unsafeBitCast(numero, to: NumeroDeFenetre.self))
    }()

    /// Les éléments déjà retrouvés, par numéro de fenêtre (avec leur pid) : une seule recherche par
    /// fenêtre, et seulement pour le pid qui l'a trouvée.
    private static var retrouves: [CGWindowID: (pid: pid_t, element: AXUIElement)] = [:]
    /// La fenêtre de jeu reconnue de chaque client, avec la poignée de l'inventaire dont elle vient :
    /// une bascule la met devant sans relire son rôle (un appel au client de moins), tant que
    /// l'inventaire publie la même poignée pour ce perso — deux persos d'un même processus ont
    /// chacun la leur. Recherchée de nouveau si l'action échoue : rien n'est à oublier quand un
    /// processus s'en va, l'élément d'une fenêtre disparue échoue et relance la recherche.
    private static var reconnues: [pid_t: (source: AXUIElement, fenetre: AXUIElement)] = [:]

    /** Une levée demandée : son client, son essai, son geste **/
    private struct Levee {
        let client: DofusClient
        let essai: Int
        let geste: Int
        /** App devant avant le geste, pour la vérification qui suit la levée **/
        let devantAvant: pid_t?
    }
    /** Levées : une à la fois, hors du fil principal ; la dernière demande attend **/
    private static var levees = UneALaFois<Levee>()

    private static func connue(pour client: DofusClient) -> AXUIElement? {
        guard let reconnue = reconnues[client.pid], CFEqual(reconnue.source, client.axWindow.element)
        else { return nil }
        return reconnue.fenetre
    }

    /// Après une demande, le temps de laisser macOS changer d'espace avant de vérifier : son
    /// animation dure environ 0,75 s, une vérification plus tôt relancerait une bascule en cours.
    private static let delaiDeVerification: TimeInterval = 1.2
    /// Tentatives au plus pour une bascule : la première, puis deux reprises.
    private static let essaisMax = 3

    /// Chaque bascule demandée par Synfus porte un numéro ; la vérification d'un geste dépassé ne
    /// fait rien. `WindowArranger` s'en sert aussi pour savoir si l'utilisateur a basculé pendant
    /// une séquence de plein écran.
    private(set) static var geste = 0
    static func nouveauGeste() -> Int {
        geste &+= 1
        return geste
    }

    /// Lisible par `log show --predicate 'subsystem == "fr.synseria.Synfus" AND category == "bascule"'`.
    private static let journal = Logger(subsystem: "fr.synseria.Synfus", category: "bascule")

    // MARK: - Ce que le reste de Synfus appelle

    /// La fenêtre de jeu de `pid` est-elle sur un espace affiché (d'un écran quelconque) ? Lu au
    /// serveur de fenêtres, sans IPC vers le client : la vérité du moment, là où l'état dormant de
    /// l'inventaire peut avoir un relevé de retard quand on enchaîne vite.
    static func estAffichee(pid: pid_t) -> Bool {
        !CrossSpaceTitles.affiches(parmi: [pid]).isEmpty
    }

    /// L'élément AX de la fenêtre de jeu de `client`, même hors de l'espace affiché.
    static func fenetre(de client: DofusClient) -> AXUIElement? {
        let pid = client.pid
        let memorisee = client.axWindow.element
        // La fenêtre retrouvée d'une poignée d'application ; la poignée elle-même se vérifie juste après.
        if let connue = connue(pour: client), !CFEqual(connue, memorisee) {
            if role(connue) == kAXWindowRole as String { return connue }
            reconnues[pid] = nil
        }
        if role(memorisee) == kAXWindowRole as String {
            reconnues[pid] = (memorisee, memorisee)
            return memorisee
        }
        guard let numero = CrossSpaceTitles.numeroFenetreDeJeu(pid: pid), let retrouvee = element(pid: pid, fenetre: numero)
        else { return nil }
        reconnues[pid] = (memorisee, retrouvee)
        return retrouvee
    }

    /// Suit la bascule vers `client`, dont l'activation vient d'être demandée (geste `geste`) :
    /// `AXRaise` 50 ms plus tard si sa fenêtre n'était pas affichée (`raiseDabord`), puis une
    /// vérification `delaiDeVerification` après la fin de la levée (sans levée, après la demande). macOS annule parfois la bascule : une
    /// demande faite pendant l'animation d'un changement d'espace est reprise, à la fin de
    /// l'animation, par l'app de l'espace d'arrivée — c'est la bascule ratée « une fois par tour »
    /// en enchaînant. La vérification relance alors activation puis `AXRaise`, jusqu'à `essaisMax`
    /// tentatives, tant que le geste est toujours le dernier, que la fenêtre n'est toujours pas
    /// affichée, et que l'app devant est la cible ou celle d'avant le geste (le retour en arrière de
    /// macOS). Une troisième app : l'utilisateur est allé ailleurs, on ne s'en mêle pas.
    static func suivre(_ client: DofusClient, geste: Int, devantAvant: pid_t?, raiseDabord: Bool, essai: Int = 1) {
        //Vérification sans levée, comptée depuis la demande
        guard raiseDabord else {
            //Vérification si un essai reste
            if essai < essaisMax { verifier(client, geste: geste, devantAvant: devantAvant, essai: essai) }
            return
        }

        //Levée 50 ms plus tard, suivie de sa vérification
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            MainActor.assumeIsolated {
                //Abandon si un autre geste a suivi
                guard geste == self.geste else { return }

                //Demande de levée
                demander(Levee(client: client, essai: essai, geste: geste, devantAvant: devantAvant))
            }
        }
    }

    /**
     * Vérification d'une bascule `delaiDeVerification` plus tard - Nouvel essai si l'espace du
     * client n'est pas affiché
     */
    private static func verifier(_ client: DofusClient, geste: Int, devantAvant: pid_t?, essai: Int) {
        //Vérification différée
        DispatchQueue.main.asyncAfter(deadline: .now() + delaiDeVerification) {
            MainActor.assumeIsolated {
                //Abandon si un autre geste a suivi
                guard geste == self.geste else { return }

                //Arrêt si l'espace est affiché, ou si l'utilisateur est allé sur une troisième app
                let pid = client.pid
                let devant = NSWorkspace.shared.frontmostApplication?.processIdentifier
                guard !estAffichee(pid: pid), devant == pid || devant == devantAvant else { return }

                //Log
                journal.notice("pid \(pid, privacy: .public) : espace non affiché après l'essai \(essai, privacy: .public), nouvel essai")

                //Nouvel essai : activation puis levée
                NSRunningApplication(processIdentifier: pid)?.activate()
                suivre(client, geste: geste, devantAvant: devantAvant, raiseDabord: true, essai: essai + 1)
            }
        }
    }

    /**
     * Demande d'une levée - Lancée tout de suite, ou après celle en cours
     * - Vers un autre espace, le client ne répond qu'à la fin de l'animation (jusqu'à 0,9 s) : la
     *   levée se fait hors du fil principal, sinon la barre et les raccourcis attendraient avec
     *   elle. Une demande faite pendant une levée attend sa fin ; seule la dernière est gardée.
     */
    private static func demander(_ levee: Levee) {
        //Lancement si aucune levée n'est en cours
        if let aLancer = levees.demander(levee) { lever(aLancer, rechercherSiEchec: true) }
    }

    /**
     * Fin d'une levée - Lancement de la demande en attente, si son geste est toujours le dernier
     */
    private static func terminerLevee() {
        //Parcours des demandes en attente jusqu'à une du dernier geste
        while let suivante = levees.terminer() {
            //Lancement de la demande toujours d'actualité
            if suivante.geste == geste { lever(suivante, rechercherSiEchec: true); return }
        }
    }

    /**
     * Levée de la fenêtre de jeu hors du fil principal - Puis sa vérification, et la levée suivante
     * - La fenêtre déjà reconnue est levée sans relire son rôle ; si elle n'est plus valable, elle
     *   est recherchée une fois (`rechercherSiEchec`). Un client qui ne répond pas
     *   (`cannotComplete`) n'a pas de repli qui coûterait d'autres bornes : la vérification retentera.
     */
    private static func lever(_ levee: Levee, rechercherSiEchec: Bool) {
        //Fenêtre à lever : la reconnue, sinon retrouvée
        let client = levee.client
        let connue = rechercherSiEchec ? connue(pour: client) : nil
        guard let fenetre = connue ?? fenetre(de: client) else {
            //Log
            journal.notice("pid \(client.pid, privacy: .public) essai \(levee.essai, privacy: .public) : fenêtre de jeu introuvable")

            //Vérification quand même : elle réactive et retente si l'espace ne s'affiche pas
            if levee.geste == geste, levee.essai < essaisMax {
                verifier(client, geste: levee.geste, devantAvant: levee.devantAvant, essai: levee.essai)
            }

            //Levée suivante
            terminerLevee()
            return
        }

        //Appel au client hors du fil principal, suite sur main
        let poignee = AXHandle(fenetre)
        Task {
            //Levée
            let resultat = await Task.detached(priority: .userInitiated) { raise(poignee) }.value

            //Log
            journal.notice("pid \(client.pid, privacy: .public) essai \(levee.essai, privacy: .public) : AXRaise → \(resultat.rawValue, privacy: .public)")

            //Recherche de la fenêtre si l'élément reconnu n'est plus valable, sauf si un autre geste a suivi
            let actuelle = levee.geste == geste
            if connue != nil, resultat != .success, resultat != .cannotComplete, actuelle, levees.enAttente == nil {
                //Oubli de la fenêtre reconnue et levée de la fenêtre retrouvée
                reconnues[client.pid] = nil
                lever(levee, rechercherSiEchec: false)
                return
            }

            //Vérification comptée depuis la fin de la levée
            if actuelle, levee.essai < essaisMax {
                verifier(client, geste: levee.geste, devantAvant: levee.devantAvant, essai: levee.essai)
            }

            //Levée suivante
            terminerLevee()
        }
    }

    /**
     * `AXMain` puis `AXRaise` - Un client qui ne répond pas au premier n'est pas relancé pour le second
     */
    nonisolated private static func raise(_ fenetre: AXHandle) -> AXError {
        //Fenêtre principale, puis devant
        let principal = AccessibilityReader.set(fenetre, kAXMainAttribute, kCFBooleanTrue)
        if principal == .cannotComplete { return principal }
        return AccessibilityReader.perform(fenetre, action: kAXRaiseAction)
    }

    private static func role(_ element: AXUIElement) -> String? {
        AccessibilityReader.stringAttribute(AXHandle(element), kAXRoleAttribute)
    }

    /// L'élément AX de la fenêtre `fenetre`, même hors de l'espace affiché : les éléments d'un
    /// processus sont numérotés, on essaie les premiers numéros jusqu'à celui qui porte cette fenêtre.
    /// Chaque essai est un appel au client, borné à 100 ms ; trois expirations de suite (client
    /// qui ne répond plus) arrêtent la recherche plutôt que de figer le fil principal.
    private static func element(pid: pid_t, fenetre: CGWindowID) -> AXUIElement? {
        if let connu = retrouves[fenetre], connu.pid == pid { return connu.element }
        guard let fonctions else { return nil }
        var jeton = Data(count: 20)
        jeton.replaceSubrange(0..<4, with: withUnsafeBytes(of: pid) { Data($0) })
        jeton.replaceSubrange(8..<12, with: withUnsafeBytes(of: Int32(0x636f636f)) { Data($0) })
        var expirations = 0
        for numeroElement: UInt64 in 0..<1000 {
            jeton.replaceSubrange(12..<20, with: withUnsafeBytes(of: numeroElement) { Data($0) })
            guard let element = fonctions.parJeton(jeton as CFData)?.takeRetainedValue() else { continue }
            AXUIElementSetMessagingTimeout(element, 0.1)
            var lu: CGWindowID = 0
            let erreur = fonctions.numero(element, &lu)
            if erreur == .success, lu == fenetre {
                retrouves[fenetre] = (pid, element)
                return element
            }
            expirations = erreur == .cannotComplete ? expirations + 1 : 0
            if expirations >= 3 {
                journal.notice("pid \(pid, privacy: .public) : le client ne répond pas, recherche abandonnée")
                return nil
            }
        }
        return nil
    }
}
