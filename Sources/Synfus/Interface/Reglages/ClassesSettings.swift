import SwiftUI
import UniformTypeIdentifiers
import SynseriaDesign

/// Les classes : une grille d'emblèmes, DofusDB ou celui de l'utilisateur, qui prime. Un clic ouvre le
/// sélecteur d'image, un fichier déposé sur l'emblème le remplace, et un emblème remplacé se retire par
/// son « × » au survol.
struct BlocsClasses: View {
    @ObservedObject private var icons = ClassesStore.shared

    var body: some View {
        Bloc {
            if icons.echec != nil, !icons.chargement {
                Ligne(titre: L("zaap.maj.echec")) {
                    Button(L("commun.reessayer")) { Task { try? await icons.mettreAJour() } }
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: Jetons.espace7 + Jetons.espace5), spacing: Jetons.espace3)],
                      spacing: Jetons.espace3) {
                ForEach(icons.catalogue.breeds) { CelluleClasse(breed: $0) }
            }
            .rangee()
            Text(L("classes.mentionAnkama"))
                .font(Jetons.typoMeta.font)
                .foregroundStyle(Color.jeton(\.encre2))
                .rangee()
        }
    }
}

/// Une classe de la grille : son emblème rond et son nom dessous.
private struct CelluleClasse: View {
    let breed: DofusClass.Breed
    @ObservedObject private var icons = ClassesStore.shared
    @State private var survole = false

    var body: some View {
        let custom = icons.icon(forKey: breed.key)
        let remplacee = custom != nil && icons.provenance(forKey: breed.key) == .tienne
        VStack(spacing: Jetons.espace1) {
            Button(action: choisir) {
                emblem(custom)
                    .frame(width: Jetons.espace7, height: Jetons.espace7)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .curseurDeClic(true)
            .aide(L("classes.iconePour", breed.nomLocalise))
            .overlay(alignment: .topTrailing) {
                if remplacee, survole {
                    Button { icons.removeIcon(forKey: breed.key) } label: {
                        Image(systemName: "xmark.circle.fill")
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(Color.jeton(\.encre), Color.jeton(\.creux))
                    }
                    .buttonStyle(.plain)
                    .curseurDeClic(true)
                    .aide(L("classes.retirer"))
                }
            }
            Text(breed.nomLocalise)
                .font(Jetons.typoMeta.font)
                .foregroundStyle(Color.jeton(\.encre2))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .onHover { survole = $0 }
        .onDrop(of: [.fileURL], isTargeted: nil) { deposer($0) }
    }

    private func emblem(_ custom: NSImage?) -> some View {
        ZStack {
            if let custom {
                Image(nsImage: custom).resizable().interpolation(.high).scaledToFill().clipShape(Circle())
            } else {
                Circle().fill(breed.color)
                Text(icons.catalogue.abbreviation(for: breed.label))
                    .font(Jetons.typoCorps.font)
                    .foregroundStyle(Color.texteSurClasse)
            }
        }
    }

    private func choisir() {
        let panel = NSOpenPanel()
        panel.title = L("classes.iconePour", breed.nomLocalise)
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false

        guard panel.runModal() == .OK, let url = panel.url else { return }
        if !icons.setIcon(from: url, forKey: breed.key) {
            NSSound.beep()
        }
    }

    private func deposer(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        let cle = breed.key
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
            guard let url else { return }
            Task { @MainActor in
                if !icons.setIcon(from: url, forKey: cle) { NSSound.beep() }
            }
        }
        return true
    }
}

/// Le dossier où se posent les icônes de l'utilisateur : le recharger, l'ouvrir.
struct DossierDesIcones: View {
    @ObservedObject private var icons = ClassesStore.shared

    var body: some View {
        Ligne(titre: L("classes.dossier")) {
            HStack(spacing: Jetons.espace2) {
                Button(L("classes.recharger")) { icons.reloadAll() }
                Button(L("classes.ouvrirDossier")) { NSWorkspace.shared.open(icons.directory) }
            }
        }
    }
}
