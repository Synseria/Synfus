import SwiftUI
import SynseriaDesign

/// Les briques des onglets de données (Zaaps, Lieux, Quêtes, PNJ, Classes) : d'où
/// vient la liste et le bouton qui la met à jour, l'étiquette, le favori.

/// La carte du jeu (zaaps et lieux) : sa date, son contenu, sa mise à jour.
struct SourceCarte: View {
    @ObservedObject private var carte = CarteStore.shared
    @State private var miseAJour = false
    @State private var echec: String?

    var body: some View {
        Ligne(titre: echec.map { _ in L("zaap.maj.echec") }
                ?? L("zaap.maj.date", carte.carte.date.formatted(date: .abbreviated, time: .shortened)),
              etat: L("palette.reglages.carte.contenu", carte.carte.lieux.count, carte.carte.zaaps.count),
              aide: L("zaap.maj.aide")) {
            HStack(spacing: Jetons.espace2) {
                if miseAJour { ProgressView().controlSize(.small) }
                Button(L("zaap.maj")) {
                    miseAJour = true
                    echec = nil
                    Task {
                        do { try await carte.mettreAJour() } catch { echec = error.localizedDescription }
                        miseAJour = false
                    }
                }
                .disabled(miseAJour)
            }
        }
    }
}

/// Les quêtes (et les PNJ qu'elles situent) : date, contenu, mise à jour.
struct SourceQuetes: View {
    @ObservedObject private var quetes = QuetesStore.shared

    var body: some View {
        Ligne(titre: titre,
              etat: quetes.quetes.map { L("palette.reglages.quetes.contenu", $0.quetes.count, $0.pnjs.count) },
              aide: L("palette.reglages.quetes.aide")) {
            HStack(spacing: Jetons.espace2) {
                if quetes.chargement { ProgressView().controlSize(.small) }
                Button(L("palette.reglages.quetes.maj")) { Task { try? await quetes.mettreAJour() } }
                    .disabled(quetes.chargement)
            }
        }
        .onAppear { quetes.preparer() }
    }

    private var titre: String {
        if quetes.echec != nil { return L("zaap.maj.echec") }
        guard let date = quetes.quetes?.date else { return L("palette.reglages.quetes.aucune") }
        return L("palette.reglages.quetes.date", date.formatted(date: .abbreviated, time: .shortened))
    }
}

/// Les classes (noms et emblèmes) : date, contenu, mise à jour.
struct SourceClasses: View {
    @ObservedObject private var classes = ClassesStore.shared

    var body: some View {
        Ligne(titre: titre, etat: L("classes.maj.contenu", classes.catalogue.breeds.count), aide: L("classes.maj.aide")) {
            HStack(spacing: Jetons.espace2) {
                if classes.chargement { ProgressView().controlSize(.small) }
                Button(L("classes.maj")) { Task { try? await classes.mettreAJour() } }
                    .disabled(classes.chargement)
            }
        }
    }

    private var titre: String {
        if classes.echec != nil { return L("zaap.maj.echec") }
        guard let date = classes.date else { return L("classes.maj.aucune") }
        return L("classes.maj.date", date.formatted(date: .abbreviated, time: .shortened))
    }
}

/// Les indices de la chasse au trésor : leur date, ou leur échec — le nom et le geste, sans la cause.
struct SourceIndices: View {
    @ObservedObject private var modele = ChasseModele.shared

    var body: some View {
        if modele.echecIndices != nil, !modele.chargementIndices {
            Ligne(titre: L("chasse.indices.indisponibles")) {
                Button(L("commun.reessayer")) { Task { await modele.chargerIndices(forcer: true) } }
            }
        } else {
            Ligne(titre: L("chasse.indices"), etat: source) {
                HStack(spacing: Jetons.espace2) {
                    if modele.chargementIndices { ProgressView().controlSize(.small) }
                    Button(L("chasse.indices.maj")) { Task { await modele.chargerIndices(forcer: true) } }
                        .disabled(modele.chargementIndices)
                }
            }
        }
    }

    private var source: String {
        guard let date = modele.dateIndices else { return L("chasse.indices.aucune") }
        return L("chasse.indices.date", modele.indices.count,
                 date.formatted(date: .abbreviated, time: .omitted))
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
