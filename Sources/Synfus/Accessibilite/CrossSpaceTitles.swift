import CoreGraphics
import Foundation

/// Titres de fenêtres lus par `CGWindowListCopyWindowInfo` — la seule API qui
/// voit les fenêtres des espaces inactifs, là où `kAXWindows` rend une liste
/// vide.
///
/// Les titres n'y figurent qu'avec l'autorisation « Enregistrement de
/// l'écran », celle des aperçus. Elle n'est **jamais demandée ici** : sans
/// elle, la lecture rend simplement rien et la limite documentée demeure — un
/// client déjà sur un espace inactif au démarrage reste invisible jusqu'à ce
/// qu'on y bascule une fois.
enum CrossSpaceTitles {

    /// Le premier titre de fenêtre plausible de chaque pid demandé. Le filtre
    /// de taille écarte info-bulles et panneaux de service, comme
    /// `isGameWindow` côté Accessibilité.
    static func read(pids: Set<pid_t>) -> [pid_t: String] {
        guard !pids.isEmpty, CGPreflightScreenCaptureAccess(),
              let infos = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID)
                  as? [[String: Any]]
        else { return [:] }

        var titles: [pid_t: String] = [:]
        for info in infos {
            guard let fenetre = fenetreDeJeu(info, parmi: pids), titles[fenetre.pid] == nil,
                  let title = info[kCGWindowName as String] as? String, !title.isEmpty
            else { continue }
            titles[fenetre.pid] = title
        }
        return titles
    }

    /// Parmi `pids`, ceux qui ont une fenêtre de jeu **à l'écran** en ce
    /// moment. Sans autorisation : propriétaire, calque et cadre sont livrés à
    /// tous, seuls les titres exigent l'enregistrement de l'écran. Et sans
    /// Accessibilité : c'est le serveur de fenêtres qui répond, pas le client
    /// — un client gelé ne peut pas faire attendre cette lecture.
    static func affiches(parmi pids: Set<pid_t>) -> Set<pid_t> {
        Set(fenetresAffichees(parmi: pids).map(\.pid))
    }

    /// Le cadre de la plus grande fenêtre de jeu à l'écran du processus, en
    /// coordonnées globales AX (origine en haut à gauche de l'écran
    /// principal) : le serveur de fenêtres répond, pas le client.
    static func cadreAffiche(pid: pid_t) -> CGRect? {
        fenetresAffichees(parmi: [pid]).map(\.cadre).max { $0.width * $0.height < $1.width * $1.height }
    }

    /// Le numéro de la plus grande fenêtre de jeu du processus, affichée ou non (un autre espace
    /// plein écran compris) : de quoi la retrouver par l'Accessibilité (`FenetreAutreEspace`).
    static func numeroFenetreDeJeu(pid: pid_t) -> CGWindowID? {
        guard let infos = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]]
        else { return nil }
        return infos.compactMap { fenetreDeJeu($0, parmi: [pid]) }
            .max { $0.cadre.width * $0.cadre.height < $1.cadre.width * $1.cadre.height }?.numero
    }

    private static func fenetresAffichees(parmi pids: Set<pid_t>) -> [(pid: pid_t, numero: CGWindowID, cadre: CGRect)] {
        guard !pids.isEmpty,
              let infos = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                     kCGNullWindowID) as? [[String: Any]]
        else { return [] }
        return infos.compactMap { fenetreDeJeu($0, parmi: pids) }
    }

    /// Une fenêtre de jeu d'un des `pids` : calque normal, taille d'une fenêtre de jeu (le filtre
    /// écarte info-bulles et panneaux de service, comme `isGameWindow` côté Accessibilité).
    private static func fenetreDeJeu(_ info: [String: Any], parmi pids: Set<pid_t>)
        -> (pid: pid_t, numero: CGWindowID, cadre: CGRect)? {
        guard let owner = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
              pids.contains(owner),
              (info[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
              let numero = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
              let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: boundsDict),
              AccessibilityReader.isGameWindow(subrole: nil, size: bounds.size)
        else { return nil }
        return (owner, numero, bounds)
    }
}
