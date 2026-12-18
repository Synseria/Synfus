import AppKit

@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    static let shared = MenuBarController()

    private var statusItem: NSStatusItem?

    private override init() { super.init() }

    func install() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = icon()

        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    /// À appeler après un changement de `Preferences.menuBarIcon`.
    func refreshIcon() {
        statusItem?.button?.image = icon()
    }

    /// Les deux images sont *template* : macOS les teint lui-même selon le thème
    /// et les inverse quand le menu est ouvert.
    private func icon() -> NSImage? {
        switch Preferences.shared.menuBarIcon {
        case .logo:
            return SynfusGlyph.menuBarImage()
        case .symbole:
            let image = NSImage(
                systemSymbolName: "rectangle.3.group",
                accessibilityDescription: "Synfus"
            )
            image?.isTemplate = true
            return image
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let manager = WindowManager.shared
        // Le menu se construit sur ce qui est déjà connu : un inventaire à cet
        // instant retardait l'ouverture du temps d'un tour d'Accessibilité, et
        // le timer de 2 s tient la liste assez fraîche. L'inventaire est
        // simplement demandé pour la suite — avec un délai, car sans lui
        // `refreshSoon` l'exécute sur-le-champ dès que le dernier date de plus
        // de 200 ms, c'est-à-dire presque toujours.
        manager.refreshSoon(after: 0.05)
        let prefs = Preferences.shared

        if let version = MiseAJour.shared.proposee {
            if MiseAJour.shared.suivi.occupee || MiseAJour.shared.suivi.versionPrete != nil {
                let item = NSMenuItem(title: L("maj.menu.installation", version.numero.texte), action: nil, keyEquivalent: "")
                item.isEnabled = false
                menu.addItem(item)
            } else {
                add(to: menu, title: L("maj.menu.installer", version.numero.texte), action: #selector(installUpdate), icone: "arrow.down.circle")
            }
            menu.addItem(.separator())
        }

        let lectureManque = AutorisationsMenu.lectureEcranManque(
            autorisee: WindowPreviewService.shared.authorized, lirePosition: prefs.lirePosition,
            lireCombat: prefs.lireCombat, apercus: prefs.showPreviewOnHover,
            panneauLisant: QuetePanel.shared.ouvert || ChassePanel.shared.ouvert || BossPanel.shared.ouvert)
        if !manager.accessibilityGranted {
            add(to: menu, title: L("autorisation.accessibilite"), action: #selector(requestAccess), icone: "lock.open")
        }
        if lectureManque {
            add(to: menu, title: L("autorisation.lectureEcran"), action: #selector(requestScreenAccess), icone: "lock.open")
        }
        if !manager.accessibilityGranted || lectureManque { menu.addItem(.separator()) }
        if manager.accessibilityGranted { ajouterPersonnages(a: menu) }

        // La palette, geste le plus fréquent, puis les panneaux de jeu ; les
        // fenêtres et la barre ; Synfus lui-même ; enfin ce qui détruit, à part.
        add(to: menu, title: L("menu.palette"), action: #selector(openPalette), raccourci: prefs.paletteHotKey,
            icone: BoutonBarre.palette.symbole)
        if let favoris = zaapsFavorisSubmenu() { menu.addItem(favoris) }
        add(to: menu, title: L("menu.quetes"), action: #selector(openQuests), raccourci: prefs.quetesHotKey,
            icone: BoutonBarre.quetes.symbole).state = QuetePanel.shared.ouvert ? .on : .off
        add(to: menu, title: L("menu.chasse"), action: #selector(openHunt), raccourci: prefs.chasseHotKey,
            icone: BoutonBarre.chasse.symbole).state = ChassePanel.shared.ouvert ? .on : .off
        add(to: menu, title: BoutonBarre.almanax.libelle, action: #selector(openAlmanax), raccourci: prefs.almanaxHotKey,
            icone: BoutonBarre.almanax.symbole)
        if prefs.forgemagieActive {
            add(to: menu, title: BoutonBarre.forgemagie.libelle, action: #selector(openForgemagie), raccourci: nil,
                icone: BoutonBarre.forgemagie.symbole).state = ForgemagiePanel.shared.ouvert ? .on : .off
        }
        add(to: menu, title: L("menu.boss"), action: #selector(openBoss), raccourci: prefs.bossHotKey,
            icone: BoutonBarre.boss.symbole).state = BossPanel.shared.ouvert ? .on : .off
        menu.addItem(.separator())

        menu.addItem(arrangeSubmenu(enabled: manager.accessibilityGranted
                                             && !manager.clients.isEmpty))
        if !manager.clients.isEmpty {
            add(to: menu, title: L("menu.lancerSession"), action: #selector(launchSession), raccourci: prefs.sessionHotKey,
                icone: "play")
        }
        add(to: menu, title: BoutonBarre.passageAuto.libelle, action: #selector(toggleAutoFocus),
            raccourci: prefs.toggleAutoFocus, icone: BoutonBarre.passageAuto.symbole).state = prefs.passageAuto ? .on : .off
        add(to: menu, title: prefs.barVisible ? L("menu.masquerBarre") : L("menu.afficherBarre"), action: #selector(toggleBar),
            raccourci: prefs.toggleBar, icone: prefs.barVisible ? "eye.slash" : "eye")
        add(to: menu, title: L("menu.recentrer"), action: #selector(recenterBar), icone: "dot.viewfinder")
        menu.addItem(.separator())

        add(to: menu, title: L("menu.apropos"), action: #selector(openAbout), icone: "info.circle")
        if let nouveautes = MiseAJour.shared.nouveautesInstallee {
            add(to: menu, title: L("maj.menu.nouveautes", nouveautes.numero), action: #selector(openNouveautes),
                icone: "sparkles").representedObject = nouveautes.page
        }
        add(to: menu, title: L("menu.reglages"), action: #selector(openSettings), icone: "gearshape")
        menu.addItem(.separator())
        // Reconstruit à chaque ouverture : l'item n'apparaît que s'il y a
        // quelqu'un à fermer, inutile de jouer avec `isEnabled`.
        if !manager.clients.isEmpty {
            add(to: menu, title: L("menu.fermerTous"), action: #selector(closeAllClients), icone: "xmark.circle")
            menu.addItem(.separator())
        }
        add(to: menu, title: L("menu.quitter"), action: #selector(quit), icone: "power")
    }

    /// L'effectif, ou ce qui manque pour en avoir un ; les numéros sont ceux de la barre.
    private func ajouterPersonnages(a menu: NSMenu) {
        let manager = WindowManager.shared
        let prefs = Preferences.shared
        if manager.clients.isEmpty {
            let empty = NSMenuItem(title: L("barre.aucunPerso"), action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
            menu.addItem(.separator())
        } else {
            // L'effectif : les numéros sont ceux de la barre, et `focus(slot:)`
            // compte de la même façon.
            for (index, client) in manager.effectif.enumerated() {
                let item = add(to: menu, title: client.name, action: #selector(focusClient(_:)),
                               raccourci: index < prefs.hotKeys.count ? prefs.hotKeys[index] : nil)
                item.tag = index
                item.image = ClassesStore.shared.menuIcon(for: client.characterClass)
                if manager.isFrontmost(client) { item.state = .on }
                let combat = prefs.lireCombat ? LecteurEcran.shared.combats[client.name] : nil
                let appelle = AttentionWatcher.shared.alerting.contains(client.slotKey)
                if let etat = EtatPersoMenu.de(combat: combat, appelle: appelle, dormant: client.dormant) {
                    item.badge = NSMenuItemBadge(string: etat.libelle)
                }
            }
            if manager.effectif.isEmpty {
                let empty = NSMenuItem(title: L("menu.aucunPersoEquipe"), action: nil, keyEquivalent: "")
                empty.isEnabled = false
                menu.addItem(empty)
            }
            if !prefs.equipes.isEmpty { menu.addItem(teamSubmenu()) }
            menu.addItem(.separator())
        }
    }

    /// Sous-menu « Ranger les fenêtres » : une entrée par disposition. Celle que
    /// rejouent le raccourci et « Lancer la session » est cochée, et porte le
    /// raccourci s'il existe.
    private func arrangeSubmenu(enabled: Bool) -> NSMenuItem {
        let parent = NSMenuItem(title: L("menu.rangerFenetres"), action: nil, keyEquivalent: "")
        parent.image = NSImage(systemSymbolName: BoutonBarre.rangement.symbole, accessibilityDescription: nil)
        let submenu = NSMenu()
        let prefs = Preferences.shared
        let enCours = Disposition.enCours(derniere: prefs.lastArrangement)
        for (index, disposition) in Disposition.allCases.enumerated() {
            let item = NSMenuItem(title: disposition.label,
                                  action: enabled ? #selector(arrange(_:)) : nil,
                                  keyEquivalent: "")
            item.target = self
            item.tag = index
            item.image = NSImage(systemSymbolName: disposition.symbolName,
                                 accessibilityDescription: disposition.label)
            if disposition == enCours {
                item.state = .on
                item.afficher(prefs.arrangeHotKey)
            }
            submenu.addItem(item)
        }
        submenu.addItem(.separator())
        for (titre, action) in [(L("rangement.toutPleinEcran"), #selector(fullscreenAll)),
                                (L("rangement.toutSortirPleinEcran"), #selector(unfullscreenAll))] {
            let item = NSMenuItem(title: titre, action: enabled ? action : nil,
                                  keyEquivalent: "")
            item.target = self
            submenu.addItem(item)
        }
        parent.submenu = submenu
        parent.isEnabled = enabled
        return parent
    }

    /// Les mêmes lignes que le clic droit du bouton Palette ; sans favori, pas d'entrée.
    private func zaapsFavorisSubmenu() -> NSMenuItem? {
        let lignes = CatalogueZaaps.lignesFavoris(Preferences.shared.zaapsFavorisConnus,
                                                  depuis: LecteurEcran.shared.positionDuPersoDevant,
                                                  langue: L10n.courante.langue)
        guard !lignes.isEmpty else { return nil }
        let parent = NSMenuItem(title: L("menu.zaapsFavoris"), action: nil, keyEquivalent: "")
        parent.image = NSImage(systemSymbolName: "star", accessibilityDescription: nil)
        let submenu = NSMenu()
        for ligne in lignes {
            submenu.addItem(CibleMenu.shared.element(ligne.titre) { ZaapClipboard.shared.copierZaap(ligne.zaap) })
        }
        parent.submenu = submenu
        return parent
    }

    /// Sous-menu « Équipe » : « Tous » puis chaque équipe avec ses membres.
    /// Le tag vaut l'index + 1, 0 pour « Tous ».
    private func teamSubmenu() -> NSMenuItem {
        let manager = WindowManager.shared
        let prefs = Preferences.shared
        let parent = NSMenuItem(title: L("equipes.equipe"), action: nil, keyEquivalent: "")
        parent.image = NSImage(systemSymbolName: "person.2", accessibilityDescription: nil)
        let submenu = NSMenu()
        let suivante = NSMenuItem(title: L("raccourcis.equipeSuivante"), action: #selector(nextTeam), keyEquivalent: "")
        suivante.target = self
        suivante.afficher(prefs.equipeSuivanteHotKey)
        submenu.addItem(suivante)
        submenu.addItem(.separator())
        let tous = NSMenuItem(title: L("equipes.tous"), action: #selector(selectTeam(_:)), keyEquivalent: "")
        tous.target = self
        tous.tag = 0
        if manager.equipeActive == nil { tous.state = .on }
        submenu.addItem(tous)
        for (index, equipe) in prefs.equipes.enumerated() {
            let item = NSMenuItem(title: L("equipes.equipeMembres", index + 1, equipe.membres.joined(separator: ", ")),
                                  action: #selector(selectTeam(_:)), keyEquivalent: "")
            item.target = self
            item.tag = index + 1
            if manager.equipeActive == index { item.state = .on }
            submenu.addItem(item)
        }
        parent.submenu = submenu
        return parent
    }

    /// Le raccourci est montré au bout de la ligne (`NSMenuItem.afficher`).
    @discardableResult
    private func add(to menu: NSMenu, title: String, action: Selector, raccourci: HotKey? = nil,
                     icone: String? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.image = icone.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
        item.afficher(raccourci)
        menu.addItem(item)
        return item
    }

    // MARK: - Actions

    @objc private func focusClient(_ sender: NSMenuItem) {
        UsageStore.shared.compter(.basculeMenu)
        WindowManager.shared.focus(slot: sender.tag)
    }

    @objc private func selectTeam(_ sender: NSMenuItem) {
        WindowManager.shared.activerEquipe(sender.tag == 0 ? nil : sender.tag - 1)
    }

    @objc private func nextTeam() {
        WindowManager.shared.equipeSuivante()
    }

    @objc private func arrange(_ sender: NSMenuItem) {
        Task { await WindowArranger.shared.appliquer(Disposition.allCases[sender.tag]) }
    }

    @objc private func closeAllClients() {
        ConfirmationFermeture.fermerTous()
    }

    @objc private func fullscreenAll() {
        Task { await WindowArranger.shared.toutEnPleinEcran() }
    }

    @objc private func unfullscreenAll() {
        Task { await WindowArranger.shared.toutSortirDuPleinEcran() }
    }

    @objc private func launchSession() {
        WindowManager.shared.lancerSession()
    }

    @objc private func toggleAutoFocus() {
        Preferences.shared.basculerPassageAuto()
    }

    @objc private func toggleBar() {
        FloatingBarController.shared.toggle()
    }

    @objc private func recenterBar() {
        PanneauxJeu.recentrerBarreEtPanneaux()
    }

    @objc private func openQuests() {
        QuetePanel.shared.basculer()
    }

    @objc private func openHunt() {
        ChassePanel.shared.basculer()
    }

    @objc private func openAlmanax() {
        PalettePanel.shared.basculerAlmanax()
    }

    @objc private func openForgemagie() {
        ForgemagiePanel.shared.basculer()
    }

    @objc private func openBoss() {
        BossPanel.shared.basculer()
    }

    @objc private func openPalette() {
        PalettePanel.shared.ouvrir()
    }

    @objc private func installUpdate() {
        MiseAJour.shared.proposer()
    }

    @objc private func openAbout() {
        AProposController.shared.afficher()
    }

    @objc private func openNouveautes(_ sender: NSMenuItem) {
        guard let page = sender.representedObject as? URL else { return }
        MiseAJour.shared.ouvrirNouveautes(page)
    }

    @objc private func openSettings() {
        SettingsWindowController.shared.show()
    }

    /// Exposé au menu applicatif (⌘,), qui vit en dehors de ce contrôleur.
    @objc func openSettingsFromMenu() {
        SettingsWindowController.shared.show()
    }

    @objc private func requestAccess() {
        WindowManager.shared.requestAccessibility()
    }

    @objc private func requestScreenAccess() {
        WindowPreviewService.shared.requestAuthorization()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
