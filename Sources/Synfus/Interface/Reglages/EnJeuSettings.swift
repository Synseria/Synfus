import SwiftUI
import SynseriaDesign

/// Onglet En jeu : ce qui n'a pas de panneau où se régler — la lecture de l'écran et les trajets, les aides
/// et l'affichage sur le jeu —, puis l'avancé (zones de lecture, réglages fins des trajets, invitation).
struct EnJeuSettings: View {
    @ObservedObject private var prefs = Preferences.shared
    @ObservedObject private var manager = WindowManager.shared
    @ObservedObject private var previews = WindowPreviewService.shared
    @ObservedObject private var lecture = DiagnosticLecture.shared
    @State private var calibrage: GenreLecture?
    @State private var detection: Task<Void, Never>?
    @State private var decompte: Int?
    @State private var issue: IssueDetection?

    var body: some View {
        PageASections(.enJeu) { section in
            switch section {
            case .lectureEtTrajets: lectureEtTrajets
            case .surLeJeu: surLeJeu
            default: avance
            }
        }
        .sheet(item: $calibrage) { CalibrationZonesView(genre: $0).racineSynfus() }
    }

    // MARK: - Lecture et trajets

    /// Chasse et suivi de quêtes se lisent à la demande, depuis leur panneau. La position et le combat se
    /// lisent en continu, d'où leur interrupteur ; l'allumer demande l'autorisation, que la première ligne
    /// du bloc redonne tant qu'elle manque.
    @ViewBuilder
    private var lectureEtTrajets: some View {
        Bloc(L("reglages.lecture")) {
            LigneAutorisationSiManquante()
            ForEach([GenreLecture.position, .combat]) { genre in
                if let chemin = genre.activation {
                    LigneInterrupteur(titre: genre.libelle, aide: genre == .position ? L("diagnostic.lecture.aide") : nil,
                                      isOn: activation(chemin))
                }
            }
            if prefs.lireCombat {
                LigneInterrupteur(titre: L("lecture.combatDerriere"), aide: L("lecture.combatDerriere.aide"),
                                  isOn: $prefs.lireCombatDerriere)
            }
        }
        Bloc(L("reglages.trajets")) {
            if prefs.lirePosition {
                LigneInterrupteur(titre: L("zaap.auto"), aide: L("zaap.auto.aide"), isOn: $prefs.zaapAuto)
            } else {
                // La réécriture a besoin de la position : l'état se dit dans sa ligne, avec le geste qui le lève
                // (l'autorisation manquante se redemande en tête du bloc Lecture).
                Ligne(titre: L("zaap.auto"), etat: L("zaap.sansPosition"), aide: L("zaap.auto.aide")) {
                    Button(L("zaap.lirePosition")) { activation(\.lirePosition).wrappedValue = true }
                }
            }
        }
    }

    // MARK: - Sur le jeu

    @ViewBuilder
    private var surLeJeu: some View {
        Bloc(L("reglages.aidesDeCombat")) {
            LigneAutorisationSiManquante()
            LigneInterrupteur(titre: L("lecture.aideHuppermage"), aide: L("lecture.aideHuppermage.aide"),
                              isOn: $prefs.aideHuppermage)
        }
        Bloc(L("reglages.experiences")) {
            Text(L("reglages.experiences.avertissement")).foregroundStyle(Color.jeton(\.encre2)).rangee()
            LigneInterrupteur(titre: L("forgemagie.titre"), aide: L("reglages.experiences.fm"),
                              isOn: Binding(get: { prefs.forgemagieActive }, set: { active in
                                  prefs.forgemagieActive = active
                                  if !active, ForgemagiePanel.shared.ouvert { ForgemagiePanel.shared.fermer() }
                              }))
            LigneInterrupteur(titre: L("reglages.experiences.visee"), aide: L("boss.visee.aide"),
                              isOn: $prefs.harebourgVisee)
        }
        Bloc(L("reglages.affichage")) {
            LigneInterrupteur(titre: L("barre.panneauxSeulementDofus"), aide: L("barre.panneauxSeulementDofus.aide"),
                              isOn: Binding(get: { prefs.panneauxSeulementDofus }, set: { valeur in
                                  prefs.panneauxSeulementDofus = valeur
                                  PanneauxJeu.revoir(force: true)
                              }))
            InterrupteurVuesCartes()
        }
    }

    // MARK: - Avancé

    /// Ce que la lecture a de technique : les zones, ce qu'elle coûte et ce qu'elle voit, puis les
    /// réglages fins des trajets et le format d'invitation.
    @ViewBuilder
    private var avance: some View {
        Bloc(L("lecture.zones"), aide: L("lecture.zones.aide")) {
            LigneAutorisationSiManquante()
            if case .echec(let message) = issue {
                Text(message).foregroundStyle(Color.jeton(\.encre2)).rangee()
            } else if issue?.rienReconnu == true {
                Ligne(titre: L("lecture.detecter.rien")) {
                    Button(L("commun.reessayer")) { detecter() }
                        .disabled(manager.clients.isEmpty || detection != nil)
                }
            }
            ForEach(GenreLecture.allCases) { genre in
                ligneZone(genre)
            }
        } entete: {
            HStack(spacing: Jetons.espace2) {
                if detection != nil, decompte == nil { ProgressView().controlSize(.small) }
                Button(decompte.map { L("calibration.decompte", $0) } ?? L("lecture.detecter.bouton")) {
                    detection == nil ? detecter() : annuler()
                }
                .disabled(manager.clients.isEmpty || (detection != nil && decompte == nil))
                .help(L("lecture.detecter.aide"))
            }
        }
        if prefs.lirePosition || prefs.lireCombat {
            Bloc {
                Ligne(titre: etatLecture,
                      etat: L("diagnostic.position.stats", lecture.lectures,
                              Int(lecture.derniereDuree * 1000), lecture.sautes)) {
                    Button(L("diagnostic.position.toutLire")) { LecteurEcran.shared.toutLire() }
                        .help(L("diagnostic.position.toutLire.aide"))
                        .disabled(!previews.authorized || manager.clients.isEmpty)
                }
                .foregroundStyle(etatEnDefaut ? Color.jeton(\.danger) : Color.jeton(\.encre))
            }
            if GenreLecture.allCases.contains(where: { lecture.captures[$0] != nil }) {
                Bloc(L("lecture.zonesLues")) {
                    ForEach(GenreLecture.allCases) { genre in
                        if let image = lecture.captures[genre] {
                            zoneLue(genre, image)
                        }
                    }
                }
            }
        }
        Bloc(L("reglages.trajets")) {
            Ligne(titre: L("zaap.gain"), aide: L("zaap.gain.aide")) {
                Stepper(L("zaap.gain.valeur", nombre: prefs.zaapGainMinimal, prefs.zaapGainMinimal),
                        value: $prefs.zaapGainMinimal, in: ItineraireZaap.gainsPossibles)
            }
            LigneInterrupteur(titre: L("zaap.duJeu"), aide: L("zaap.duJeu.aide", ItineraireZaap.ecartZaapDuJeu), isOn: $prefs.zaapDuJeu)
            Ligne(titre: L("zaap.intercalees"), aide: L("zaap.intercalees.aide")) {
                TextField(L("zaap.intercalees"), text: $prefs.zaapIntercalees, prompt: Text(verbatim: "/a"))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .font(Jetons.typoCode.font)
                    .frame(width: 180)
            }
        }
        Bloc(L("reglages.invitations")) {
            Ligne(titre: L("raccourcis.invitation.format"), aide: L("raccourcis.invitation.format.aide")) {
                TextField(L("raccourcis.invitation.format"), text: $prefs.inviteFormat)
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .font(Jetons.typoCode.font)
                    .frame(width: 180)
            }
        }
    }

    /// Une zone : son nom, ce que « Détecter » vient d'en faire — « Retrouvée » ou « Pas à l'écran » —, puis son
    /// état durable, « Automatique » ou « Calibrée », et « Calibrer ».
    private func ligneZone(_ genre: GenreLecture) -> some View {
        let durable = prefs[keyPath: genre.reglage] == nil ? L("lecture.zone.automatique") : L("lecture.zone.calibree")
        let detectee = issue?.etat(de: genre)
        return Ligne(titre: genre.libelle, etat: detectee == nil ? durable : nil,
                     aide: genre == .position ? L("diagnostic.lecture.aide") : nil) {
            HStack(spacing: Jetons.espace2) {
                switch detectee {
                case .retrouvee: Badge(texte: L("lecture.zone.retrouvee"), ton: .succes, point: true)
                case .pasAEcran: Badge(texte: L("lecture.zone.pasAEcran"))
                case nil: EmptyView()
                }
                Button(L("lecture.calibrer")) { calibrage = genre }
            }
        }
    }

    /// Après le décompte (le temps de revenir au jeu), une capture du perso
    /// devant, et chaque élément qu'elle montre trouve sa zone.
    private func detecter() {
        previews.refreshAuthorization()
        guard previews.authorized else { previews.requestAuthorization(); return }
        issue = nil
        detection = Task {
            defer { detection = nil }
            guard await AutoCalibrage.decompter(tic: { decompte = $0 }) else { return }
            switch await AutoCalibrage.capturer() {
            case .failure(let echec):
                issue = .echec(echec.message)
            case .success(let image):
                let zones = await AutoCalibrage.detecter(sur: image)
                AutoCalibrage.appliquer(zones, capture: image)
                issue = IssueDetection(zones)
            }
            // Le joueur est dans le jeu : on lui rend le résultat.
            SettingsWindowController.shared.show()
        }
    }

    private func annuler() {
        detection?.cancel()
        detection = nil
        decompte = nil
    }

    private func activation(_ chemin: ReferenceWritableKeyPath<Preferences, Bool>) -> Binding<Bool> {
        Binding(get: { prefs[keyPath: chemin] }, set: { value in
            prefs[keyPath: chemin] = value
            if value, !previews.authorized { previews.requestAuthorization() }
        })
    }

    /// Ce que l'OCR a reçu : si le texte n'y est pas, c'est la zone qui est en
    /// cause — à recalibrer —, pas la reconnaissance.
    private func zoneLue(_ genre: GenreLecture, _ image: NSImage) -> some View {
        VStack(alignment: .leading, spacing: Jetons.espace1) {
            Text(L("diagnostic.lecture.zoneVue", genre.libelle, lecture.dernierPerso ?? "?"))
                .font(Jetons.typoMeta.font)
                .foregroundStyle(Color.jeton(\.encre3))
            Image(nsImage: image)
                .resizable()
                .interpolation(.medium)
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: 360, maxHeight: 80, alignment: .leading)
                .clipShape(RoundedRectangle(cornerRadius: Jetons.rayon0))
            if let lignes = lecture.lignes[genre] {
                Text(L("diagnostic.position.brut", lignes.joined(separator: " ⏎ ")))
                    .font(Jetons.typoCode.font)
                    .foregroundStyle(Color.jeton(\.encre3))
                    .textSelection(.enabled)
            }
            if genre == .combat, let couleur = lecture.couleur {
                Text(L("diagnostic.lecture.couleur", Int(couleur * 100)))
                    .font(Jetons.typoCode.font)
                    .foregroundStyle(Color.jeton(\.encre3))
            }
        }
        .rangee()
    }

    private var etatLecture: String {
        switch lecture.etat {
        case .eteint: return L("diagnostic.position.etat.eteint")
        case .nonAutorise: return L("diagnostic.position.etat.nonAutorise")
        case .preparation: return L("diagnostic.position.etat.preparation")
        case .attente: return L("diagnostic.position.etat.attente")
        case .actif: return L("diagnostic.position.etat.actif")
        case .sansCoordonnees: return L("diagnostic.position.etat.sansCoordonnees")
        case .echecCapture(let raison): return L("diagnostic.position.etat.echec", raison)
        }
    }

    private var etatEnDefaut: Bool {
        switch lecture.etat {
        case .nonAutorise, .sansCoordonnees, .echecCapture: return true
        default: return false
        }
    }
}

private extension GenreLecture {
    /// L'interrupteur d'une lecture continue ; les autres genres se lisent à la demande.
    @MainActor var activation: ReferenceWritableKeyPath<Preferences, Bool>? {
        switch self {
        case .position: \.lirePosition
        case .combat: \.lireCombat
        case .chasse, .quetes, .vie, .tchat, .survol: nil
        }
    }
}
