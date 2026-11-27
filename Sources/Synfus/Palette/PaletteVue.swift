import SwiftUI
import SynseriaDesign

/// La palette : un champ, puis les cartes de la vue (rien de tapé) ou la liste
/// des résultats, et la ligne des touches. Le clavier est géré par le panneau
/// (`PanneauPalette`) ; la vue ne fait que montrer la sélection.
struct PaletteVue: View {
    @ObservedObject var modele = PaletteModele.shared
    @ObservedObject private var almanax = AlmanaxStore.shared
    @ObservedObject private var carte = CarteStore.shared
    /// Le détail d'un donjon arrive après l'ouverture : ↵ et les cartes de sa fiche changent.
    @ObservedObject private var donjons = DonjonsStore.shared
    @ObservedObject private var prefs = Preferences.shared
    @FocusState private var champ: Champ?

    private enum Champ { case recherche, etiquette }

    /// Trois rangées de cartes entières et la moitié d'une quatrième : la grille dit qu'elle défile.
    /// Le retrait de ce qui se déplie sous une ligne : sous son titre, après son icône.
    static let retraitSousTitre = Jetons.espace7
    static let hauteurCartes = 3.5 * CarteZaap<Never>.hauteur() + 3 * Jetons.espace2

    var body: some View {
        VStack(spacing: Jetons.espace2) {
            recherche
            filtres
            resultats
            pied
        }
        .padding(Jetons.espace2)
        .frame(width: PalettePanel.largeur)
        .surfaceFlottante()
        .onAppear { champ = .recherche }
        .onChange(of: modele.ouverture) { _, _ in champ = .recherche }
        .onChange(of: modele.edition) { _, edition in
            // Le focus ne suit que si la valeur change une fois le champ monté :
            // on repasse par nil, puis on pose la cible au tour suivant — poser
            // .etiquette tout de suite (champ déjà à .etiquette via l'apparition)
            // ne changerait rien et le clavier resterait à la recherche.
            champ = nil
            DispatchQueue.main.async { champ = edition == nil ? .recherche : .etiquette }
        }
    }

    // MARK: - Champ

    /// Le champ de la palette : la plaque pleine, son filet, l'accent quand il a le clavier.
    private var recherche: some View {
        HStack(spacing: Jetons.espace2) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Color.jeton(\.encre2))
            TextField(L("palette.invite"), text: $modele.requete, prompt: Text(L("palette.invite")))
                .textFieldStyle(.plain)
                .focused($champ, equals: .recherche)
            origine
            if let mode {
                Text(mode)
                    .font(Jetons.typoMicro.font)
                    .foregroundStyle(EtatVisuel.courant.encre)
                    .padding(.horizontal, Jetons.espace2)
                    .frame(height: Jetons.hauteurCase)
                    .fondEtat(.courant, rayon: Jetons.rayonPilule)
            }
            // Dans le champ, pas sur la rangée des capsules, qui n'a pas la place pour lui.
            reglages
        }
        .font(Jetons.typoCorps.font)
        .padding(.horizontal, Jetons.espace3)
        .frame(height: Jetons.hauteurRangee + Jetons.espace2)
        .plaquePleine()
        .overlay {
            if champ == .recherche {
                RoundedRectangle(cornerRadius: Jetons.rayon2, style: .circular)
                    .strokeBorder(Color.jeton(\.accent), lineWidth: Jetons.epaisseurFocus)
            }
        }
    }

    /// D'où partent distances et trajets : le dernier perso lu devant, pas forcément celui qu'on
    /// croit quand on joue plusieurs comptes. Position inconnue : le geste qui la rend.
    @ViewBuilder
    private var origine: some View {
        switch modele.causeOrigine {
        case .connue:
            Label(modele.origine, systemImage: "location")
                .font(Jetons.typoMeta.font)
                .foregroundStyle(Color.jeton(\.encre2))
                .lineLimit(1)
                .fixedSize()
                .help(L("palette.depuis.aide"))
        case .lectureEteinte:
            boutonOrigine(L("palette.origine.lire"), aide: L("palette.origine.lire.aide")) {
                SettingsWindowController.shared.show(section: .lectureEtTrajets)
            }
        case .sansAutorisation:
            boutonOrigine(L("autorisation.lectureEcran"), aide: L("palette.origine.autoriser.aide")) {
                WindowPreviewService.shared.requestAuthorization()
            }
        case .inconnue:
            boutonOrigine(L("palette.depuis.inconnue"), aide: L("palette.origine.inconnue.aide")) { modele.lirePosition() }
        }
    }

    private func boutonOrigine(_ titre: String, aide: String, _ geste: @escaping () -> Void) -> some View {
        Button(action: geste) {
            Label(titre, systemImage: "location")
                .font(Jetons.typoMeta.font)
                .lineLimit(1)
                .fixedSize()
        }
        .buttonStyle(BoutonTertiaire())
        .focusable(false)
        .help(aide)
    }

    /// Les familles que Tab fait défiler, en puces, jamais tronquées : toute la largeur leur revient.
    private var filtres: some View {
        let vides = modele.filtresVides
        return HStack(spacing: Jetons.espace2) {
            HStack(spacing: Jetons.espace2) {
                ForEach(FiltrePalette.allCases, id: \.self) { filtre in
                    let choisi = modele.filtre == filtre
                    // Pendant une recherche, une capsule où elle ne trouverait rien s'efface.
                    let vide = vides.contains(filtre) && !choisi
                    // Tab et ⇧Tab parcourent les filtres (le panneau) : aucun d'eux ne prend le focus.
                    Button { modele.choisir(filtre) } label: {
                        Puce(libelle: filtre.titre, choisie: choisi)
                            .opacity(vide ? Jetons.opaciteDesactive : 1)
                    }
                    .buttonStyle(.plain)
                    .curseurDeClic(true)
                    .focusable(false)
                    .elementDeGroupe()
                    .accessibilityAddTraits(choisi ? .isSelected : [])
                    .help(vide ? L("palette.vide.filtre", filtre.titre) : L("palette.touche.filtre"))
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Jetons.espace1)
    }

    /// Le « ⋯ » de la palette : le tri courant (⌘T passe au suivant) et ce que ses copies composent. Toujours à sa
    /// place ; le tri n'y figure que là où il range quelque chose.
    private var reglages: some View {
        let aide = L("palette.tri.bouton", modele.triAffiche.titre)
        return Menu {
            if modele.triAgit {
                Picker(L("palette.tri.titre"), selection: Binding(get: { modele.triAffiche }, set: { modele.choisirTri($0) })) {
                    ForEach(modele.tris, id: \.self) { Text($0.titre).tag($0) }
                }
                .pickerStyle(.inline)
                Divider()
            }
            Toggle(L("raccourcis.invitation.groupee"), isOn: $prefs.inviteGroupee)
                .help(L("raccourcis.inviter.aide"))
        } label: {
            Label(modele.triAgit ? aide : L("palette.reglages"), systemImage: "ellipsis")
        }
        .menuIcone()
        .focusable(false)
        .aide(modele.triAgit ? aide : L("palette.reglages"))
    }

    /// Le mode d'une commande tapée ; rien quand on cherche partout, que les filtres disent déjà.
    private var mode: String? {
        let texte = modele.requete.trimmingCharacters(in: .whitespaces)
        if !texte.hasPrefix("/"), !texte.hasPrefix("%") { return nil }
        if texte.hasPrefix("%") { return L("palette.mode.variables") }
        if texte.hasPrefix("/zaap") { return "/zaap" }
        if texte.hasPrefix("/travel") { return "/travel" }
        if texte.hasPrefix("/invite") { return "/invite" }
        if texte.hasPrefix("/quete") || texte.hasPrefix("/quête") { return "/quete" }
        if texte.hasPrefix("/pnj") { return "/pnj" }
        return L("palette.mode.commandes")
    }

    // MARK: - Résultats

    @ViewBuilder
    private var resultats: some View {
        if let vide = modele.vide {
            videVue(vide)
        } else {
            ScrollViewReader { defilement in
                ScrollView {
                    VStack(alignment: .leading, spacing: Jetons.espace2) {
                        if modele.surAlmanax { semaineAlmanax }
                        if modele.enGrille { grille } else if !modele.surAlmanax { liste.padding(Jetons.espace1) }
                    }
                }
                // Une liste se lit sur sa plaque ; les cartes (accueil, almanax) sont chacune la leur.
                .background { if !modele.enCartes, !modele.surAlmanax { RoundedRectangle(cornerRadius: Jetons.rayon2).fill(.clear).plaquePleine() } }
                .clipShape(RoundedRectangle(cornerRadius: Jetons.rayon2, style: .circular))
                .frame(height: modele.enCartes ? Self.hauteurCartes
                       : modele.deplie != nil ? 380 : min(CGFloat(modele.entrees.count) * 44 + Jetons.espace4, 380))
                .onChange(of: modele.selection) { _, index in
                    if modele.surAlmanax { return defilement.scrollTo(AlmanaxSemaineVue.ancre(index)) }
                    guard modele.entrees.indices.contains(index) else { return }
                    defilement.scrollTo(modele.entrees[index].id)
                }
                // Cartes et liste n'ont pas la même hauteur : la sélection reste à l'écran quand la fiche s'ouvre ou se ferme.
                .onChange(of: modele.deplie) { _, _ in
                    guard modele.entrees.indices.contains(modele.selection) else { return }
                    defilement.scrollTo(modele.entrees[modele.selection].id)
                }
                // Un autre onglet : la ligne et son contenu, depuis le haut.
                .onChange(of: modele.onglet) { _, _ in
                    guard let deplie = modele.deplie else { return }
                    defilement.scrollTo(deplie, anchor: .top)
                }
                // Une rangée de positions défile d'elle-même : la liste n'a qu'à montrer la ligne et la rangée.
                .onChange(of: modele.position) { _, position in
                    guard position != nil, let deplie = modele.deplie else { return }
                    defilement.scrollTo(deplie, anchor: .top)
                }
            }
        }
    }

    private var semaineAlmanax: some View {
        AlmanaxSemaineVue(semaine: almanax.semaine(), selection: modele.selection, deplie: modele.almanaxDeplie,
                          copier: { modele.copierOffrande($0) }, deplier: { modele.deplierAlmanax($0) },
                          allerAuSanctuaire: modele.sanctuaire.map { lieu in { modele.copierTrajet(vers: lieu) } })
    }

    /// La liste vide dit pourquoi, et propose ce qui répare : l'état vide de la trousse, sur la plaque.
    @ViewBuilder
    private func videVue(_ vide: VidePalette) -> some View {
        Group {
            switch vide {
            case .carteEnChargement:
                ProgressView().controlSize(.small).help(L("palette.carte.chargement"))
            case .carteIndisponible:
                EtatVide(L("palette.carte.indisponible"), symbole: "exclamationmark.triangle", ton: .danger) {
                    Button { carte.reessayer() } label: { Label(L("palette.carte.reessayer"), systemImage: "arrow.clockwise") }
                }
            case .quetesEnChargement:
                ProgressView().controlSize(.small).help(L("palette.quetes.chargement"))
            case .rienDansLeFiltre(let filtre, let ailleurs):
                EtatVide(L("palette.vide.filtre", filtre.titre), symbole: "magnifyingglass") {
                    Button(L("palette.vide.rechercherDans", FiltrePalette.tout.titre)) { modele.choisir(.tout) }
                        .help(L("palette.vide.ailleurs", nombre: ailleurs, ailleurs, FiltrePalette.tout.titre))
                }
            case .aucun:
                EtatVide(L("palette.aucun"), symbole: "magnifyingglass")
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: Jetons.hauteurRangee * 4 + Jetons.espace4)
        .plaquePleine()
    }

    private var grille: some View {
        let disposition = DispositionCartes.de(modele.entrees)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Jetons.espace2), count: PaletteModele.colonnes),
                  spacing: Jetons.espace2) {
            ForEach(Array(modele.entrees.enumerated()), id: \.element.id) { index, entree in
                CarteZaap(entree: entree, choisie: index == modele.selection, disposition: disposition)
                    .id(entree.id)
                    .onTapGesture { modele.executer(entree) }
                    .curseurDeClic(true)
                    .help(entree.complet)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                    .contextMenu { menu(entree) }
            }
        }
    }

    private var liste: some View {
        LazyVStack(spacing: Jetons.espace1) {
            ForEach(Array(modele.entrees.enumerated()), id: \.element.id) { index, entree in
                let deplie = modele.deplie == entree.id
                // Le clavier sur une position du PNJ : la ligne ne se dit plus choisie, la position l'est.
                let choisie = index == modele.selection && modele.position == nil
                // La ligne dépliée et ce qu'elle déplie forment un bloc, sur un fond de survol arrondi :
                // la ligne suivante se lit hors de la fiche.
                VStack(spacing: 0) {
                Group {
                    if case .famille = entree.effet {
                        LigneSuite(titre: entree.titre, choisie: choisie)
                    } else {
                        LigneResultat(entree: entree, choisie: choisie, deplie: deplie,
                                      deplier: entree.pnj == nil ? nil : { modele.deplier(entree) }) {
                            if deplie, case .donjon = entree.effet { ActionsFicheDonjon(modele: modele) }
                        }
                    }
                }
                    .id(entree.id)
                    .onTapGesture { modele.executer(entree) }
                    .curseurDeClic(true)
                    .help(entree.complet)
                    // Dépliée, la ligne d'un donjon porte ses boutons : VoiceOver doit les atteindre un à un.
                    .accessibilityElement(children: deplie && modele.fiche != .vide ? .contain : .combine)
                    .accessibilityAddTraits(.isButton)
                    .contextMenu { menu(entree) }
                if deplie {
                    let estUnDonjon = if case .donjon = entree.effet { true } else { false }
                    Group {
                        switch entree.effet {
                        case .ouTrouver(let sujet): OuTrouverVue(sujet: sujet, metriques: .confort, nom: entree.titre)
                        case .donjon(let id): FicheDonjonVue(id: id, modele: modele)
                        default: if entree.pnj != nil { PositionsPNJVue(modele: modele) }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // Une fiche de donjon, rangée par ses onglets, prend toute la largeur de sa ligne ;
                    // le reste se retire sous le titre.
                    .padding(.leading, estUnDonjon ? Jetons.espace2 : PaletteVue.retraitSousTitre)
                    .padding(.trailing, estUnDonjon ? Jetons.espace2 : 0)
                    .padding(.bottom, Jetons.espace2)
                }
                }
                .background {
                    if deplie { RoundedRectangle(cornerRadius: Jetons.rayon2, style: .continuous).fill(Color.jeton(\.survol)) }
                }
            }
        }
    }

    @ViewBuilder
    private func menu(_ entree: EntreePalette) -> some View {
        if entree.etiquetable {
            Button(entree.favori ? L("palette.favori.retirer") : L("palette.favori.ajouter")) {
                modele.basculerFavori(entree)
            }
            Button(L("palette.etiquette.modifier")) { modele.commencerEtiquette(entree) }
        }
        if entree.genre == .objet {
            Button(L("quete.copierNom")) { modele.copier(entree.titre) }
        }
    }

    // MARK: - Pied

    @ViewBuilder
    private var pied: some View {
        if let edition = modele.edition {
            HStack(spacing: Jetons.espace2) {
                Text(L("palette.etiquette.pour", edition.titre))
                    .font(Jetons.typoMeta.font)
                    .foregroundStyle(Color.jeton(\.encre2))
                    .lineLimit(1)
                TextField(L("palette.etiquette.exemple"), text: $modele.texteEtiquette)
                    .textFieldStyle(.roundedBorder)
                    .font(Jetons.typoMeta.font)
                    .focused($champ, equals: .etiquette)
                ToucheDeClavier(touche: "↵")
                ToucheDeClavier(touche: "esc")
            }
            // ⌘E ouvre cette ligne : le clavier y va, même si le champ de
            // recherche le tenait (le focus posé à l'apparition est le seul sûr).
            .onAppear { champ = .etiquette }
            .padding(.horizontal, Jetons.espace2)
            .frame(height: Jetons.hauteurRangee)
        } else {
            HStack(spacing: Jetons.espace3) {
                if let vide = modele.vide {
                    switch vide.entree {
                    case .reessayer: aide("↵", L("palette.carte.reessayer"))
                    case .toutVoir: aide("↵", FiltrePalette.tout.titre)
                    case nil: EmptyView()
                    }
                } else {
                    aide("↵", entree)
                        .layoutPriority(1)
                    if let texte = modele.texteDeLaSelection {
                        Text(texte)
                            .font(Jetons.typoCode.font)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(texte)
                    }
                    if modele.surOnglets {
                        aide("←→", L("palette.touche.onglet"))
                            .layoutPriority(1)
                    }
                    if modele.selectionEtiquetable {
                        aide("⌘E", L("palette.touche.etiquette"))
                            .layoutPriority(1)
                        aide("⌘D", L("palette.touche.favori"))
                            .layoutPriority(1)
                    }
                }
                Spacer(minLength: 0)
                aide("esc", L("palette.touche.fermer"))
                    .layoutPriority(1)
            }
            .font(Jetons.typoMeta.font)
            .foregroundStyle(Color.jeton(\.encre2))
            .padding(.horizontal, Jetons.espace2)
            .frame(height: Jetons.hauteurCase)
        }
    }

    /// Ce qu'Entrée fera de la sélection, en un verbe.
    private var entree: String {
        guard modele.entrees.indices.contains(modele.selection) else { return L("palette.touche.copier") }
        let entree = modele.entrees[modele.selection]
        if entree.id == modele.deplie {
            if modele.cartesPositions.valide(modele.position) != nil || modele.fiche.principale != nil {
                return L("palette.touche.copier")
            }
            return L("palette.touche.replier")
        }
        switch entree.effet {
        case .copier, .trajet: return L("palette.touche.copier")
        case .completer: return L("palette.touche.completer")
        case .action: return L("palette.touche.faire")
        case .basculer: return L("palette.touche.basculer")
        case .ouvrirQuete: return L("palette.touche.ouvrir")
        case .ouTrouver: return L("palette.touche.ouTrouver")
        case .donjon, .positions: return L("palette.touche.deplier")
        case .famille(let famille, _): return L("palette.vide.rechercherDans", famille.titre)
        }
    }

    private func aide(_ touche: String, _ texte: String) -> some View {
        HStack(spacing: Jetons.espace1) {
            ToucheDeClavier(touche: touche)
            Text(texte)
        }
    }
}

/// Une carte de la palette (zaap, lieu, donjon, PNJ, quête) : titre et sous-titre en haut, l'étiquette et
/// les coordonnées en bas, le favori dans le coin haut droit. La carte du jeu fait le fond, sous un voile
/// continu (`FondCarte`), en grand au survol de sa loupe (`LoupeCarte`) ; sans elle, la plaque. Toutes les
/// cartes d'une grille ont la même hauteur (`hauteur`) : le titre sur deux lignes au plus, coupé en fin,
/// le sous-titre et le pied sur une.
struct CarteZaap<Corps: View>: View {
    let entree: EntreePalette
    let choisie: Bool
    /// Ce que la grille montre : toutes ses cartes en gardent la place.
    var disposition = DispositionCartes()
    /// Ce qui prend la place entre l'en-tête et le pied (les quêtes d'une position), sur une ligne ;
    /// `surImage` : écrit en Nuit, sur le voile.
    private let corps: ((_ surImage: Bool) -> Corps)?
    @State private var survole = false
    // periphery:ignore - observé pour redessiner la carte quand `vuesCartes` change
    @ObservedObject private var prefs = Preferences.shared

    init(entree: EntreePalette, choisie: Bool, disposition: DispositionCartes = .init(),
         @ViewBuilder corps: @escaping (_ surImage: Bool) -> Corps) {
        (self.entree, self.choisie, self.disposition, self.corps) = (entree, choisie, disposition, corps)
    }

    /// La hauteur du haut de la carte, de son bord au bas du texte : deux lignes de titre, une de
    /// sous-titre, et la ligne du corps quand la carte en a un.
    static func haut(avecCorps: Bool) -> CGFloat {
        let corps = avecCorps ? Jetons.espace1 + Jetons.typoMeta.interligne : 0
        return Jetons.espace2 + 2 * Jetons.typoTitreCarte.interligne + Jetons.typoMeta.interligne + corps
    }

    /// La hauteur d'une carte : le haut, le pied d'une ligne de coordonnées, la marge du bas — l'image
    /// fait le fond, elle ne prend pas de place à elle.
    static func hauteur(avecCorps: Bool = false, disposition: DispositionCartes = .init()) -> CGFloat {
        let pied = disposition.avecPied ? Jetons.espace1 + hauteurPied : 0
        return haut(avecCorps: avecCorps) + pied + Jetons.espace2
    }

    /// La ligne des coordonnées, la plus haute du pied.
    private static var hauteurPied: CGFloat { Jetons.typoCode.interligne }

    private var surImage: Bool { FondCarte.surImage(entree.carte) }
    private var hauteur: CGFloat { Self.hauteur(avecCorps: corps != nil, disposition: disposition) }
    /// Sur l'image, le texte s'écrit en clair quel que soit le thème : le voile est sombre.
    private func encre(_ jeton: ThemeCourant.Jeton) -> Color { Color.jeton(jeton, surImage: surImage) }

    var body: some View {
        VStack(alignment: .leading, spacing: Jetons.espace1) {
            VStack(alignment: .leading, spacing: 0) {
                Text(entree.titre)
                    .font(Jetons.typoTitreCarte.font)
                    .foregroundStyle(encre(choisie ? \.accentTexte : \.encre))
                    .lineLimit(2)
                    .truncationMode(.tail)
                Text(entree.itineraire ?? entree.sousTitre ?? "")
                    .font(Jetons.typoMeta.font)
                    .foregroundStyle(encre(entree.itineraire != nil ? \.accentTexte : \.encre2))
                    .lineLimit(1)
            }
            // Le favori occupe le coin : le titre ne passe pas dessous.
            .padding(.trailing, entree.favori ? Jetons.espace4 : 0)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let corps { corps(surImage) }
            Spacer(minLength: 0)
            if disposition.avecPied { pied }
        }
        .padding(.vertical, Jetons.espace2)
        .padding(.horizontal, Jetons.espace3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: hauteur)
        .overlay(alignment: .topTrailing) {
            if entree.favori {
                Image(systemName: "star.fill")
                    .font(Jetons.typoMeta.font)
                    .foregroundStyle(encre(\.accentTexte))
                    .padding(Jetons.espace2)
            }
        }
        .background {
            // Le voile couvre le haut jusqu'au bas du texte, et le pied.
            FondCarte(carte: entree.carte, choisie: choisie, survole: survole,
                      finHaut: Self.haut(avecCorps: corps != nil) / hauteur,
                      debutBas: disposition.avecPied ? (hauteur - Jetons.espace2 - Self.hauteurPied) / hauteur : 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: Jetons.rayon2, style: .circular))
        .onHover { survole = $0 }
    }

    /// L'étiquette à gauche, « intérieur » et les coordonnées à droite, sur une ligne : les
    /// coordonnées ne se coupent jamais, l'étiquette cède et se coupe en fin.
    private var pied: some View {
        HStack(spacing: Jetons.espace2) {
            // L'étiquette en une ligne micro, sans pastille : elle aide à reconnaître la carte, elle
            // n'a pas à peser plus que son titre.
            if let etiquette = entree.etiquette {
                Text(etiquette)
                    .font(Jetons.typoMicro.font)
                    .foregroundStyle(encre(\.accentTexte))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 0)
            if entree.interieur { EtiquetteInterieur(taille: Jetons.typoMicro, surImage: surImage) }
            // La loupe tient sa place, visible au survol de la carte seulement : le pied ne bouge pas.
            if surImage, let carte = entree.carte {
                LoupeCarte(carte: carte, surImage: true)
                    .opacity(survole ? 1 : 0)
                    .allowsHitTesting(survole)
            }
            if let compte = entree.compte { EtiquetteFilet(texte: compte, taille: Jetons.typoMicro, surImage: surImage).fixedSize() }
            if entree.ici { RepereIci(taille: Jetons.typoMicro, surImage: surImage) }
            Text(entree.detail ?? "")
                .font(Jetons.typoCode.font)
                .foregroundStyle(encre(\.encre2))
                .lineLimit(1)
                .fixedSize()
        }
        .frame(height: Self.hauteurPied)
    }
}

extension CarteZaap where Corps == Never {
    init(entree: EntreePalette, choisie: Bool, disposition: DispositionCartes = .init()) {
        (self.entree, self.choisie, self.disposition, self.corps) = (entree, choisie, disposition, nil)
    }
}

/// Ce qu'une grille de cartes montre, pour que toutes ses cartes aient la même hauteur : le pied dès
/// qu'une carte a de quoi l'emplir (étiquette, intérieur, compte, coordonnées) — une grille de quêtes n'en a
/// pas et s'en passe.
struct DispositionCartes: Equatable {
    var avecPied = true

    static func de(_ entrees: [EntreePalette]) -> DispositionCartes {
        DispositionCartes(avecPied: entrees.contains { $0.etiquette != nil || $0.interieur || $0.detail != nil || $0.compte != nil })
    }
}

/// Une ligne de résultat : genre (ou pictogramme du lieu), titre, étiquette,
/// sous-titre, détail, vue de la carte.
struct LigneResultat<Actions: View>: View {
    let entree: EntreePalette
    let choisie: Bool
    var deplie = false
    /// Le clic sur le chevron d'une ligne qui ne se déplie pas d'Entrée (un PNJ à une position).
    var deplier: (() -> Void)?
    /// Les boutons de la fiche dépliée (un donjon), après la position.
    let actions: Actions
    @State private var survole = false

    init(entree: EntreePalette, choisie: Bool, deplie: Bool = false, deplier: (() -> Void)? = nil,
         @ViewBuilder actions: () -> Actions) {
        (self.entree, self.choisie, self.deplie, self.deplier, self.actions) = (entree, choisie, deplie, deplier, actions())
    }

    var body: some View {
        HStack(spacing: Jetons.espace3) {
            Group {
                if case .basculer = entree.effet {
                    EmblemeClasse(classe: entree.classe, contour: Color.jeton(\.filet))
                } else {
                    PictogrammeLieu(gfx: entree.pictogramme) {
                        Image(systemName: icone)
                            .font(Jetons.typoCorps.font)
                            .foregroundStyle(choisie ? Color.jeton(\.accentTexte) : Color.jeton(\.encre2))
                    }
                }
            }
            .frame(width: Jetons.tailleIcone, height: Jetons.tailleIcone)
            .frame(width: Jetons.hauteurControle, height: Jetons.hauteurControle)
            // Le rond `creux` de l'icône ; sur la rangée choisie, qui l'est déjà, il passe en `plaque`.
            .background(Circle().fill(Color.jeton(choisie ? \.plaque : \.creux)))
            VStack(alignment: .leading, spacing: Jetons.espace1) {
                HStack(spacing: Jetons.espace1) {
                    Text(entree.titre).font(Jetons.typoCorps.font).foregroundStyle(Color.jeton(\.encre)).lineLimit(1)
                    if let etiquette = entree.etiquette { Badge(texte: etiquette, ton: .accent) }
                    if entree.favori {
                        Image(systemName: "star.fill").font(Jetons.typoMicro.font).foregroundStyle(Color.jeton(\.accentTexte))
                    }
                    if entree.interieur { EtiquetteInterieur(taille: Jetons.typoMeta) }
                }
                if entree.sousTitre != nil || entree.itineraire != nil {
                    HStack(spacing: Jetons.espace1) {
                        if let sousTitre = entree.sousTitre { Text(sousTitre).foregroundStyle(Color.jeton(\.encre2)) }
                        // Le zaap retenu, à lire avant d'Entrée : le trajet copié y passe.
                        if let itineraire = entree.itineraire {
                            if entree.sousTitre != nil { Text("·").foregroundStyle(Color.jeton(\.encre2)) }
                            Text(itineraire).foregroundStyle(Color.jeton(\.accentTexte)).layoutPriority(1)
                        }
                    }
                    .font(Jetons.typoMeta.font)
                    .lineLimit(1)
                }
            }
            Spacer(minLength: Jetons.espace2)
            if let compte = entree.compte { EtiquetteFilet(texte: compte, taille: Jetons.typoMeta).fixedSize() }
            if entree.ici { RepereIci(taille: Jetons.typoMeta) }
            if let detail = entree.detail {
                Text(detail)
                    .font(Jetons.typoMeta.font.monospaced())
                    .foregroundStyle(Color.jeton(\.encre2))
                    .lineLimit(1)
            }
            actions
            if let touche = entree.touche { ToucheDeClavier(touche: touche) }
            if let carte = entree.carte { MiniatureCarte(carte: carte, taille: Self.vignette) }
            if entree.effet.sePlie || deplier != nil {
                let chevron = Image(systemName: deplie ? "chevron.down" : "chevron.right")
                    .font(Jetons.typoMicro.font)
                    .foregroundStyle(Color.jeton(\.encre3))
                    .frame(width: Jetons.tailleIcone)
                if let deplier {
                    Button(action: deplier) { chevron.contentShape(Rectangle()) }
                        .buttonStyle(.plain)
                        .curseurDeClic(true)
                        .focusable(false)
                } else {
                    chevron
                }
            }
        }
        .padding(.horizontal, Jetons.espace2)
        .padding(.vertical, Jetons.espace1)
        .frame(minHeight: Jetons.hauteurRangee)
        .fondEtat(etat, rayon: Jetons.rayon2)
        .onHover { survole = $0 }
    }

    private var etat: EtatVisuel { choisie ? .choisi : EtatVisuel(survole: survole) }

    /// La vignette d'une carte du jeu, à la hauteur d'une rangée.
    static var vignette: CGSize { CGSize(width: Jetons.largeurVignette, height: Jetons.hauteurRangee) }

    private var icone: String {
        if let symbole = entree.symbole { return symbole }
        switch entree.genre {
        case .zaap: return "point.3.connected.trianglepath.dotted"
        case .lieu: return "mappin.and.ellipse"
        case .commande: return "slash.circle"
        case .variable: return "percent"
        case .perso: return "person"
        case .action: return "bolt"
        case .recent: return "clock.arrow.circlepath"
        case .quete: return "scroll"
        case .pnj: return "person.wave.2"
        case .monstre: return "pawprint"
        case .objet: return "bag"
        }
    }
}

extension LigneResultat where Actions == EmptyView {
    init(entree: EntreePalette, choisie: Bool, deplie: Bool = false, deplier: (() -> Void)? = nil) {
        self.init(entree: entree, choisie: choisie, deplie: deplie, deplier: deplier) { EmptyView() }
    }
}

/// La ligne fine qui ferme une famille de l'Accueil (« 5 objets de plus ») : ↵ passe sur sa capsule.
struct LigneSuite: View {
    let titre: String
    let choisie: Bool
    @State private var survole = false

    var body: some View {
        HStack(spacing: Jetons.espace2) {
            Text(titre)
                .font(Jetons.typoMeta.font)
                .foregroundStyle(Color.jeton(choisie ? \.accentTexte : \.encre2))
                .lineLimit(1)
            Spacer(minLength: Jetons.espace2)
            Image(systemName: "chevron.right")
                .font(Jetons.typoMicro.font)
                .foregroundStyle(Color.jeton(\.encre3))
                .frame(width: Jetons.tailleIcone)
        }
        // Le texte sous les titres des lignes : la place de leur icône.
        .padding(.leading, Jetons.hauteurControle + Jetons.espace3)
        .padding(.horizontal, Jetons.espace2)
        .padding(.vertical, Jetons.espace1)
        .frame(minHeight: Jetons.hauteurCase)
        .fondEtat(choisie ? .choisi : EtatVisuel(survole: survole), rayon: Jetons.rayon2)
        .onHover { survole = $0 }
    }
}

/// Une carte qui n'est pas en extérieur : `/travel` mène devant, il reste
/// à entrer. La palette et le panneau des quêtes la disent pareil.
struct EtiquetteInterieur: View {
    let taille: Jetons.Typo
    /// Sur le voile d'une carte à image : en Nuit, lisible quelle que soit la nuance.
    var surImage = false

    var body: some View {
        EtiquetteFilet(texte: L("carte.interieur"), taille: taille, surImage: surImage)
            .help(L("carte.interieur.aide"))
    }
}

/// Devant les coordonnées d'une case qui est celle du perso devant : on y est.
struct RepereIci: View {
    let taille: Jetons.Typo
    var surImage = false

    var body: some View {
        Image(systemName: "location.fill")
            .font(taille.font)
            .foregroundStyle(Color.jeton(\.accentTexte, surImage: surImage))
            .help(L("palette.ici"))
            .accessibilityLabel(L("palette.ici"))
    }
}

/// Un mot qui renseigne sans se copier (« intérieur », « 3 positions ») : la police du texte, une
/// pastille au filet fin. Les coordonnées, elles, gardent la chasse fixe.
struct EtiquetteFilet: View {
    let texte: String
    let taille: Jetons.Typo
    var surImage = false

    var body: some View {
        Text(texte)
            .font(taille.font)
            .foregroundStyle(Color.jeton(\.encre2, surImage: surImage))
            .padding(.horizontal, Jetons.espace1)
            .overlay(Capsule().strokeBorder(Color.jeton(\.filet, surImage: surImage), lineWidth: Jetons.epaisseurFilet))
            .lineLimit(1)
    }
}
