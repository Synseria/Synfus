import SwiftUI
import SynseriaDesign

/// Ce que Synfus fait quand il change de personnage : la réaction à un appel, l'enchaînement au clic, le
/// clignotement. Des comportements, pas des touches (celles-ci sont dans Raccourcis).
struct BlocBascule: View {
    @ObservedObject private var prefs = Preferences.shared
    @ObservedObject private var clicks = ClickAdvanceWatcher.shared

    var body: some View {
        Bloc {
            Ligne(titre: L("raccourcis.attention.reaction"), aide: aideAttention) {
                SelecteurEnListe(L("raccourcis.attention.reaction"), selection: $prefs.attentionAction,
                                 options: AttentionAction.allCases.map { ($0, $0.label) })
                    .fixedSize()
            }
            Ligne(titre: L("raccourcis.enchainer.bascule"),
                  aide: L("raccourcis.enchainer.aide") + "\n\n" + L("raccourcis.enchainer.touche.aide")) {
                HStack(spacing: Jetons.espace2) {
                    if prefs.advanceOnClick {
                        SelecteurEnListe(L("raccourcis.enchainer.touche"), selection: $prefs.advanceModifier,
                                         options: ClickModifier.allCases.map { ($0, $0.label) })
                            .fixedSize()
                    }
                    Toggle(L("raccourcis.enchainer.bascule"), isOn: Binding(
                        get: { prefs.advanceOnClick },
                        set: { prefs.advanceOnClick = $0; ClickAdvanceWatcher.shared.apply() }
                    ))
                    .labelsHidden()
                    .toggleStyle(.interrupteur)
                }
            }
            if prefs.advanceOnClick {
                Ligne(titre: L("raccourcis.enchainer.clicsCaptes"),
                      etat: clicks.lastModifiers.map { L("raccourcis.enchainer.dernierClic", $0) },
                      aide: clicks.seenClicks == 0 ? L("raccourcis.enchainer.clicsCaptes.aide") : nil) {
                    Text("\(clicks.seenClicks)")
                        .monospacedDigit()
                        .foregroundStyle(clicks.seenClicks == 0 ? Color.jeton(\.avertissement) : Color.jeton(\.encre2))
                }
            }
            LigneInterrupteur(titre: L("raccourcis.signalerBascule"), aide: L("raccourcis.signalerBascule.aide"),
                              isOn: $prefs.signalerBascule)
        }
    }

    private var aideAttention: String {
        let reactions = AttentionAction.allCases.map { "\($0.label)\n\($0.explanation)" }
        return ([L("raccourcis.attention.aide")] + reactions).joined(separator: "\n\n")
    }
}
