import CoreGraphics
import Testing
@testable import Synfus

@Suite("Plateau de combat retrouvé sur une capture")
struct PlateauCombatTests {
    /// Un plateau synthétique : cases beiges en damier de deux tons, joints
    /// sombres d'un pixel, la case `active` cernée d'un liseré blanc, la case
    /// `visee` rouge à liseré blanc, la case `cible` (visée par un sort à cible
    /// unique) cernée comme l'active.
    static func plateau(largeur: Int = 900, hauteur: Int = 560, a: Double, centre: CGPoint,
                        active: (Int, Int)? = nil, visee: (Int, Int)? = nil, cible: (Int, Int)? = nil,
                        chevrons: (case: (Int, Int), coins: Set<Coin>)? = nil, sortArme: Bool = false) -> ImageRVB {
        var pixels = [UInt8](repeating: 0, count: largeur * hauteur * 4)
        for py in 0..<hauteur {
            for px in 0..<largeur {
                let u = (Double(px) - centre.x) / a, v = (Double(py) - centre.y) / (a / 2)
                let fx = (u + v) / 2, fy = (v - u) / 2
                let cx = Int(fx.rounded()), cy = Int(fy.rounded())
                let dx = abs(fx - Double(cx)), dy = abs(fy - Double(cy))
                let bord = max(dx, dy)
                var c: (UInt8, UInt8, UInt8) = (cx + cy) % 2 == 0 ? (238, 214, 170) : (226, 198, 150)
                if sortArme { c = (54, 65, 138) }
                if bord > 0.47 { c = (150, 120, 90) }
                if let visee, (cx, cy) == visee { c = bord > 0.42 ? (250, 250, 250) : (200, 40, 50) }
                if let active, (cx, cy) == active, bord > 0.40, bord <= 0.47 { c = (252, 252, 250) }
                if let cible, (cx, cy) == cible, bord > 0.40, bord <= 0.47 { c = (252, 252, 250) }
                // Chevrons : le liseré sur le tiers de chaque côté près des coins de `coins`, comme en jeu.
                let ddx = fx - Double(cx), ddy = fy - Double(cy)
                if let chevrons, (cx, cy) == chevrons.case, bord > 0.38, bord <= 0.47, min(abs(ddx), abs(ddy)) > 0.2,
                   chevrons.coins.contains(Coin(dx: ddx, dy: ddy)) { c = (252, 252, 250) }
                let i = (py * largeur + px) * 4
                pixels[i] = c.0; pixels[i + 1] = c.1; pixels[i + 2] = c.2; pixels[i + 3] = 255
            }
        }
        return ImageRVB(width: largeur, height: hauteur, pixels: pixels)
    }

    /// Un coin du losange, repéré par le signe des écarts au centre en cases.
    enum Coin: Hashable {
        case haut, droite, bas, gauche

        init(dx: Double, dy: Double) {
            switch (dx > 0, dy > 0) {
            case (false, false): self = .haut
            case (true, false): self = .droite
            case (true, true): self = .bas
            case (false, true): self = .gauche
            }
        }
    }

    @Test("La case active marquée de chevrons aux coins, trois cachés par le perso", arguments: [
        Set<Coin>([.droite]), [.bas], [.droite, .bas], [.haut, .droite, .bas, .gauche]
    ])
    func chevrons(coins: Set<Coin>) throws {
        let centre = CGPoint(x: 431.3, y: 257.8)
        let image = Self.plateau(a: 32, centre: centre, chevrons: ((2, -1), coins))
        let g = try #require(PlateauCombat.grille(image))
        let position = try #require(PlateauCombat.caseActive(image, grille: g))
        let p = GrilleIso.projeter(position.x, position.y, a: CGFloat(g.a), centre: g.centre)
        let attendu = GrilleIso.projeter(2, -1, a: 32, centre: centre)
        #expect(hypot(p.x - attendu.x, p.y - attendu.y) < 4)
    }

    @Test("Chevrons seuls : la case du perso, jamais la case visée au liseré plein")
    func chevronsSeuls() throws {
        let centre = CGPoint(x: 431.3, y: 257.8)
        let image = Self.plateau(a: 32, centre: centre, cible: (-3, 1), chevrons: ((2, -1), [.droite, .bas]))
        let g = try #require(PlateauCombat.grille(image))
        let position = try #require(PlateauCombat.caseActive(image, grille: g, chevronsSeuls: true))
        let p = GrilleIso.projeter(position.x, position.y, a: CGFloat(g.a), centre: g.centre)
        let attendu = GrilleIso.projeter(2, -1, a: 32, centre: centre)
        #expect(hypot(p.x - attendu.x, p.y - attendu.y) < 4)
        // La case visée seule, liseré plein : rien.
        #expect(PlateauCombat.caseActive(Self.plateau(a: 32, centre: centre, cible: (-3, 1)), grille: g, chevronsSeuls: true) == nil)
    }

    /// Deux grilles valent la même si leurs cases coïncident : même `a`, et un
    /// centre de l'une est un centre de l'autre.
    private func coincide(_ g: PlateauCombat.Grille, a: Double, centre: CGPoint) -> Bool {
        guard abs(g.a - a) / a < 0.02 else { return false }
        let (x, y) = GrilleIso.caseSous(centre, a: CGFloat(g.a), centre: g.centre)
        let p = GrilleIso.projeter(x, y, a: CGFloat(g.a), centre: g.centre)
        return hypot(p.x - centre.x, p.y - centre.y) < 0.12 * a
    }

    @Test("La grille d'un damier synthétique, à toutes les tailles", arguments: [18.0, 27.5, 40.0, 49.0])
    func grille(a: Double) throws {
        let centre = CGPoint(x: 431.3, y: 257.8)
        let g = try #require(PlateauCombat.grille(Self.plateau(a: a, centre: centre)))
        #expect(coincide(g, a: a, centre: centre), "\(g)")
    }

    @Test("La case active : le liseré blanc ; pas la case visée, rouge")
    func caseActive() throws {
        let centre = CGPoint(x: 431.3, y: 257.8)
        let image = Self.plateau(a: 32, centre: centre, active: (2, -1), visee: (-3, 1))
        let g = try #require(PlateauCombat.grille(image))
        let position = try #require(PlateauCombat.caseActive(image, grille: g))
        let p = GrilleIso.projeter(position.x, position.y, a: CGFloat(g.a), centre: g.centre)
        let attendu = GrilleIso.projeter(2, -1, a: 32, centre: centre)
        #expect(hypot(p.x - attendu.x, p.y - attendu.y) < 4)
        #expect(PlateauCombat.caseActive(Self.plateau(a: 32, centre: centre, visee: (-3, 1)), grille: g) == nil)
    }

    @Test("La case visée d'un sort, cernée comme le perso : écartée quand le pointeur est passé dessus")
    func caseSousLePointeur() throws {
        let centre = CGPoint(x: 431.3, y: 257.8)
        let image = Self.plateau(a: 32, centre: centre, active: (2, -1), cible: (-3, 1))
        let g = try #require(PlateauCombat.grille(image))
        // Sans le pointeur, deux liserés aussi nets : rien de sûr.
        #expect(PlateauCombat.caseActive(image, grille: g) == nil)
        // Le pointeur sur la case visée : le perso.
        let surCible = GrilleIso.projeter(-3, 1, a: 32, centre: centre)
        let position = try #require(PlateauCombat.caseActive(image, grille: g, pointeur: [surCible]))
        let p = GrilleIso.projeter(position.x, position.y, a: CGFloat(g.a), centre: g.centre)
        let attendu = GrilleIso.projeter(2, -1, a: 32, centre: centre)
        #expect(hypot(p.x - attendu.x, p.y - attendu.y) < 4)
    }

    @Test("Le trajet du pointeur couvre les cases entre ses positions")
    func trajet() {
        let g = PlateauCombat.Grille(a: 32, centre: CGPoint(x: 400, y: 300))
        let depart = GrilleIso.projeter(0, 0, a: 32, centre: g.centre), arrivee = GrilleIso.projeter(3, 0, a: 32, centre: g.centre)
        let cases = PlateauCombat.casesSousLeTrajet([depart, arrivee], grille: g)
        #expect([0, 1, 2, 3].allSatisfy { cases.contains(GrilleIso.Case($0, 0)) })
        #expect(PlateauCombat.casesSousLeTrajet([depart], grille: g) == [GrilleIso.Case(0, 0)])
        #expect(PlateauCombat.casesSousLeTrajet([], grille: g).isEmpty)
    }

    @Test("La période des cases est un pic, jamais le bord de la plage cherchée")
    func picDesScores() {
        // Mesuré en plein écran (période 21 à 130 px) : la pente du décalage nul
        // part du bord à 0,277, les cases font un pic moindre à 62 (0,216).
        let pente = (21...61).map { 0.277 - Double($0 - 21) * 0.0058 }
        let scores = pente + [0.216, 0.213, 0.202, 0.190, 0.177, 0.158] + (68...130).map { 0.135 - Double($0 - 68) * 0.006 }
        #expect(PlateauCombat.pic(scores).map { 21 + $0 } == 62)
        // Le plus haut des pics, pas le premier.
        #expect(PlateauCombat.pic([0.1, 0.2, 0.1, 0.05, 0.4, 0.3]) == 4)
        // Un palier compte pour un pic ; une pente seule n'en a aucun.
        #expect(PlateauCombat.pic([0.1, 0.3, 0.3, 0.2]) == 2)
        #expect(PlateauCombat.pic([0.5, 0.4, 0.3, 0.2]) == nil)
        #expect(PlateauCombat.pic([0.1, 0.2, 0.3, 0.4]) == nil)
        #expect(PlateauCombat.pic([0.3, 0.2]) == nil)
    }

    @Test("Sans damier, pas de grille")
    func sansDamier() {
        let uni = ImageRVB(width: 300, height: 200, pixels: [UInt8](repeating: 128, count: 300 * 200 * 4))
        #expect(PlateauCombat.grille(uni) == nil)
    }

    @Test("Une grille retrouvée sur une autre case coïncide avec la première")
    func coincide() {
        let contenu = CGSize(width: 1600, height: 1000)
        let g = GrilleIso(origine: CGPoint(x: 0.5, y: 0.4), demiLargeur: 0.04, rapport: 1.6)
        let a = 0.04 * 1000
        // Trois cases plus loin (x + 3, y − 1) : mêmes cases.
        let ailleurs = CGPoint(x: (800 + (3 - -1) * a) / 1600, y: (400 + (3 + -1) * a / 2) / 1000)
        #expect(g.coincide(avec: GrilleIso(origine: ailleurs, demiLargeur: 0.0402, rapport: 1.6), contenu: contenu))
        // Une demi-case de côté, ou une autre taille : une autre grille.
        #expect(!g.coincide(avec: GrilleIso(origine: CGPoint(x: (800 + a / 2) / 1600, y: 0.4), demiLargeur: 0.04, rapport: 1.6), contenu: contenu))
        #expect(!g.coincide(avec: GrilleIso(origine: g.origine, demiLargeur: 0.045, rapport: 1.6), contenu: contenu))
    }

    @Test("La grille du sort corrige celle du décor sans perdre la portée ni attendre le tour suivant")
    func changementDeGrille() throws {
        let centre = CGPoint(x: 318, y: 174)
        let fond = Self.plateau(largeur: 640, hauteur: 400, a: 12, centre: centre)
        let sort = Self.plateau(largeur: 640, hauteur: 400, a: 30, centre: centre, visee: (-3, 1),
                                chevrons: ((2, -1), [.droite, .bas]), sortArme: true)
        let taille = CGSize(width: fond.width, height: fond.height)
        var portee = PorteeSort()
        let avant = portee.relever(fond, connue: nil, recaler: true)
        let ancienne = try #require(avant)
        #expect(!portee.sortPrepare)
        let apres = portee.relever(sort, connue: ancienne, recaler: false)
        let grille = try #require(apres)
        #expect(!ancienne.coincide(avec: grille, contenu: taille))
        let pixels = grille.enPixels(image: taille)
        #expect(coincide(pixels, a: 30, centre: centre))
        let joueur = try #require(PlateauCombat.caseActive(sort, grille: pixels, chevronsSeuls: true))
        let position = grille.centre(GrilleIso.Case(joueur.x, joueur.y), contenu: taille)
        let attendu = GrilleIso.projeter(2, -1, a: 30, centre: centre)
        #expect(hypot(position.x - attendu.x, position.y - attendu.y) < 4)
        #expect(portee.sortPrepare)
        #expect(portee.relever(sort, connue: grille, recaler: false) == grille)
        #expect(portee.sortPrepare)
        _ = portee.relever(fond, connue: grille, recaler: false)
        #expect(!portee.sortPrepare)
    }
}
