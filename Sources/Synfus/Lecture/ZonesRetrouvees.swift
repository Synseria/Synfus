import CoreGraphics
import Foundation

/// Une lecture qui ne rend rien retrouve seule sa zone (`AutoCalibrage` sur le
/// contenu du perso devant) : une fois par genre et par taille de fenêtre — un
/// OCR du contenu entier coûte —, de nouveau quand le joueur le redemande. Le
/// seul chemin des panneaux vers le calibrage : ils n'envoient plus aux Réglages.
@MainActor
final class ZonesRetrouvees: ObservableObject {
    static let shared = ZonesRetrouvees()

    enum Etat: Equatable, Sendable {
        case recherche
        /// La zone posée : la lecture suivante s'en sert.
        case trouvee
        /// L'élément n'est pas à l'écran, ou rien n'y ressemble.
        case introuvable
    }

    @Published private(set) var etats: [GenreLecture: Etat] = [:]
    private var essais = EssaisDeZone()

    private init() {}

    /// À l'échec d'une lecture de `genre` ; `forcer` : le joueur a demandé de
    /// réessayer. Rend vrai si une zone a été posée (la lecture peut reprendre).
    @discardableResult
    func retrouver(_ genre: GenreLecture, forcer: Bool = false) async -> Bool {
        guard etats[genre] != .recherche else { return false }
        etats[genre] = .recherche
        guard case .success(let image) = await AutoCalibrage.capturer() else {
            etats[genre] = .introuvable
            return false
        }
        guard essais.autorise(genre, largeur: image.width, hauteur: image.height, forcer: forcer) else {
            // Déjà cherchée à cette taille : on ne refait pas l'OCR sans qu'on le demande.
            etats[genre] = .introuvable
            return false
        }
        guard let zone = await AutoCalibrage.detecter(sur: image)[genre] else {
            etats[genre] = .introuvable
            return false
        }
        AutoCalibrage.appliquer([genre: zone], capture: image)
        etats[genre] = .trouvee
        return true
    }

    /// Une lecture réussie : l'état passé ne se montre plus.
    func lu(_ genre: GenreLecture) {
        if etats[genre] != nil { etats[genre] = nil }
    }
}

/// Les recherches de zone déjà faites : une par genre et par taille de
/// capture, sauf redemandée. Pur.
struct EssaisDeZone: Equatable, Sendable {
    /// « genre largeur×hauteur » de chaque recherche faite.
    private var faits: Set<String> = []

    /// Vrai si la recherche peut se faire ; elle compte alors comme faite.
    mutating func autorise(_ genre: GenreLecture, largeur: Int, hauteur: Int, forcer: Bool) -> Bool {
        let essai = "\(genre.rawValue) \(largeur)×\(hauteur)"
        guard forcer || !faits.contains(essai) else { return false }
        faits.insert(essai)
        return true
    }
}
