import SwiftUI
import SynseriaDesign

/// Onglet Lieux : ce que la carte du jeu porte — les zaaps à activer, les lieux, les PNJ que les quêtes
/// situent —, une liste à la fois.
struct LieuxSettings: View {
    var body: some View {
        PageASections(.lieux) { section in
            switch section {
            case .zaaps: BlocZaaps()
            case .lieux: BlocLieux()
            default: ListePNJ()
            }
        }
    }
}

/// Ce qu'un bloc de données dit tant qu'il n'a rien à lister : l'attente, ou l'échec (« Nom indisponible »,
/// « Réessayer », sans la cause) ; `nil` quand la liste est là.
@MainActor
private func etatDesQuetes(_ store: QuetesStore, indisponibles: String) -> EtatDeBloc? {
    guard store.quetes == nil else { return nil }
    if store.echec != nil, !store.chargement {
        return EtatDeBloc(texte: indisponibles, geste: L("commun.reessayer")) { Task { try? await store.mettreAJour() } }
    }
    return EtatDeBloc(texte: L("commun.chargement"), attente: true)
}

/// Les PNJ que les quêtes situent, et chaque case où elles les placent — la plus citée d'abord, avec sa
/// zone et la vue de sa carte ; un clic copie le trajet.
private struct ListePNJ: View {
    @ObservedObject private var store = QuetesStore.shared
    @State private var filtre = ""

    private static let limite = 150

    var body: some View {
        let langue = L10n.courante.langue
        let pnjs = montres(langue)
        Bloc(paresseux: true) {
            if let etat = etatDesQuetes(store, indisponibles: L("pnj.indisponibles")) {
                etat
            } else {
                ChampFiltre(invite: L("pnj.filtrer"), texte: $filtre).rangee()
                if pnjs.isEmpty { EtatDeBloc.aucun(L("pnj.aucun"), recherche: filtre) }
                ForEach(pnjs.prefix(Self.limite), id: \.id) { pnj in
                    fiche(pnj, langue)
                }
                if pnjs.count > Self.limite {
                    Text(L("lieux.affiner", pnjs.count)).foregroundStyle(Color.jeton(\.encre2)).rangee()
                }
            }
        }
    }

    private func fiche(_ pnj: PNJ, _ langue: Langue) -> some View {
        VStack(alignment: .leading, spacing: Jetons.espace1) {
            HStack(spacing: Jetons.espace2) {
                Text(Lieu.traduit(pnj.noms, langue) ?? "?").font(Jetons.typoTitreCarte.font)
                Spacer()
                BoutonEtiquette(cle: pnj.cle)
                BoutonFavori(cle: pnj.cle)
            }
            ForEach(Array(pnj.passages.enumerated()), id: \.offset) { rang, passage in
                HStack(spacing: Jetons.espace2) {
                    Text(lieu(passage, langue)).foregroundStyle(rang == 0 ? Color.jeton(\.encre) : Color.jeton(\.encre2))
                    Text(L("pnj.quetes", nombre: passage.quetes.count, passage.quetes.count)).font(Jetons.typoMeta.font).foregroundStyle(Color.jeton(\.encre2))
                    Spacer()
                    BoutonTrajet(x: passage.position.x, y: passage.position.y, sousZone: passage.sousZone)
                    if let carte = passage.carte { MiniatureCarte(carte: carte) }
                }
                .font(Jetons.typoMeta.font)
            }
        }
        .rangee()
    }

    private func lieu(_ passage: PNJ.Passage, _ langue: Langue) -> String {
        guard let sousZone = passage.sousZone.flatMap({ store.quetes?.sousZones[String($0)] }) else {
            return L("pnj.zoneInconnue")
        }
        return [Lieu.traduit(sousZone.noms, langue), Lieu.traduit(sousZone.zone, langue)]
            .compactMap { $0 }.joined(separator: " · ")
    }

    private func montres(_ langue: Langue) -> [PNJ] {
        ListesReglages.pnjs.elements(
            source: [AnyHashable(store.quetes?.date), AnyHashable(langue)], filtre: filtre,
            trier: { store.pnjsTries },
            champs: { RecherchePalette.Champs(titre: Lieu.traduit($0.noms, langue) ?? "") })
    }
}
