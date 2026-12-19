import SwiftUI
import SynseriaDesign

/// Onglet Barre : ce que la barre flottante montre et l'aperçu au survol, puis ses boutons.
struct BarreSettings: View {
    @ObservedObject private var prefs = Preferences.shared
    @ObservedObject private var previews = WindowPreviewService.shared

    var body: some View {
        PageASections(.barre) { section in
            switch section {
            case .boutons: boutons
            default: affichage
            }
        }
    }

    private var affichage: some View {
        Bloc {
            if prefs.showPreviewOnHover { LigneAutorisationSiManquante() }
            LigneInterrupteur(titre: L("general.barre.afficher"), isOn: Binding(
                get: { prefs.barVisible },
                set: { prefs.barVisible = $0; FloatingBarController.shared.apply() }
            ))
            .help(L("general.barre.aide"))
            if prefs.barVisible {
                LigneInterrupteur(titre: L("general.barre.seulementDofus"), isOn: Binding(
                    get: { prefs.barOnlyWithDofus },
                    set: { prefs.barOnlyWithDofus = $0; FloatingBarController.shared.updateVisibility() }
                ))
                LigneInterrupteur(titre: L("general.barre.numeros"), isOn: $prefs.showNumbers)
                LigneInterrupteur(titre: L("general.barre.classes"), isOn: $prefs.showClasses)
                if prefs.showNumbers || prefs.showClasses {
                    LigneInterrupteur(titre: L("general.barre.reduire"), aide: L("general.barre.reduire.aide"),
                                      isOn: $prefs.reduirePersosInactifs)
                }
                Ligne(titre: L("general.barre.position")) {
                    Button(L("general.barre.recentrer")) { FloatingBarController.shared.recenter() }
                }
            }
            LigneInterrupteur(titre: L("general.apercus.survol"), aide: L("general.apercus.aide"), isOn: Binding(
                get: { prefs.showPreviewOnHover },
                set: { value in
                    prefs.showPreviewOnHover = value
                    if value, !previews.authorized { previews.requestAuthorization() }
                }
            ))
        }
    }

    private var boutons: some View {
        Bloc {
            ForEach(BoutonBarre.affiches(sauf: [], forgemagieActive: prefs.forgemagieActive), id: \.self) { bouton in
                LigneInterrupteur(titre: bouton.libelle, symbole: bouton.symbole, isOn: Binding(
                    get: { !prefs.boutonsMasques.contains(bouton) },
                    set: { prefs.montrer(bouton, $0) }
                ))
            }
        }
    }
}
