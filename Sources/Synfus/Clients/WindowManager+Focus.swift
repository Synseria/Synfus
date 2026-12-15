// Bascule vers un perso — focus, signal de bascule, rotation, lancement de session.

import AppKit
import ApplicationServices

extension WindowManager {
    // MARK: - Focus

    func focus(slot: Int) {
        guard slot >= 0, slot < effectif.count else {
            NSSound.beep()
            return
        }
        focus(effectif[slot])
    }

    /// `signaler` : faire clignoter la pastille du perso atteint
    /// (`basculeSignalee`) si le réglage le veut. Faux quand le geste vient
    /// de la pastille elle-même. `compter` : noter le perso comme joué — faux
    /// quand Synfus ne fait que traverser les clients (« Tout en plein écran »).
    func focus(_ client: DofusClient, signaler: Bool = true, compter: Bool = true) {
        let debut = ProcessInfo.processInfo.systemUptime
        basculeLanceeA = debut
        basculeCible = client.pid
        let reachable = isReachable(client)
        if signaler, prefs.signalerBascule, client.pid != frontmostPID {
            signalerBascule(client)
        }
        if reachable {
            // La question « réduite ? » attend la réponse du jeu, qui ne répond qu'entre deux
            // images. Posée hors du fil principal, elle ne retarde ni l'activation ni la mise à
            // jour de la barre.
            let fenetre = client.axWindow
            Task.detached(priority: .userInitiated) { AccessibilityReader.unminimize(fenetre) }
        }

        // L'activation vient en premier : elle donne le clavier au client. Sur macOS 27, elle
        // n'affiche pas pour autant l'espace d'un client en plein écran ailleurs (avec ou sans
        // l'option de Mission Control) : c'est `AXRaise` sur sa fenêtre qui fait le voyage
        // (`FenetreAutreEspace`), une fois l'activation engagée. La décision se prend sur ce que
        // le serveur de fenêtres affiche, pas sur l'état dormant de l'inventaire, qui peut avoir
        // un relevé de retard quand on enchaîne vite. La bascule est ensuite vérifiée, et reprise
        // si macOS l'a annulée en fin d'animation (`FenetreAutreEspace.suivre`). Un client gelé
        // ou en cours de fermeture n'a que l'activation : chaque appel AX lui coûterait la borne.
        let geste = FenetreAutreEspace.nouveauGeste()
        let devantAvant = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let affichee = FenetreAutreEspace.estAffichee(pid: client.pid)
        NSRunningApplication(processIdentifier: client.pid)?.activate()
        let activation = Int((ProcessInfo.processInfo.systemUptime - debut) * 1000)
        WindowArranger.shared.suivreBascule(vers: client)
        if !unreachablePIDs.contains(client.pid) {
            FenetreAutreEspace.suivre(client, geste: geste, devantAvant: devantAvant, raiseDabord: !affichee)
        }

        // Les attributs AX ne servent qu'à départager plusieurs fenêtres d'un même
        // processus ; on les pose une fois la transition d'espace engagée — et
        // seulement s'il y a quelque chose à départager : pour un client à
        // fenêtre unique, l'activation fait tout, et deux appels AX de plus
        // n'ajoutent que de la latence à la bascule. Sur un perso seulement
        // mémorisé, la référence de fenêtre est périmée — il n'y a rien à y poser.
        let siblings = clients.filter { $0.pid == client.pid && !$0.dormant }.count
        if reachable, siblings > 1 {
            let window = client.axWindow
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                MainActor.assumeIsolated {
                    AccessibilityReader.set(window, kAXMainAttribute, kCFBooleanTrue)
                    AccessibilityReader.perform(window, action: kAXRaiseAction)
                }
            }
        }

        // La notification d'activation qui va suivre est la nôtre : elle n'aura
        // pas à déclencher un inventaire à chaud. Si le client est déjà devant,
        // aucune ne viendra, et le drapeau resterait collé jusqu'à une
        // activation extérieure qu'il ferait passer pour la nôtre.
        selfActivatedPID = frontmostPID == client.pid ? nil : client.pid
        selfActivatedDepuis = Date()
        setFrontmost(pid: client.pid, isDofus: true)
        AttentionWatcher.shared.clear(client)
        if compter { UsageStore.shared.noterPersoJoue(client.name) }
        let total = Int((ProcessInfo.processInfo.systemUptime - debut) * 1000)
        Self.journalBascule.notice("pid \(client.pid, privacy: .public) : bascule demandée — activation à +\(activation, privacy: .public) ms, barre mise à jour à +\(total, privacy: .public) ms\(affichee ? "" : " (autre espace)", privacy: .public)")
    }

    /// Désigne la pastille à faire clignoter, le temps de `dureeSignal`. Une
    /// bascule suivante reprend le signal à son compte : une seule pastille
    /// clignote à la fois, celle où l'on est.
    private func signalerBascule(_ client: DofusClient) {
        generationSignal &+= 1
        basculeSignalee = client.slotKey
        finSignal?.cancel()
        let item = DispatchWorkItem {
            MainActor.assumeIsolated { WindowManager.shared.basculeSignalee = nil }
        }
        finSignal = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.dureeSignal, execute: item)
    }

    /// Le geste « lancer la session » : ranger les fenêtres selon la dernière
    /// disposition, le premier perso en grand, puis basculer sur lui. Rien que
    /// des gestes existants, enchaînés — et toujours aucun évènement émis.
    func lancerSession() {
        Task {
            await WindowArranger.shared.appliquerDerniere(geste: .session, grandAuRang: 0)
            if !effectif.isEmpty { focus(slot: 0) }
        }
    }

    /// Tourne dans l'effectif — l'équipe active, ou tous — en sautant les
    /// clients injoignables : un client qui se ferme ou gèle reste affiché le
    /// temps de mourir, mais s'y poser ne montrerait rien (cf. `Rotation`).
    func cycle(by step: Int) {
        guard !effectif.isEmpty else {
            NSSound.beep()
            return
        }
        // Depuis Chrome ou Discord — ou depuis un perso hors de l'équipe —, on
        // ne « cycle » pas : on revient au premier perso joignable.
        let injoignables = unreachablePIDs
        let joignables = effectif.map { !injoignables.contains($0.pid) }
        guard let next = Rotation.suivant(depuis: currentIndex, pas: step, joignables: joignables) else {
            NSSound.beep()
            return
        }
        focus(effectif[next])
    }
}
