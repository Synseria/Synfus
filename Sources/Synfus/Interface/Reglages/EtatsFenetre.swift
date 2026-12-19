import Foundation

/// Ce que le Diagnostic dit d'une fenêtre détectée, en petits états (pur) : seulement ce qui est allumé,
/// et l'écart au normal marqué comme tel — le reste, technique, se déplie.
struct EtatFenetre: Equatable {
    let texte: String
    /// Quelque chose cloche : l'état passe en avertissement.
    let ecart: Bool
}

enum EtatsFenetre {
    /// La position lue d'un perso : pas encore lue, illisible malgré un texte lu, ou lue (déjà mise en forme).
    enum Position: Equatable {
        case pasEncore, illisible, lue(String)
    }

    enum Apercu: Equatable {
        case capture, introuvable, pasDemande
    }

    /// `nil` pour une lecture éteinte ou une autorisation absente : rien à en dire.
    static func etats(position: Position?, combat: String?, apercu: Apercu?) -> [EtatFenetre] {
        var etats: [EtatFenetre] = []
        switch position {
        case .lue(let texte): etats.append(EtatFenetre(texte: texte, ecart: false))
        case .illisible: etats.append(EtatFenetre(texte: L("diagnostic.etat.positionIllisible"), ecart: true))
        case .pasEncore: etats.append(EtatFenetre(texte: L("diagnostic.etat.positionAttendue"), ecart: false))
        case nil: break
        }
        if let combat { etats.append(EtatFenetre(texte: combat, ecart: false)) }
        switch apercu {
        case .capture: etats.append(EtatFenetre(texte: L("diagnostic.etat.apercu"), ecart: false))
        case .introuvable: etats.append(EtatFenetre(texte: L("diagnostic.etat.apercuIntrouvable"), ecart: true))
        case .pasDemande, nil: break
        }
        return etats
    }

    /// La durée d'inventaire ne se montre que lente : au-delà, un client gelé la paie.
    static let inventaireLent: TimeInterval = 0.5
}
