import Foundation
import Testing
@testable import Synfus

/// La recherche de la palette, sur la carte intégrée.
struct RecherchePaletteTests {
    @Test("La palette ne propose la forgemagie qu’après activation")
    func forgemagie() {
        var contexte = ContextePalette()
        #expect(!RecherchePalette.divers(contexte).contains { $0.effet == .action(.forgemagie) })
        contexte.forgemagieActive = true
        #expect(RecherchePalette.divers(contexte).contains { $0.effet == .action(.forgemagie) })
    }


    private func contexte(position: PositionCarte? = PositionCarte(x: -2, y: 0, zone: "Amakna"),
                          etiquettes: [String: String] = [:], favoris: Set<String> = []) -> ContextePalette {
        var contexte = ContextePalette()
        contexte.position = position
        contexte.zaaps = ZaapsSitues(CatalogueZaaps.actifs(base: CarteDuJeu.integree.zaaps, ajoutes: [], choix: [:]),
                                     reseau: ReseauSousZones(CarteDuJeu.integree))
        contexte.lieux = CarteDuJeu.integree.lieux
        contexte.etiquettes = etiquettes
        contexte.favoris = favoris
        contexte.invitationEquipe = "/invite Bram; /invite Cob"
        contexte.invitations = [(nom: "Bram", commande: "/invite Bram"), (nom: "Cob", commande: "/invite Cob")]
        return contexte
    }

    private func premiere(_ requete: String, _ contexte: ContextePalette) -> EntreePalette? {
        RecherchePalette.entrees(requete, contexte).first
    }

    @Test("Sans rien taper : les zaaps, favoris d'abord puis du plus proche")
    func grille() {
        let amakna = "1:-2,0", bonta = "1:-31,-56"
        let entrees = RecherchePalette.entrees("", contexte(favoris: [bonta]))
        #expect(entrees.allSatisfy { $0.genre == .zaap })
        #expect(entrees.first?.cle == bonta)
        #expect(entrees.dropFirst().first?.cle == amakna)
    }

    @Test("Sans rien taper : les lieux et PNJ favoris avec les zaaps favoris, du plus proche, puis les autres zaaps")
    func grilleDesFavoris() throws {
        let banque = try #require(CarteDuJeu.integree.lieux.first { $0.nom(en: .fr) == "Banque" && $0.zone(en: .fr) == "Bonta" })
        var avecQuetes = contexte(etiquettes: ["pnj:6309": "Ama"], favoris: ["1:-31,-56", banque.cle, "pnj:6309"])
        let passage = { (x: Int, y: Int, quetes: Int) in PNJ.Passage(position: .init(x: x, y: y), carte: nil, sousZone: nil, quetes: Array(0..<quetes)) }
        avecQuetes.quetes = Quetes(
            format: Quetes.formatActuel, date: .now, quetes: [],
            pnjs: [PNJ(id: 6309, noms: ["fr": "Amayiro"], passages: [passage(-32, -57, 101), passage(0, 0, 1)])],
            objets: [:], monstres: [:], nomsPNJ: [:], sousZones: [:], famillesObjets: [:], familles: [:], emotes: [:],
            titres: [:], metiers: [:], camps: [:])
        let entrees = RecherchePalette.entrees("", avecQuetes)
        let favoris = entrees.prefix { $0.favori }
        #expect(Set(favoris.compactMap(\.cle)) == ["1:-31,-56", banque.cle, "pnj:6309"])
        #expect(favoris.compactMap(\.distance) == favoris.compactMap(\.distance).sorted())
        // Le PNJ n'y paraît qu'une fois, avec son étiquette et le nombre de ses positions.
        let amayiro = try #require(favoris.first { $0.genre == .pnj })
        #expect(amayiro.compte == L("palette.pnj.positions", nombre: 2, 2) && amayiro.detail == nil && amayiro.etiquette == "Ama")
        #expect(entrees.dropFirst(favoris.count).allSatisfy { $0.genre == .zaap && !$0.favori })
        // Chercher son nom le trouve une fois, étoilé.
        #expect(RecherchePalette.entrees("amayiro", avecQuetes).filter(\.favori).count == 1)
    }

    @Test("Une ligne par PNJ : sa position habituelle dite, le nombre de positions, le rang de la plus proche")
    func unePnjParLigne() throws {
        var avecQuetes = contexte()
        let passage = { (x: Int, y: Int, quetes: Int) in
            PNJ.Passage(position: .init(x: x, y: y), carte: 7, sousZone: nil, quetes: Array(0..<quetes))
        }
        avecQuetes.quetes = Quetes(
            format: Quetes.formatActuel, date: .now, quetes: [],
            pnjs: [PNJ(id: 1, noms: ["fr": "Voyageur"], passages: [passage(-32, -57, 5), passage(-2, 1, 1), passage(40, 40, 1)]),
                   PNJ(id: 2, noms: ["fr": "Sédentaire"], passages: [passage(-2, 6, 3)])],
            objets: [:], monstres: [:], nomsPNJ: [:], sousZones: [:], famillesObjets: [:], familles: [:], emotes: [:],
            titres: [:], metiers: [:], camps: [:])
        let pnjs = RecherchePalette.pnjs(avecQuetes)
        #expect(pnjs.map(\.titre) == ["Voyageur", "Sédentaire"] && pnjs.map(\.cle) == ["pnj:1", "pnj:2"])
        let (voyageur, sedentaire) = (pnjs[0], pnjs[1])
        // Plusieurs positions : ni coordonnées, ni trajet, ni vignette — aucun ne vaudrait pour toutes.
        #expect(voyageur.compte == L("palette.pnj.positions", nombre: 3, 3) && voyageur.detail == nil && voyageur.pnj == 1)
        #expect(voyageur.itineraire == nil && voyageur.carte == nil && voyageur.effet == .positions(1))
        // Une seule : la ligne d'avant, qui copie.
        #expect(sedentaire.detail == Coordonnees.texte(-2, 6) && sedentaire.compte == nil && sedentaire.carte == 7)
        #expect(sedentaire.effet != .positions(2) && sedentaire.pnj == 2)
        // Le rang suit la position la plus proche (-2,1), pas l'habituelle, lointaine.
        let proche = try #require(voyageur.distance)
        let loin = try #require(sedentaire.distance)
        #expect(proche < loin)
        let classes = RecherchePalette.entrees("", avecQuetes, filtre: .pnj)
        #expect(classes.map(\.titre) == ["Voyageur", "Sédentaire"])
        #expect(RecherchePalette.entrees("voyageur", avecQuetes).filter { $0.genre == .pnj }.count == 1)
    }

    @Test("Un PNJ se cherche par le lieu de chacune de ses positions, sans que sa ligne les dise")
    func chercheParTousSesLieux() {
        var avecQuetes = contexte()
        let passage = { (x: Int, sousZone: Int) in PNJ.Passage(position: .init(x: x, y: 0), carte: nil, sousZone: sousZone, quetes: [1]) }
        avecQuetes.quetes = Quetes(
            format: Quetes.formatActuel, date: .now, quetes: [],
            pnjs: [PNJ(id: 1, noms: ["fr": "Voyageur"], passages: [passage(1, 10), passage(2, 11)])],
            objets: [:], monstres: [:], nomsPNJ: [:],
            sousZones: ["10": SousZoneNommee(noms: ["fr": "Village d'Amakna"], zone: ["fr": "Amakna"]),
                        "11": SousZoneNommee(noms: ["fr": "Cimetière des héros"], zone: ["fr": "Brâkmar"])],
            famillesObjets: [:], familles: [:], emotes: [:], titres: [:], metiers: [:], camps: [:])
        let trouves = RecherchePalette.entrees("voyageur cimetiere", avecQuetes).filter { $0.genre == .pnj }
        #expect(trouves.count == 1 && trouves[0].sousTitre == "Village d'Amakna · Amakna")
        #expect(RecherchePalette.entrees("voyageur amakna", avecQuetes).contains { $0.genre == .pnj })
        #expect(!RecherchePalette.entrees("voyageur ailleurs", avecQuetes).contains { $0.genre == .pnj })
    }

    @Test("La vue PNJ au repos : une carte par PNJ, favoris puis habitudes puis proximité, ↵ déplie ceux à plusieurs positions")
    func vuePNJ() throws {
        var avecQuetes = contexte(favoris: ["pnj:1"])
        let passage = { (x: Int, y: Int) in PNJ.Passage(position: .init(x: x, y: y), carte: nil, sousZone: nil, quetes: [1]) }
        let pnj = { (id: Int, nom: String, passages: [PNJ.Passage]) in PNJ(id: id, noms: ["fr": nom], passages: passages) }
        avecQuetes.quetes = Quetes(
            format: Quetes.formatActuel, date: .now, quetes: [],
            pnjs: [pnj(4, "Loin", [passage(30, 30)]), pnj(3, "Proche", [passage(-2, 1)]), pnj(2, "Habitue", [passage(25, 25), passage(26, 26)]),
                   pnj(1, "Favori", [passage(40, 40)]), pnj(5, "Milieu", [passage(-2, 9), passage(-2, 10)])],
            objets: [:], monstres: [:], nomsPNJ: [:], sousZones: [:], famillesObjets: [:], familles: [:], emotes: [:],
            titres: [:], metiers: [:], camps: [:])
        avecQuetes.frequentation = FrequentationPalette(["pnj:2": .init(fois: 3, dernier: 1)])
        let vue = RecherchePalette.entrees("", avecQuetes, filtre: .pnj)
        #expect(vue.map(\.titre) == ["Favori", "Habitue", "Proche", "Milieu", "Loin"])
        // Une seule carte par PNJ ; seuls ceux à plusieurs positions se déplient d'Entrée.
        #expect(vue.count == 5 && Set(vue.map(\.id)).count == 5)
        #expect(vue.filter(\.effet.sePlie).map(\.titre) == ["Habitue", "Milieu"])
    }

    @Test("Monstres et objets du catalogue des quêtes : leur filtre, Entrée déplie où les trouver, après le reste dans « Tout »")
    func monstresEtObjets() throws {
        var avecQuetes = contexte()
        avecQuetes.quetes = Quetes(
            format: Quetes.formatActuel, date: .now, quetes: [], pnjs: [],
            objets: ["7294": ["fr": "Poils de Pétartifoux"], "2179": ["fr": "Dent de dragodinde"]],
            monstres: ["792": ["fr": "Bworkette"], "100": ["fr": "Amakna Bwork"]], nomsPNJ: [:], sousZones: [:],
            famillesObjets: ["2179": 9], familles: ["9": ["fr": "Ressource"]], emotes: [:], titres: [:], metiers: [:], camps: [:])
        let monstres = RecherchePalette.entrees("", avecQuetes, filtre: .creatures)
        #expect(monstres.map(\.titre) == ["Amakna Bwork", "Bworkette"])
        #expect(monstres.last?.effet == .ouTrouver(.monstre(792)) && RecherchePalette.texte(de: .ouTrouver(.monstre(792)), avecQuetes) == nil)
        let objets = RecherchePalette.entrees("", avecQuetes, filtre: .objets)
        #expect(objets.map(\.sousTitre) == ["Ressource", nil])
        #expect(objets.first?.effet == .ouTrouver(.objet(2179)))
        // « amakna » : parmi ce dont le nom répond, zaaps et lieux d'abord, le monstre après ; puis ce qui
        // n'est à Amakna que par son lieu.
        let tout = RecherchePalette.entrees("amakna", avecQuetes).filter { FiltrePalette.famille(de: $0) != nil }
        let parNom = tout.filter { RecherchePalette.Champs($0).nomRepond(["amakna"]) }
        #expect(Array(tout.prefix(parNom.count)) == parNom && parNom.count < tout.count)
        let monstre = try #require(parNom.firstIndex { $0.genre == .monstre })
        #expect(parNom[..<monstre].allSatisfy { !$0.enDernier } && parNom[monstre...].allSatisfy(\.enDernier))
    }

    @Test("Un PNJ sur une carte intérieure est dit « intérieur » : /travel mène devant")
    func interieur() throws {
        var avecQuetes = contexte()
        let passage = { (carte: Int) in PNJ.Passage(position: .init(x: -32, y: -57), carte: carte, sousZone: nil, quetes: [1]) }
        avecQuetes.quetes = Quetes(
            format: Quetes.formatActuel, date: .now, quetes: [],
            pnjs: [PNJ(id: 6309, noms: ["fr": "Amayiro"], passages: [passage(217318404)]),
                   PNJ(id: 1, noms: ["fr": "Dehors"], passages: [passage(1)])],
            objets: [:], monstres: [:], nomsPNJ: [:], sousZones: [:], famillesObjets: [:], familles: [:], emotes: [:],
            titres: [:], metiers: [:], camps: [:])
        avecQuetes.interieurs = CartesInterieures(date: .now, cartes: [217318404])
        let pnjs = RecherchePalette.pnjs(avecQuetes)
        #expect(pnjs.map(\.interieur) == [true, false])
        #expect(!CartesInterieures.vide.contient(nil) && avecQuetes.interieurs.contient(217318404))
        let donnees = try JSONEncoder().encode(avecQuetes.interieurs)
        #expect(CartesInterieures.relire(donnees) == avecQuetes.interieurs && CartesInterieures.relire(Data("{}".utf8)) == nil)
    }

    @Test("Un PNJ hors du Monde des Douze : le /travel seul, sans zaap ni distance d'Amakna")
    func pnjHorsDesDouze() throws {
        var avecQuetes = contexte()
        let douze = try #require(CarteDuJeu.integree.sousZones.first { avecQuetes.reseau.estDuMondeDesDouze($0.id) }?.id)
        let ailleurs = 999_999
        #expect(avecQuetes.reseau.horsDesDouze(ailleurs))
        // La carte pas encore lue ne dit rien du monde : la case est supposée des Douze.
        #expect(!ReseauSousZones.vide.horsDesDouze(ailleurs))
        let passage = { (sousZone: Int) in PNJ.Passage(position: .init(x: 4, y: -3), carte: nil, sousZone: sousZone, quetes: [1]) }
        avecQuetes.quetes = Quetes(
            format: Quetes.formatActuel, date: .now, quetes: [],
            pnjs: [PNJ(id: 1, noms: ["fr": "Incarnam"], passages: [passage(ailleurs)]),
                   PNJ(id: 2, noms: ["fr": "Amakna"], passages: [passage(douze)])],
            objets: [:], monstres: [:], nomsPNJ: [:], sousZones: [:], famillesObjets: [:], familles: [:], emotes: [:],
            titres: [:], metiers: [:], camps: [:])
        let pnjs = RecherchePalette.pnjs(avecQuetes)
        let incarnam = try #require(pnjs.first { $0.titre == "Incarnam" })
        let amakna = try #require(pnjs.first { $0.titre == "Amakna" })
        #expect(incarnam.effet == .copier("/travel 4,-3"))
        #expect(incarnam.distance == nil && incarnam.itineraire == nil)
        #expect(amakna.effet == .trajet(x: 4, y: -3, sousZone: douze))
        #expect(amakna.distance != nil)
    }

    @Test("Un lieu porte sa carte et son pictogramme, un zaap sa carte : la liste en montre la vue")
    func vuesDesCartes() throws {
        let banque = try #require(CarteDuJeu.integree.lieux.first { $0.nom(en: .fr) == "Banque" && $0.zone(en: .fr) == "Bonta" })
        let entree = try #require(RecherchePalette.lieux(contexte()).first { $0.cle == banque.cle })
        #expect(entree.carte == banque.idCarte && entree.pictogramme == banque.gfx && entree.pictogramme != nil)
        let zaap = try #require(premiere("/zaap bonta", contexte()))
        #expect(zaap.carte != nil && zaap.pictogramme == nil)
    }

    @Test("/zaap bonta trouve Cœur immaculé par sa zone")
    func zaapParZone() {
        let entree = premiere("/zaap bonta", contexte())
        #expect(entree?.titre == "Cœur immaculé")
        #expect(entree?.effet == .copier("/zaap -31,-56"))
    }

    @Test("Une étiquette passe devant les noms")
    func etiquette() {
        let entree = premiere("/zaap fri 1", contexte(etiquettes: ["1:-78,-41": "Fri 1", "1:-77,-73": "Fri 2"]))
        #expect(entree?.cle == "1:-78,-41")
    }

    @Test("/travel banque bonta : la banque de Bonta, par le zaap")
    func travelLieu() throws {
        let entree = try #require(premiere("/travel banque bonta", contexte()))
        #expect(entree.titre == "Banque")
        #expect(entree.sousTitre?.contains("Bonta") == true)
        let texte = try #require(RecherchePalette.texte(de: entree.effet, contexte()))
        #expect(texte.hasPrefix("/zaap -31,-56 ; /travel "))
    }

    @Test("Une ligne de trajet dit le zaap retenu et les cartes, ou les cartes à pied")
    func itineraire() throws {
        let bonta = try #require(premiere("/travel banque bonta", contexte()))
        let texte = try #require(RecherchePalette.texte(de: bonta.effet, contexte()))
        #expect(texte.hasPrefix("/zaap -31,-56 ; "))
        let cartes = ItineraireZaap.distance((-31, -56), try #require(ItineraireZaap.cible(dans: String(texte.dropFirst(16)))))
        #expect(bonta.itineraire == L("palette.trajet.via", nombre: cartes, cartes, "Cœur immaculé"))
        let amakna = try #require(RecherchePalette.lieux(contexte()).first {
            $0.titre == "Banque" && $0.detail == Coordonnees.texte(2, -2)
        })
        #expect(amakna.distance == 6 && amakna.itineraire == L("palette.trajet.cartes", nombre: 6, 6))
        #expect(RecherchePalette.texte(de: amakna.effet, contexte()) == "/travel 2,-2")
        // Sans position, ni cartes ni zaap : rien à dire.
        #expect(premiere("/travel banque bonta", contexte(position: nil))?.itineraire == nil)
    }

    @Test("Les surnoms des joueurs : fm, hdv conso")
    func surnoms() {
        #expect(premiere("/travel fm", contexte())?.titre == "Atelier des forgemages")
        #expect(premiere("/travel hdv conso", contexte())?.titre == "Hôtel de vente des consommables")
    }

    @Test("Le lieu le plus proche passe devant à score égal")
    func plusProche() throws {
        let depuisBonta = contexte(position: PositionCarte(x: -31, y: -55, zone: "Bonta"))
        let entree = try #require(premiere("/travel banque", depuisBonta))
        #expect(entree.sousTitre?.contains("Bonta") == true)
    }

    @Test("/travel x,y : le trajet, zaap compris")
    func travelCoordonnees() {
        #expect(premiere("/travel 6,8", contexte(position: PositionCarte(x: -30, y: -40, zone: nil)))?.effet
                == .copier("/zaap 5,7 ; /travel 6,8"))
    }

    @Test("Des coordonnées tapées seules : une ligne « Aller en », le trajet, sans préfixe")
    func coordonneesSeules() throws {
        let depuis = contexte(position: PositionCarte(x: -30, y: -40, zone: nil))
        for texte in ["6,8", "[6,8]", "6 8", " 6, 8 "] {
            let entrees = RecherchePalette.entrees(texte, depuis)
            #expect(entrees.map(\.titre) == [L("palette.allerEn", Coordonnees.texte(6, 8))], "\(texte)")
            #expect(RecherchePalette.texte(de: try #require(entrees.first).effet, depuis) == "/zaap 5,7 ; /travel 6,8")
        }
        #expect(premiere("6,8", contexte(position: nil))?.effet == .trajet(x: 6, y: 8, sousZone: nil))
        #expect(FrequentationPalette.cle(de: try #require(RecherchePalette.entrees("6,8", depuis).first)) == nil)
        #expect(RecherchePalette.entrees("6,8", depuis, filtre: .quetes).isEmpty)
        #expect(!RecherchePalette.entrees("6", depuis).contains { $0.id.hasPrefix("case:") })
    }

    @Test("Le nom d'un perso : une ligne qui le met devant, sa touche au bout ; l'invitation reste à /invite")
    func persos() throws {
        var avecPersos = contexte()
        avecPersos.persos = [
            PersoPalette(slotKey: "1#0", nom: "Bram", classe: "Iop", position: PositionCarte(x: -2, y: 0, zone: nil), touche: "⌘1"),
            PersoPalette(slotKey: "2#0", nom: "Cob", classe: nil, position: nil, touche: "⌘2"),
        ]
        let bram = try #require(premiere("bram", avecPersos))
        #expect(bram.effet == .basculer("1#0") && bram.touche == "⌘1" && bram.classe == "Iop")
        #expect(bram.sousTitre == "Iop · \(Coordonnees.texte(-2, 0))")
        #expect(RecherchePalette.entrees("cob", avecPersos).first?.sousTitre == nil)
        #expect(RecherchePalette.texte(de: bram.effet, avecPersos) == nil)
        #expect(RecherchePalette.entrees("/invite bram", avecPersos).map(\.effet) == [.copier("/invite Bram")])
        // Sans perso connecté, rien ne se propose.
        #expect(!RecherchePalette.entrees("bram", contexte()).contains { $0.effet == .basculer("1#0") })
    }

    @Test("/ liste les commandes ; une commande à argument se complète")
    func commandes() {
        let entrees = RecherchePalette.entrees("/", contexte())
        #expect(entrees.count == CommandeJeu.allCases.count)
        #expect(premiere("/wh", contexte())?.titre == "/whois")
        #expect(premiere("/w", contexte())?.effet == .completer("/w "))
        #expect(premiere("/away", contexte())?.effet == .copier("/away"))
    }

    @Test("% liste les variables, filtrées")
    func variables() {
        #expect(RecherchePalette.entrees("%", contexte()).count == VariableJeu.allCases.count)
        #expect(RecherchePalette.entrees("%vie", contexte()).map(\.titre) == ["%vie%", "%viemax%", "%viep%"])
    }

    @Test("% montre à droite ce que le jeu écrirait, pour ce que Synfus lit ; ↵ copie toujours la variable")
    func valeursDesVariables() throws {
        var lu = contexte(position: PositionCarte(x: -2, y: 0, zone: "Amakna (Pâturages)"))
        lu.perso = "Syl-Ami"
        let valeurs = Dictionary(uniqueKeysWithValues: RecherchePalette.entrees("%", lu).map { ($0.titre, $0.detail) })
        #expect(valeurs["%pos%"] == "[-2,0]" && valeurs["%zone%"] == "Amakna" && valeurs["%souszone%"] == "Pâturages")
        #expect(valeurs["%nom%"] == "Syl-Ami")
        #expect(valeurs["%vie%"] == .some(nil) && valeurs["%guilde%"] == .some(nil))
        let pos = try #require(RecherchePalette.entrees("%pos", lu).first)
        #expect(pos.effet == .copier("%pos%"))
        // Une zone lue sans parenthèse : la zone seule, pas de sous-zone.
        let tronquee = contexte(position: PositionCarte(x: 1, y: 1, zone: "Amakn"))
        #expect(RecherchePalette.entrees("%souszone", tronquee).first?.detail == nil)
        #expect(RecherchePalette.entrees("%zone%", tronquee).first?.detail == "Amakn")
        #expect(RecherchePalette.entrees("%pos", contexte(position: nil)).first?.detail == nil)
    }

    @Test("/invite : toute l'équipe d'abord, puis chacun")
    func invitations() {
        let entrees = RecherchePalette.entrees("/invite", contexte())
        #expect(entrees.map(\.effet) == [.copier("/invite Bram; /invite Cob"), .copier("/invite Bram"), .copier("/invite Cob")])
    }

    @Test("Sans préfixe : un geste")
    func tout() {
        #expect(premiere("ranger", contexte())?.effet == .action(.rangerFenetres))
    }

    @Test("Les accents et la casse ne comptent pas")
    func normalisation() {
        #expect(premiere("/zaap COEUR", contexte())?.titre == "Cœur immaculé")
        #expect(premiere("/zaap eleveurs", contexte())?.titre == "Village des Éleveurs")
    }

    @Test("Les copies récentes : en tête, sans doublon, huit au plus, trouvées en tapant seulement")
    func recents() {
        var recents: [String] = []
        for texte in ["/zaap 1,1", "/zaap 2,2", "/zaap 1,1"] { recents = RecherchePalette.noterRecent(texte, dans: recents) }
        #expect(recents == ["/zaap 1,1", "/zaap 2,2"])
        for index in 0..<20 { recents = RecherchePalette.noterRecent("\(index)", dans: recents) }
        #expect(recents.count == RecherchePalette.nombreDeRecents)
        var avecRecents = contexte()
        avecRecents.recents = ["/travel 12,34"]
        #expect(premiere("travel", avecRecents)?.effet == .copier("/travel 12,34"))
        // Au repos, aucune vue ne les montre : elles ne se trouvent qu'en tapant.
        for filtre in FiltrePalette.allCases {
            #expect(!RecherchePalette.entrees("", avecRecents, filtre: filtre).contains { $0.genre == .recent })
        }
    }

    // MARK: - Filtres et tris

    @Test("Un tri explicite : les zaaps passent devant les lieux, parmi les noms comme parmi les lieux seuls")
    func zaapsDevant() {
        let entrees = RecherchePalette.entrees("amakna", contexte(), tri: .proximite)
        let parNom = entrees.filter { RecherchePalette.Champs($0).nomRepond(["amakna"]) }
        let parLieu = entrees.filter { !RecherchePalette.Champs($0).nomRepond(["amakna"]) }
        for groupe in [parNom, parLieu] {
            let premierLieu = groupe.firstIndex { $0.genre == .lieu }
            let dernierZaap = groupe.lastIndex { $0.genre == .zaap }
            #expect(premierLieu != nil && dernierZaap != nil && dernierZaap! < premierLieu!)
        }
    }

    @Test("Le filtre ne garde qu'une famille ; vide, il liste la famille entière")
    func filtres() {
        let lieux = RecherchePalette.entrees("amakna", contexte(), filtre: .lieux)
        #expect(lieux.contains { $0.genre == .zaap } && lieux.allSatisfy { $0.genre == .zaap || $0.genre == .lieu })
        #expect(RecherchePalette.entrees("", contexte(), filtre: .quetes).isEmpty)
    }

    @Test("La vue Zaaps : tous les zaaps, favoris d'abord puis du plus proche ; le tri y agit")
    func vueZaaps() {
        let bonta = "1:-31,-56"
        let entrees = RecherchePalette.entrees("", contexte(favoris: [bonta]), filtre: .zaaps)
        #expect(entrees.count == RecherchePalette.entrees("", contexte()).count)
        #expect(entrees.allSatisfy { $0.genre == .zaap })
        #expect(entrees.first?.cle == bonta)
        let reste = entrees.dropFirst().compactMap(\.distance)
        #expect(reste == reste.sorted())
        let alphabetique = RecherchePalette.entrees("", contexte(), filtre: .zaaps, tri: .alphabetique).map(\.titre)
        #expect(alphabetique == alphabetique.sorted { $0.localizedStandardCompare($1) == .orderedAscending })
    }

    @Test("Les tris explicites : proximité, alphabétique, type")
    func tris() {
        let proches = RecherchePalette.entrees("/travel banque", contexte(), tri: .proximite).compactMap(\.distance)
        #expect(proches == proches.sorted())
        // Les zaaps, devant, puis les lieux.
        let titres = RecherchePalette.entrees("", contexte(), filtre: .lieux, tri: .alphabetique)
            .filter { $0.genre == .lieu }.map(\.titre)
        #expect(titres == titres.sorted { $0.localizedStandardCompare($1) == .orderedAscending })
        let categories = RecherchePalette.entrees("", contexte(), filtre: .lieux, tri: .type).compactMap(\.categorie)
        #expect(categories == categories.sorted())
    }

    @Test("Ce qui n'est trouvé que par son lieu passe après tout ce dont le nom répond, objets compris",
          arguments: TriPalette.allCases)
    func parLieuApresLesNoms(tri: TriPalette) throws {
        let titres = RecherchePalette.entrees("nidas", try ContexteNidas.contexte(), tri: tri).map(\.titre)
        let premierParLieu = try #require(titres.firstIndex(of: "Léonard"))
        let dernierNom = try #require(titres.lastIndex { $0.localizedCaseInsensitiveContains("nidas") })
        #expect(dernierNom < premierParLieu && titres.firstIndex(of: "Richard le Trésorier")! > dernierNom)
    }

    @Test("Le nom répond par l'étiquette, le titre, un surnom ou un morceau du titre ; le lieu seul ne suffit pas")
    func nomRepond() {
        let champs = RecherchePalette.Champs(titre: "Hôtel de vente des ressources", etiquette: "Mon HDV", lieu: "Bonta")
        #expect(champs.nomRepond(["hotel"]) && champs.nomRepond(["mon"]) && champs.nomRepond(["res"]))
        #expect(champs.nomRepond(["vent"]) && champs.nomRepond(["bonta", "hotel"]))
        #expect(!champs.nomRepond(["bonta"]))
    }

    @Test("Sur la case du perso : la ligne le dit par un repère, le trajet se tait ; ailleurs, rien")
    func ici() throws {
        let village = try #require(RecherchePalette.entrees("/travel village d'amakna", contexte()).first { $0.detail == Coordonnees.texte(-2, 0) })
        #expect(village.ici && village.itineraire == nil)
        let loin = try #require(RecherchePalette.entrees("/travel", contexte()).first { $0.detail != Coordonnees.texte(-2, 0) })
        #expect(!loin.ici)
        #expect(RecherchePalette.zaaps(contexte()).filter(\.ici).map(\.detail) == [Coordonnees.texte(-2, 0)])
        // Un zaap d'Incarnam aux coordonnées du perso, qui est à Amakna : pas ici.
        let reseau = ReseauSousZones(CarteDuJeu.integree)
        let incarnam = try #require(CarteDuJeu.integree.zaaps.first { $0.idSousZone != nil && reseau.horsDesDouze($0.idSousZone) })
        var enFace = contexte(position: PositionCarte(x: incarnam.x, y: incarnam.y, zone: "Amakna"))
        enFace.zaaps = ZaapsSitues(enFace.zaaps.liste + [incarnam], reseau: reseau)
        #expect(!RecherchePalette.zaaps(enFace).contains { $0.ici && $0.cle == incarnam.cle })
        #expect(!RecherchePalette.entrees("/travel", enFace).contains { $0.ici && $0.cle == incarnam.cle })
        // Hors du Monde des Douze, sans trajet : le repère seul le dit.
        let nidas = RecherchePalette.entrees("nidas", try ContexteNidas.contexte())
        #expect(nidas.first { $0.titre == "Léonard" }?.ici == true)
        #expect(nidas.first { $0.titre == "Richard le Trésorier" }?.ici == false)
        #expect(nidas.first(where: \.estBoss)?.ici == true)
    }

    @Test("Les premiers d'une liste : ceux du tri complet, ex aequo dans leur ordre d'arrivée")
    func premiers() {
        var generateur = SystemRandomNumberGenerator()
        for _ in 0..<200 {
            let nombres = (0..<Int.random(in: 0...60, using: &generateur)).map { _ in Int.random(in: 0...15, using: &generateur) }
            let elements = Array(nombres.enumerated())
            for limite in [0, 1, 5, 30, 80] {
                let attendus = elements.sorted { $0.element < $1.element }.prefix(limite).map(\.offset)
                #expect(RecherchePalette.premiers(elements, limite) { $0.element < $1.element }.map(\.offset) == attendus)
            }
        }
    }

    @Test("La clé alphabétique range comme localizedStandardCompare : casse, accents, nombres")
    func cleAlphabetique() {
        let titres = ["zaap 10", "Zaap 9", "École", "Ecaflip", "Enutrof", "Éther", "bonta", "Bonta 2", "L'Arche", "Lac",
                      "Œil de Vortex", "Ouginak", "Cœur", "Coffre"]
        let cle = { RecherchePalette.Champs(titre: $0).cleAlphabetique }
        let attendu = titres.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        #expect(titres.sorted { cle($0) < cle($1) } == attendu)
    }
}
