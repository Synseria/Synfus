import Foundation

/**
 * Mesures de la lecture de l'atelier - Capture, OCR, et délais depuis le dernier clic, pour le Diagnostic
 *
 * Le délai d'un clic se découpe en deux : jusqu'à la première image qui
 * change (le jeu, puis la capture), puis jusqu'au conseil rendu (OCR et
 * calcul). À part de `ForgemagieModele` : publiées à chaque capture, elles ne
 * font pas redessiner le panneau.
 */
@MainActor
final class DiagnosticFM: ObservableObject {
    static let shared = DiagnosticFM()

    /** Mesures publiées, en millisecondes **/
    struct Mesures: Equatable {
        var capturesParSeconde = 0
        var captureMs = 0
        var ocrMs = 0
        var clicChangementMs: Int?
        var clicConseilMs: Int?
    }

    @Published private(set) var mesures = Mesures()
    /** Captures de la dernière seconde **/
    private var captures: [Date] = []
    /** Dernier clic, et s'il a déjà vu l'image changer **/
    private var dernierClic: Date?
    private var changementVu = false

    private init() {}

    /**
     * Capture faite - Sa durée et la cadence
     */
    func capture(_ duree: TimeInterval) {
        //Captures de la dernière seconde
        let maintenant = Date()
        captures.append(maintenant)
        captures.removeAll { maintenant.timeIntervalSince($0) > 1 }

        //Mesures publiées
        mesures.capturesParSeconde = captures.count
        mesures.captureMs = Self.ms(duree)
    }

    /**
     * OCR fait - Sa durée
     */
    func ocr(_ duree: TimeInterval) {
        //Durée publiée
        mesures.ocrMs = Self.ms(duree)
    }

    /**
     * Gestion d'un clic dans l'atelier - Départ des deux délais
     */
    func clic() {
        //Départ, délais effacés
        dernierClic = Date()
        changementVu = false
        mesures.clicChangementMs = nil
        mesures.clicConseilMs = nil
    }

    /**
     * Image changée - Le premier changement après le clic donne le premier délai
     */
    func changement() {
        //Arrêt sans clic, ou changement déjà vu
        guard let dernierClic, !changementVu else { return }

        //Délai du clic à l'image changée
        changementVu = true
        mesures.clicChangementMs = Self.ms(Date().timeIntervalSince(dernierClic))
    }

    /**
     * Conseil rendu après le clic - Le second délai
     */
    func conseilRendu() {
        //Arrêt sans clic en cours
        guard let dernierClic else { return }

        //Délai du clic au conseil
        mesures.clicConseilMs = Self.ms(Date().timeIntervalSince(dernierClic))
        self.dernierClic = nil
    }

    /**
     * Libellé des mesures - Une ligne du Diagnostic
     */
    static func libelle(_ m: Mesures) -> String {
        //Délais, ou tiret sans clic mesuré
        let changement = m.clicChangementMs.map(String.init) ?? "–"
        let conseil = m.clicConseilMs.map(String.init) ?? "–"

        //Retour du libellé
        return L("forgemagie.mesures", m.capturesParSeconde, m.captureMs, m.ocrMs, changement, conseil)
    }

    /**
     * Secondes en millisecondes arrondies
     */
    private static func ms(_ duree: TimeInterval) -> Int {
        //Arrondi à la milliseconde
        Int((duree * 1000).rounded())
    }
}
