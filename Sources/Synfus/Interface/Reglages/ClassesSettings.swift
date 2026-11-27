import SwiftUI
import UniformTypeIdentifiers
import SynseriaDesign

/// Les classes, dans la page des personnages : la liste tirée de DofusDB et l'icône de chaque classe —
/// l'emblème de DofusDB, ou celle de l'utilisateur, qui prime.
struct BlocsClasses: View {
    @ObservedObject private var icons = ClassesStore.shared

    var body: some View {
        Bloc(paresseux: true) {
            if icons.echec != nil, !icons.chargement {
                Ligne(titre: L("zaap.maj.echec")) {
                    Button(L("commun.reessayer")) { Task { try? await icons.mettreAJour() } }
                }
            }
            ForEach(icons.catalogue.breeds) { breed in
                classRow(breed)
            }
            Text(L("classes.mentionAnkama"))
                .font(Jetons.typoMeta.font)
                .foregroundStyle(Color.jeton(\.encre2))
                .rangee()
        }
    }

    private func classRow(_ breed: DofusClass.Breed) -> some View {
        let custom = icons.icon(forKey: breed.key)
        let provenance = icons.provenance(forKey: breed.key)

        return HStack(spacing: Jetons.espace2) {
            ZStack {
                if let custom {
                    Image(nsImage: custom)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .clipShape(Circle())
                } else {
                    Circle().fill(breed.color)
                    Text(icons.catalogue.abbreviation(for: breed.label))
                        .font(Jetons.typoMicro.font)
                        .foregroundStyle(Color.texteSurClasse)
                }
            }
            .frame(width: Jetons.hauteurCase, height: Jetons.hauteurCase)

            Text(breed.nomLocalise)

            Spacer()

            if custom != nil, let provenance {
                Text(provenance == .tienne ? L("classes.provenance.tienne") : L("classes.provenance.dofusdb"))
                    .font(Jetons.typoMeta.font)
                    .foregroundStyle(Color.jeton(\.encre2))
            }
            // Retirer n'existe que s'il y a une icône posée à retirer.
            if custom != nil, provenance == .tienne {
                Button(L("classes.retirer")) { icons.removeIcon(forKey: breed.key) }
            }
            Button(custom == nil ? L("classes.choisir") : L("classes.remplacer")) { chooseIcon(for: breed) }
        }
        .rangee()
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            drop(providers, for: breed)
        }
    }

    private func chooseIcon(for breed: DofusClass.Breed) {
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

    private func drop(_ providers: [NSItemProvider], for breed: DofusClass.Breed) -> Bool {
        guard let provider = providers.first else { return false }
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
            guard let url else { return }
            Task { @MainActor in
                if !icons.setIcon(from: url, forKey: breed.key) { NSSound.beep() }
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
