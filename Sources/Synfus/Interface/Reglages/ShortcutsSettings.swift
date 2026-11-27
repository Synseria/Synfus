import SwiftUI
import SynseriaDesign

/// Onglet Raccourcis : toute combinaison globale s'y règle, une ligne par geste, rien d'autre que des touches.
struct ShortcutsSettings: View {
    @ObservedObject private var prefs = Preferences.shared
    @ObservedObject private var manager = WindowManager.shared
    @ObservedObject private var hotKeys = HotKeyManager.shared
    @State private var confirmation: Confirmation?

    /// Les combinaisons données deux fois : le système n'en enregistre qu'une,
    /// et l'autre ligne restait affichée comme si elle marchait.
    private var doublons: Set<HotKey> {
        HotKeyConflicts.doublons(prefs.raccourcisGlobaux)
    }

    /// Les emplacements toujours listés ; au-delà, seulement ceux qu'un personnage connecté occupe.
    private static let emplacementsMontres = 8

    private func enConflit(_ hotKey: HotKey?) -> Bool {
        hotKey.map(doublons.contains) ?? false
    }

    var body: some View {
        PageASections(.raccourcis, entete: {
            Button(L("commun.retablir")) { confirmerRetablissement() }
                .help(L("raccourcis.tous"))
                .padding(.bottom, Jetons.espace1)
        }, contenu: { section in
            if !hotKeys.rejected.isEmpty { refusees }
            switch section {
            case .touchesPersos: persos
            case .naviguer: naviguer
            case .panneaux: panneaux
            case .copier: copier
            default: fenetres
            }
        })
        .confirmation($confirmation, annuler: L("commun.annuler"))
    }

    /// Les combinaisons que le système a refusées, en tête de chaque section : on les voit où qu'on soit.
    private var refusees: some View {
        Bloc {
            Ligne(titre: L("raccourcis.refusees")) {
                HStack(spacing: Jetons.espace1) {
                    ForEach(hotKeys.rejected.map(\.displayString), id: \.self) { ToucheDeClavier(touche: $0) }
                }
            }
        }
    }

    /// Un emplacement par ligne, connecté ou non : ils se règlent jeu fermé, sans dépendre de l'équipe active.
    private var persos: some View {
        Bloc(aide: L("raccourcis.allerAUnPerso.aide")) {
            ForEach(0..<min(max(Self.emplacementsMontres, manager.effectif.count), prefs.hotKeys.count), id: \.self) { slot in
                ShortcutRow(label: L("raccourcis.perso", slot + 1),
                            detail: slot < manager.effectif.count ? manager.effectif[slot].name : nil,
                            conflit: enConflit(prefs.hotKeys[slot]),
                            hotKey: binding(forSlot: slot))
            }
        }
    }

    private var naviguer: some View {
        Bloc {
            RaccourciReglable(label: L("raccourcis.persoSuivant"), chemin: \.cycleNext)
                .help(L("raccourcis.aide"))
            RaccourciReglable(label: L("raccourcis.persoPrecedent"), chemin: \.cyclePrevious)
            RaccourciReglable(label: L("raccourcis.afficherMasquerBarre"), chemin: \.toggleBar)
            RaccourciReglable(label: L("raccourcis.voirTous"), help: L("raccourcis.voirTous.aide"),
                              chemin: \.previewHotKey) { valeur in
                if valeur != nil, !WindowPreviewService.shared.authorized {
                    WindowPreviewService.shared.requestAuthorization()
                }
            }
            RaccourciReglable(label: L("raccourcis.attention.bascule"), chemin: \.toggleAutoFocus)
        }
    }

    private var panneaux: some View {
        Bloc {
            RaccourciReglable(label: L("raccourcis.palette"), help: L("raccourcis.palette.aide"),
                              chemin: \.paletteHotKey)
            RaccourciReglable(label: L("quetes.raccourci"), chemin: \.quetesHotKey)
                .help(L("quetes.aide"))
            RaccourciReglable(label: L("chasse.raccourci"), chemin: \.chasseHotKey)
                .help(L("chasse.aide"))
            RaccourciReglable(label: L("almanax.raccourci"), chemin: \.almanaxHotKey)
            RaccourciReglable(label: L("boss.raccourci"), chemin: \.bossHotKey)
                .help(L("boss.aide"))
            if prefs.harebourgVisee {
                RaccourciReglable(label: L("raccourcis.marquerLanceur"), help: L("raccourcis.marquerLanceur.aide"),
                                  chemin: \.marquerLanceurHotKey)
            }
        }
    }

    /// Ce que les touches posent dans le presse-papiers.
    private var copier: some View {
        Bloc {
            RaccourciReglable(label: L("zaap.raccourci"), help: L("zaap.raccourci.aide"), chemin: \.zaapHotKey)
                .help(L("zaap.reecriture.aide", ItineraireZaap.ecartZaapDuJeu))
            RaccourciReglable(
                label: prefs.inviteGroupee ? L("raccourcis.invitation.toutes") : L("raccourcis.invitation"),
                help: prefs.inviteGroupee ? L("raccourcis.invitation.toutes.aide") : L("raccourcis.invitation.aide"),
                chemin: \.inviteHotKey)
        }
    }

    private var fenetres: some View {
        Bloc {
            RaccourciReglable(label: L("raccourcis.ranger"), help: L("raccourcis.ranger.aide"), chemin: \.arrangeHotKey)
            RaccourciReglable(label: L("raccourcis.lancerSession"), help: L("raccourcis.lancerSession.aide"), chemin: \.sessionHotKey)
            if !prefs.equipes.isEmpty {
                RaccourciReglable(label: L("raccourcis.equipeSuivante"), help: L("raccourcis.equipeSuivante.aide"), chemin: \.equipeSuivanteHotKey)
            }
        }
    }

    private func confirmerRetablissement() {
        confirmation = Confirmation(titre: L("raccourcis.retablir.confirmation"), detail: L("raccourcis.retablir.detail"),
                                    verbe: L("commun.retablir")) {
            Preferences.shared.resetShortcuts()
            rebind()
        }
    }

    // MARK: - Utilitaires

    private func binding(forSlot slot: Int) -> Binding<HotKey?> {
        Binding(
            get: { slot < prefs.hotKeys.count ? prefs.hotKeys[slot] : nil },
            set: { newValue in
                guard slot < prefs.hotKeys.count else { return }
                prefs.hotKeys[slot] = newValue
                rebind()
            }
        )
    }

    private func rebind() { HotKeyManager.shared.rebind() }
}
