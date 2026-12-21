import Foundation

/// L'API publique de DofusDB, la seule source réseau de Synfus : carte,
/// quêtes, indices de chasse, classes et almanax en viennent. Une requête, la pagination et la
/// règle de téléchargement des listes gardées, écrites une fois.
enum DofusDB {
    struct Page<Element: Decodable>: Decodable {
        let total: Int
        let data: [Element]
    }

    /// Un nom traduit tel que l'API le donne ; Synfus ne parle que fr, en et es.
    struct Noms: Codable, Sendable {
        let fr: String?
        let en: String?
        let es: String?

        var parLangue: [String: String] {
            ["fr": fr, "en": en, "es": es].compactMapValues { $0 }
        }
    }

    /// Le plafond de page de l'API.
    static let parPage = 50
    private static let api = URL(string: "https://api.dofusdb.fr")!

    /// Une adresse en HTTPS chez DofusDB : la seule qu'une réponse de l'API fasse contacter.
    static func estChezDofusDB(_ url: URL) -> Bool {
        url.scheme == api.scheme && url.host() == api.host()
    }

    /// Les seuls champs à rendre : les sous-zones portent la liste de leurs
    /// cartes, dix fois plus lourde que ce qu'on en lit.
    static func selection(_ champs: [String]) -> [URLQueryItem] {
        champs.map { URLQueryItem(name: "$select[]", value: $0) }
    }

    /// La vue d'une carte du jeu, en demi-taille : 955 × 485 pixels (`VueCarte` la réduit).
    static func imageCarte(_ carte: Int) -> URL {
        api.appending(path: "img/maps/0.5/\(carte).jpg")
    }

    /// Le pictogramme d'un repère sur la carte du jeu, par son `Lieu.gfx`.
    static func pictogramme(_ gfx: Int) -> URL {
        api.appending(path: "img/hints/\(gfx).png")
    }

    /// L'emblème d'une classe, par son identifiant DofusDB (`ImagesDofusDB` le garde).
    static func emblemeClasse(_ classe: Int) -> URL {
        api.appending(path: "img/breeds/symbol_\(classe).png")
    }

    /// L'icône d'un objet, par son `iconId`.
    static func imageObjet(_ icone: Int) -> URL {
        api.appending(path: "img/items/\(icone).png")
    }

    /// L'icône d'une caractéristique (« tx_vitality »), servie par le site et non l'API.
    static func iconeCaracteristique(_ asset: String) -> URL {
        URL(string: "https://dofusdb.fr/icons/characteristics")!.appending(path: "\(asset).png")
    }

    /**
     * Donnée à télécharger - Seulement si elle ne l'a jamais été : absente (`nil`), ou valeur vide
     *   datée de `distantPast` (`CarteDuJeu.vide`, `CartesInterieures.vide`)
     * - Une donnée gardée ne se redemande jamais d'elle-même : « Actualiser » et « Vider les
     *   caches » (Général ▸ Avancé) sont les seuls gestes qui la renouvellent.
     */
    static func aTelecharger(_ date: Date?) -> Bool {
        //Absente du disque
        guard let date else { return true }

        //Retour : la date des valeurs vides
        return date == .distantPast
    }

    /// Une liste lue hors du fil principal ne remplace que plus vieille
    /// qu'elle : la lecture du disque, finie après un téléchargement, ne le
    /// défait pas.
    static func remplace(_ date: Date, enPlace: Date?) -> Bool {
        date > enPlace ?? .distantPast
    }

    static func page<Element: Decodable>(_ chemin: String, _ filtres: [URLQueryItem]) async throws -> Page<Element> {
        try await reponse(chemin, filtres)
    }

    /// Une réponse entière, telle que l'API la rend : une page, ou un seul
    /// élément (`almanax`).
    static func reponse<Reponse: Decodable>(_ chemin: String, _ filtres: [URLQueryItem]) async throws -> Reponse {
        var url = URLComponents(url: api.appending(path: chemin), resolvingAgainstBaseURL: false)!
        url.queryItems = filtres
        let (donnees, reponse) = try await URLSession.shared.data(from: url.url!)
        if let http = reponse as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(Reponse.self, from: donnees)
    }

    /// Toutes les pages, plusieurs à la fois : la première dit le total, les
    /// autres partent ensemble, `simultanees` au plus — pour les grandes
    /// listes (quêtes), qu'une page à la fois ferait attendre une minute.
    static func toutesEnParallele<Element: Decodable & Sendable>(
        _ chemin: String, _ filtres: [URLQueryItem], simultanees: Int = 6
    ) async throws -> [Element] {
        func pageA(_ debut: Int) async throws -> Page<Element> {
            try await page(chemin, filtres + [URLQueryItem(name: "$limit", value: "\(parPage)"),
                                              URLQueryItem(name: "$skip", value: "\(debut)")])
        }
        let premiere = try await pageA(0)
        let debuts = Array(stride(from: parPage, to: premiere.total, by: parPage))
        var pages: [Int: [Element]] = [0: premiere.data]
        try await withThrowingTaskGroup(of: (Int, [Element]).self) { groupe in
            var suivant = 0
            func lancer() {
                guard suivant < debuts.count else { return }
                let debut = debuts[suivant]
                suivant += 1
                groupe.addTask { (debut, try await pageA(debut).data) }
            }
            for _ in 0..<simultanees { lancer() }
            while let (debut, elements) = try await groupe.next() {
                pages[debut] = elements
                lancer()
            }
        }
        return pages.keys.sorted().flatMap { pages[$0] ?? [] }
    }

    /// Les éléments dont `champ` vaut l'un des identifiants, `parPage`
    /// identifiants par requête : une URL a sa longueur maximale.
    static func parIdentifiants<Element: Decodable>(
        _ chemin: String, _ ids: some Sequence<Int>, champ: String = "id", _ filtres: [URLQueryItem] = []
    ) async throws -> [Element] {
        let ids = Array(Set(ids)).sorted()
        var elements: [Element] = []
        for debut in stride(from: 0, to: ids.count, by: parPage) {
            let lot = ids[debut..<min(debut + parPage, ids.count)]
            elements += try await toutes(chemin, filtres + lot.map { URLQueryItem(name: "\(champ)[$in][]", value: "\($0)") })
        }
        return elements
    }

    /// Toutes les pages, `parPage` à la fois.
    static func toutes<Element: Decodable>(_ chemin: String, _ filtres: [URLQueryItem]) async throws -> [Element] {
        var elements: [Element] = []
        while true {
            let page: Page<Element> = try await page(
                chemin, filtres + [URLQueryItem(name: "$limit", value: "\(parPage)"),
                                   URLQueryItem(name: "$skip", value: "\(elements.count)")])
            elements += page.data
            if page.data.isEmpty || elements.count >= page.total { return elements }
        }
    }
}
