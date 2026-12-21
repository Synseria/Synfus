import Foundation

/// Les données du jeu tirées de DofusDB — carte, cartes intérieures, quêtes,
/// classes, indices de chasse — relues au lancement par leurs stores, puis revues chaque jour :
/// seule une donnée encore jamais téléchargée (un échec réseau au lancement) se demande
/// (`DofusDB.aTelecharger`). Les renouveler est le geste de l'utilisateur : « Actualiser »,
/// ou « Vider les caches » (`CachesDofusDB`).
@MainActor
enum DonneesDuJeu {
    private static var minuterie: Timer?

    static func start() {
        guard minuterie == nil else { return }
        minuterie = Timer.scheduledTimer(withTimeInterval: 24 * 3600, repeats: true) { _ in
            MainActor.assumeIsolated { rafraichir() }
        }
        minuterie?.tolerance = 3600
    }

    /// La plus ancienne des dates des données : « à jour le … » ne promet pas plus que la moins fraîche.
    nonisolated static func plusAncienne(_ dates: [Date?]) -> Date? { dates.compactMap { $0 }.min() }

    /// Quand les quatre données ont été téléchargées pour la dernière fois ; `nil` tant qu'une manque
    /// (la carte vide porte sa propre date).
    static func dateAJour(carte: Date, quetes: Date?, classes: Date?, indices: Date?) -> Date? {
        let dates = [carte == CarteDuJeu.vide.date ? nil : carte, quetes, classes, indices]
        return dates.contains { $0 == nil } ? nil : plusAncienne(dates)
    }

    /// Le geste de l'utilisateur : tout se redemande, sans attendre la péremption. Un échec se lit dans
    /// l'état de la donnée (`echec`), montré par sa section.
    static func actualiser() async {
        async let carte: Void = { try? await CarteStore.shared.mettreAJour() }()
        async let interieurs: Void = CarteStore.shared.mettreAJourInterieurs()
        async let quetes: Void = { try? await QuetesStore.shared.mettreAJour() }()
        async let classes: Void = { try? await ClassesStore.shared.mettreAJour() }()
        async let indices: Void = ChasseModele.shared.chargerIndices(forcer: true)
        _ = await (carte, interieurs, quetes, classes, indices)
    }

    private static func rafraichir() {
        CarteStore.shared.rafraichir()
        QuetesStore.shared.preparer()
        ClassesStore.shared.rafraichir()
        Task { await ChasseModele.shared.chargerIndices() }
    }
}
