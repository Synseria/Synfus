import SwiftUI
import SynseriaDesign

/// Le diagnostic, au bas de Lecture de l'écran : ce que Synfus voit, et les hypothèses qu'il fait.
struct BlocsDiagnostic: View {
    @ObservedObject private var manager = WindowManager.shared
    @ObservedObject private var managerDiagnostics = WindowManagerDiagnostics.shared
    @ObservedObject private var probe = AttentionProbe.shared
    @ObservedObject private var attention = AttentionDiagnostics.shared
    @ObservedObject private var previews = WindowPreviewService.shared
    @ObservedObject private var arranger = WindowArranger.shared
    @ObservedObject private var freezes = FreezeWatcher.shared
    @ObservedObject private var lecteur = LecteurEcran.shared
    @ObservedObject private var lecture = DiagnosticLecture.shared
    @ObservedObject private var prefs = Preferences.shared
    @ObservedObject private var visee = ViseePanel.shared
    @ObservedObject private var mesuresVisee = DiagnosticVisee.shared
    @ObservedObject private var mesuresFM = DiagnosticFM.shared
    @ObservedObject private var forgemagie = ForgemagiePanel.shared
    @ObservedObject private var classes = ClassesStore.shared
    @State private var depliees: Set<String>
    @StateObject private var copie = SignalCopie()

    /// `depliees` : les fenêtres dont le technique est déjà ouvert (les captures).
    init(depliees: Set<String> = []) { _depliees = State(initialValue: depliees) }

    var body: some View {
        fenetres
        if prefs.harebourgVisee {
            Bloc(L("boss.visee")) {
                Ligne(titre: L("boss.visee.etat"), etat: ViseePanel.libelle(visee.inactive)) { EmptyView() }
                Ligne(titre: L("boss.visee.releves"), etat: DiagnosticVisee.libelle(mesuresVisee.mesures)) { EmptyView() }
            }
        }
        if forgemagie.ouvert {
            Bloc(L("forgemagie.titre")) {
                Ligne(titre: L("boss.visee.releves"), etat: DiagnosticFM.libelle(mesuresFM.mesures)) { EmptyView() }
            }
        }
        arrangementSection
        if !freezes.journal.isEmpty { gelesAcheves }
        attentionProbeSection
    }

    private func texteCode(_ texte: String, _ couleur: Color = Color.jeton(\.encre2)) -> some View {
        Text(texte)
            .font(Jetons.typoCode.font)
            .foregroundStyle(couleur)
            .textSelection(.enabled)
    }

    private var fenetres: some View {
        Bloc(L("diagnostic.fenetres"), aide: L("diagnostic.fenetres.aide")) {
            if manager.clients.isEmpty {
                EtatDeBloc(texte: manager.accessibilityGranted
                           ? L("diagnostic.aucuneFenetre")
                           : AppIntegrity.isQuarantined
                             ? L("diagnostic.accessibiliteManquanteQuarantaine")
                             : L("diagnostic.accessibiliteManquante"))
            } else {
                ForEach(manager.clients) { ligneFenetre($0) }
            }
        } entete: {
            HStack(spacing: Jetons.espace2) {
                // La seconde qu'un client gelé coûte se paie ici, hors main : elle ne se montre que lente.
                if managerDiagnostics.lastInventoryDuration > EtatsFenetre.inventaireLent {
                    Badge(texte: L("diagnostic.dernierInventaire", Int(managerDiagnostics.lastInventoryDuration * 1000)),
                          ton: .avertissement)
                }
                Text(L("diagnostic.fenetres.nombre", nombre: manager.clients.count, manager.clients.count))
                    .font(Jetons.typoMeta.font)
                    .foregroundStyle(Color.jeton(\.encre2))
                Button(L("commun.rafraichir")) { manager.refresh() }
                Button {
                    PressePapiers.copier(texteDuDiagnostic)
                    copie.signaler("diagnostic")
                } label: {
                    HStack(spacing: Jetons.espace1) {
                        Text(L("diagnostic.copier"))
                        IconeCopie(icone: "doc.on.doc", copie: copie.affiche("diagnostic"))
                    }
                }
                .disabled(manager.clients.isEmpty)
                .help(L("diagnostic.copier.aide"))
            }
        }
    }

    /// Un perso, une ligne : sa classe et son nom, ses états ; le technique se déplie d'un clic.
    private func ligneFenetre(_ client: DofusClient) -> some View {
        let ouverte = depliees.contains(client.id)
        return VStack(alignment: .leading, spacing: Jetons.espace1) {
            HStack(spacing: Jetons.espace2) {
                Button {
                    if ouverte { depliees.remove(client.id) } else { depliees.insert(client.id) }
                } label: {
                    HStack(spacing: Jetons.espace2) {
                        Image(systemName: ouverte ? "chevron.down" : "chevron.right")
                            .font(Jetons.typoMicro.font)
                            .foregroundStyle(Color.jeton(\.encre3))
                            .frame(width: Jetons.diametreMini)
                        EmblemeClasse(classe: client.characterClass, contour: Color.jeton(\.filet))
                        Text(client.name)
                        if let classe = nomDeClasse(client) {
                            Text(classe).foregroundStyle(Color.jeton(\.encre2)).lineLimit(1)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(ouverte ? .isSelected : [])
                Spacer(minLength: Jetons.espace2)
                ForEach(Array(etats(client).enumerated()), id: \.offset) { _, etat in
                    Badge(texte: etat.texte, ton: etat.ecart ? .avertissement : .neutre)
                }
            }
            if ouverte {
                VStack(alignment: .leading, spacing: Jetons.espace1) {
                    texteCode(L("diagnostic.titre", client.rawTitle))
                    texteCode("pid " + String(client.pid), Color.jeton(\.encre3))
                    if prefs.lirePosition, let lignes = lecture.lignesPosition[client.name] {
                        texteCode(L("diagnostic.position.brut", lignes.joined(separator: " ⏎ ")), Color.jeton(\.encre3))
                    }
                }
                .padding(.leading, Jetons.diametreMini + Jetons.espace2)
            }
        }
        .rangee()
    }

    private func nomDeClasse(_ client: DofusClient) -> String? {
        let catalogue = classes.catalogue
        return catalogue.key(for: client.characterClass).flatMap { catalogue.breed(forKey: $0)?.nomLocalise }
            ?? client.characterClass
    }

    private func positionLue(_ client: DofusClient) -> EtatsFenetre.Position? {
        guard prefs.lirePosition else { return nil }
        guard lecture.lignesPosition[client.name] != nil else { return .pasEncore }
        return lecteur.positions[client.name].map { .lue(PositionCarte.libelle($0)) } ?? .illisible
    }

    private func apercu(_ client: DofusClient) -> EtatsFenetre.Apercu? {
        guard previews.authorized else { return nil }
        if previews.unmatched.contains(client.slotKey) { return .introuvable }
        return previews.previews[client.slotKey] != nil ? .capture : .pasDemande
    }

    private func etats(_ client: DofusClient) -> [EtatFenetre] {
        EtatsFenetre.etats(position: positionLue(client),
                           combat: prefs.lireCombat ? lecteur.combats[client.name].map { EtatCombat.libelle($0) } : nil,
                           apercu: apercu(client))
    }

    /// Tout le diagnostic des fenêtres en texte, pour l'envoyer tel quel.
    private var texteDuDiagnostic: String {
        manager.clients.map { client in
            let lignes = [client.name, L("diagnostic.titre", client.rawTitle), "pid \(client.pid)"]
                + etats(client).map(\.texte)
                + (lecture.lignesPosition[client.name].map { [L("diagnostic.position.brut", $0.joined(separator: " ⏎ "))] } ?? [])
            return lignes.joined(separator: "\n")
        }.joined(separator: "\n\n")
    }

    private var gelesAcheves: some View {
        Bloc(L("diagnostic.gelesAcheves")) {
            ForEach(freezes.journal.suffix(5)) { abattu in
                texteCode(abattu.date.formatted(date: .omitted, time: .standard) + "  "
                          + L("diagnostic.gelesAcheves.ligne", abattu.nom, Int(abattu.pid)))
                    .rangee()
            }
        }
    }

    /// Ce que le dernier rangement a réellement fait. Il repose sur des hypothèses — l'écran cible, la bonne
    /// volonté du client — et laisse des fenêtres de côté par principe : tout cela doit se lire quelque part.
    private var arrangementSection: some View {
        Bloc(L("diagnostic.rangement"), aide: L("diagnostic.rangement.aide")) {
            if let rapport = arranger.dernierRapport {
                VStack(alignment: .leading, spacing: Jetons.espace1) {
                    texteCode(L("diagnostic.rangement.entete", rapport.titre, rapport.ecran)
                              + " — " + rapport.date.formatted(date: .omitted, time: .standard))
                    if !rapport.rangees.isEmpty {
                        texteCode(L("diagnostic.rangement.ranges", rapport.rangees.joined(separator: ", ")))
                    }
                    ForEach(rapport.ecartees) { ecartee in
                        texteCode(L("diagnostic.rangement.ecarte", ecartee.nom, ecartee.raison), Color.jeton(\.avertissement))
                    }
                }
                .rangee()
            } else {
                EtatDeBloc(texte: L("diagnostic.rangement.aucun"))
            }
        }
    }

    private var attentionProbeSection: some View {
        Bloc(L("diagnostic.attention"), aide: L("diagnostic.attention.aide")) {
            if !attention.pairing.isEmpty {
                VStack(alignment: .leading, spacing: Jetons.espace1) {
                    Text(L("diagnostic.attention.appariement")).font(Jetons.typoMicro.font)
                    ForEach(Array(attention.pairing.enumerated()), id: \.offset) { _, pair in
                        texteCode("\(pair.dock)  →  \(pair.character)")
                    }
                    // Une icône de plus (ou de moins) que de processus Dofus, et l'appariement rang ↔
                    // processus ne vaut plus rien : mieux vaut le dire que laisser lire une correspondance fausse.
                    if !attention.pairingReliable {
                        Label(L("diagnostic.attention.appariementDouteux"), systemImage: "exclamationmark.triangle")
                            .font(Jetons.typoMeta.font)
                            .foregroundStyle(Color.jeton(\.avertissement))
                    }
                }
                .rangee()
            }
            if let lecture = attention.dockReading {
                VStack(alignment: .leading, spacing: Jetons.espace1) {
                    Text(L("diagnostic.attention.releve")).font(Jetons.typoMicro.font)
                    texteCode(lecture)
                }
                .rangee()
            }
            if !probe.watchedItems.isEmpty {
                texteCode(L("diagnostic.attention.iconesSurveillees", probe.watchedItems.joined(separator: ", ")))
                    .rangee()
            }
            Ligne(titre: L("diagnostic.attention.journal"), etat: AttentionProbe.logURL.path) {
                Button(L("commun.ouvrir")) { probe.revealLog() }
            }
            if probe.events.isEmpty {
                if probe.running {
                    texteCode(L("diagnostic.attention.enEcoute"), Color.jeton(\.encre3)).rangee()
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: Jetons.espace1) {
                        ForEach(probe.events) { event in
                            VStack(alignment: .leading, spacing: Jetons.espace1) {
                                Text("\(event.time.formatted(date: .omitted, time: .standard))  \(event.label)")
                                    .font(Jetons.typoCode.font)
                                texteCode(event.detail)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .frame(maxHeight: 200)
                .rangee()
            }
        } entete: {
            Button(probe.running ? L("diagnostic.attention.arreter") : L("diagnostic.attention.demarrer")) { probe.toggle() }
        }
    }
}

private extension String {
    func ifEmpty(_ remplacement: String) -> String { isEmpty ? remplacement : self }
}

// Les libellés d'une lecture, partagés par le Diagnostic et l'essai du calibrage.

extension EtatCombat {
    static func libelle(_ etat: EtatCombat?) -> String {
        switch etat {
        case nil: return L("combat.pasEncore")
        case .horsCombat: return L("combat.horsCombat")
        case .placement: return L("combat.placement")
        case .pasMonTour: return L("combat.pasMonTour")
        case .monTour(let fin):
            guard let fin else { return L("combat.monTour") }
            return L("combat.monTourSecondes", max(0, Int(fin.timeIntervalSinceNow.rounded())))
        }
    }
}

extension PositionCarte {
    static func libelle(_ position: PositionCarte?) -> String {
        [position?.coordonnees, position?.zone].compactMap { $0 }.joined(separator: " — ")
            .ifEmpty(L("diagnostic.position.illisible"))
    }
}
