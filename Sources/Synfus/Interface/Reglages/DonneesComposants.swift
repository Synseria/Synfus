import SwiftUI
import SynseriaDesign

/// Les briques des listes de données (Zaaps, Lieux, PNJ) : l'étiquette, le favori, le trajet.

/// Les données du jeu tirées de DofusDB, en une ligne : la plus ancienne de leurs dates, le geste qui
/// relance les quatre (`DonneesDuJeu.actualiser`) et celui qui vide tous les caches
/// (`CachesDofusDB.vider`). Un échec se dit dans la section de la donnée.
struct LigneDonneesDuJeu: View {
    @ObservedObject private var carte = CarteStore.shared
    @ObservedObject private var quetes = QuetesStore.shared
    @ObservedObject private var classes = ClassesStore.shared
    @ObservedObject private var chasse = ChasseModele.shared
    @State private var enCours = false

    /**
     * Lancement d'un geste sur les données - Un seul à la fois, l'indicateur pendant ce temps
     */
    private func lancer(_ geste: @escaping @MainActor () async -> Void) {
        //Indicateur, geste, puis fin
        enCours = true
        Task {
            await geste()
            enCours = false
        }
    }

    var body: some View {
        let date = DonneesDuJeu.dateAJour(carte: carte.carte.date, quetes: quetes.quetes?.date, classes: classes.date,
                                         indices: chasse.dateIndices)
        Ligne(titre: L("reglages.donneesDuJeu"),
              etat: date.map { L("donnees.date", $0.formatted(date: .abbreviated, time: .omitted)) },
              aide: L("donnees.aide")) {
            HStack(spacing: Jetons.espace2) {
                if enCours { ProgressView().controlSize(.small) }
                Button(L("donnees.vider")) { lancer { await CachesDofusDB.vider() } }
                    .disabled(enCours)
                Button(L("donnees.actualiser")) { lancer { await DonneesDuJeu.actualiser() } }
                    .disabled(enCours)
            }
        }
    }
}

/// L'étiquette libre d'un zaap ou d'un lieu : la pastille, ou l'icône qui l'écrit au clic.
struct BoutonEtiquette: View {
    let cle: String
    @ObservedObject private var prefs = Preferences.shared
    @State private var edition = false
    @State private var texte = ""

    var body: some View {
        Button { texte = prefs.etiquettes[cle] ?? ""; edition = true } label: {
            if let etiquette = prefs.etiquettes[cle] {
                Badge(texte: etiquette, ton: .accent)
            } else {
                Image(systemName: "tag").foregroundStyle(Color.jeton(\.encre2))
                    .aide(L("palette.reglages.etiquette"))
            }
        }
        .buttonStyle(.plain)
        .curseurDeClic(true)
        .popover(isPresented: $edition, arrowEdge: .bottom) {
            HStack(spacing: Jetons.espace2) {
                TextField(L("palette.etiquette.exemple"), text: $texte)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 160)
                    .onSubmit(valider)
                Button(L("palette.reglages.ok"), action: valider)
            }
            .padding(Jetons.espace2)
            .racineSynfus()
        }
    }

    private func valider() {
        let propre = texte.trimmingCharacters(in: .whitespaces)
        prefs.etiquettes[cle] = propre.isEmpty ? nil : propre
        edition = false
    }
}

/// L'étoile d'un zaap ou d'un lieu.
struct BoutonFavori: View {
    let cle: String
    @ObservedObject private var prefs = Preferences.shared

    var body: some View {
        let favori = prefs.estFavori(cle)
        Button { prefs.basculerFavori(cle) } label: {
            Image(systemName: favori ? "star.fill" : "star")
                .foregroundStyle(favori ? Color.jeton(\.accentTexte) : Color.jeton(\.encre2))
        }
        .buttonStyle(.borderless)
        .aide(favori ? L("zaap.favori.retirer") : L("zaap.favori.ajouter"))
    }
}

/// Copier le trajet vers une case, zaap compris dans le Monde des Douze — le
/// geste des listes. La sous-zone dit si la case en est (`ReseauSousZones.horsDesDouze`).
struct BoutonTrajet: View {
    let x: Int
    let y: Int
    let sousZone: Int?
    @StateObject private var copie = SignalCopie()

    private var dansLesDouze: Bool { !CarteStore.shared.reseau.horsDesDouze(sousZone) }

    var body: some View {
        Button {
            ZaapClipboard.shared.copierTrajet(vers: (x, y), sousZone: sousZone, dansLesDouze: dansLesDouze)
            copie.signaler("trajet")
        } label: {
            HStack(spacing: Jetons.espace1) {
                Text(Coordonnees.texte(x, y)).font(Jetons.typoCode.font)
                IconeCopie(icone: "doc.on.clipboard", copie: copie.affiche("trajet"))
            }
            .foregroundStyle(Color.jeton(\.encre2))
        }
        .buttonStyle(.borderless)
        .help(dansLesDouze ? L("ouTrouver.copierTrajet") : L("trajet.copier.horsDesDouze"))
    }
}

/// Les vues des cartes, partout à la fois : vignettes de la palette, des
/// listes et du panneau des quêtes, fonds des zaaps. Sur chaque page qui en
/// montre, un seul réglage derrière.
struct InterrupteurVuesCartes: View {
    @ObservedObject private var prefs = Preferences.shared

    var body: some View {
        LigneInterrupteur(titre: L("vuesCartes"), aide: L("vuesCartes.aide"), isOn: $prefs.vuesCartes)
    }
}
