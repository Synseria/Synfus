import AppKit
import Carbon.HIToolbox
import MiseAJour
import SynseriaDesign

/// Réglages persistés dans les UserDefaults, sérialisés en JSON sous une seule clé.
///
/// Isolée au main actor comme le reste de l'app : c'est ce qui rend le singleton
/// acceptable pour la concurrence stricte de Swift 6, sans verrou ni copie.
@MainActor
final class Preferences: ObservableObject {
    /// Le domaine de l'app n'appartient qu'à l'app : hors d'un bundle `.app` — les tests
    /// (`swiftpm-testing-helper`), un binaire nu —, les réglages vivent en mémoire. Sans quoi un test
    /// qui change le thème le laisse au run suivant, et à toutes les vues qui lisent `shared`.
    static let shared = Preferences(store: Bundle.main.bundleURL.pathExtension == "app"
        ? UserDefaults.standard : StockageEnMemoire())

    /// Ordre de préférence des persos, par nom. Sert à donner un numéro stable à
    /// chaque perso : ceux qui ne sont pas lancés sont simplement sautés, donc
    /// avoir 30 persos déclarés pour 3 clients ouverts ne pose aucun problème.
    @Published var characterOrder: [String] = [] { didSet { save() } }

    /// Raccourci par slot. `nil` = ce slot n'a pas de raccourci.
    @Published var hotKeys: [HotKey?] = [] { didSet { save() } }

    @Published var cycleNext: HotKey? { didSet { save() } }
    @Published var cyclePrevious: HotKey? { didSet { save() } }

    @Published var barVisible: Bool = true { didSet { save() } }
    @Published var barOrigin: CGPoint? = nil { didSet { save() } }
    @Published var showNumbers: Bool = true { didSet { save() } }
    @Published var showClasses: Bool = true { didSet { save() } }
    /// Les personnages qui ne sont pas devant se réduisent à leur emblème et leur touche.
    @Published var reduirePersosInactifs: Bool = false { didSet { save() } }

    /// Les boutons de la barre masqués, après les persos ; tous montrés par défaut.
    @Published var boutonsMasques: Set<BoutonBarre> = [] { didSet { save() } }

    /// Réaction quand un perso réclame l'attention (rebond de son icône du Dock).
    @Published var attentionAction: AttentionAction = .highlight { didSet { save() } }

    /// Raccourci de bascule du passage automatique.
    @Published var toggleAutoFocus: HotKey? { didSet { save() } }

    /// Raccourci d'affichage / masquage de la barre. Sans valeur par défaut :
    /// une combinaison réservée au système est une combinaison prise à
    /// l'utilisateur, on ne le fait pas sans qu'il l'ait demandé.
    @Published var toggleBar: HotKey? { didSet { save() } }

    /// N'afficher la barre que lorsque Dofus est au premier plan.
    @Published var barOnlyWithDofus: Bool = false { didSet { save() } }

    /// Les panneaux du jeu (quêtes, chasse) ne se montrent que devant Dofus.
    @Published var panneauxSeulementDofus: Bool = true { didSet { save() } }

    /// Aperçu de la fenêtre au survol d'une pastille. Désactivé par défaut :
    /// la première capture réclame l'autorisation « Enregistrement de l'écran »,
    /// et une mise à jour n'a pas à faire surgir une demande que personne n'a
    /// demandée.
    @Published var showPreviewOnHover: Bool = false { didSet { save() } }

    /// Raccourci d'aperçu de tous les persos, actif tant qu'il est maintenu.
    @Published var previewHotKey: HotKey? { didSet { save() } }

    /// Recentrer la barre en haut de l'écran tant qu'elle n'a pas été déplacée
    /// à la main.
    @Published var autoCenterBar: Bool = true { didSet { save() } }

    /// Enchaîner les persos au clic : un clic sur un client de jeu avec
    /// `advanceModifier` tenue passe au perso suivant. Éteint par défaut — il
    /// installe un moniteur global de souris, et personne n'a demandé ça en
    /// installant l'app.
    @Published var advanceOnClick: Bool = false { didSet { save() } }

    /// La touche à tenir pendant le clic. `fn` : la seule que ni le jeu ni
    /// macOS n'interprètent sur un clic (voir `ClickModifier`).
    @Published var advanceModifier: ClickModifier = .fn { didSet { save() } }

    /// Faire clignoter la pastille du perso à chaque bascule. Activé par
    /// défaut — rien à autoriser, et c'est ce qui manquait pour ne pas se
    /// perdre en enchaînant au clic.
    @Published var signalerBascule: Bool = true { didSet { save() } }
    /// Stable, ou Bêta qui propose aussi les préversions (`-rc.N`).
    @Published var canalDeMiseAJour: CanalDeMiseAJour = .stable { didSet { save() } }
    /// La version du lancement précédent (`MiseAJour.apresMiseAJour`).
    @Published var derniereVersionLancee: String? { didSet { save() } }
    /// La dernière version annoncée par une notification : chacune ne l'est qu'une fois.
    @Published var derniereVersionNotifiee: String? { didSet { save() } }
    /// Aucune sauvegarde à la lecture : rien n'a encore été réglé.
    private(set) var premierLancement = false
    /// Envoyer chaque jour les statistiques d'utilisation (`UsageStore`).
    /// Activé par défaut : anonymes, montrées telles quelles dans l'onglet
    /// Usage, coupées d'un geste.
    @Published var partagerStatistiques: Bool = true { didSet { save() } }

    /// Lire la position du perso (coordonnées de la carte, en haut à gauche
    /// de la fenêtre) par OCR. Allumé : la lecture commence dès que
    /// l'autorisation « Enregistrement de l'écran » est accordée, jamais
    /// demandée d'office (`LecteurEcran` ne capture rien sans elle).
    @Published var lirePosition: Bool = true { didSet { save() } }

    /// Détecter le combat — bouton « Fin de tour » rose, gris ou absent — par
    /// la même lecture de l'écran. Allumé, pour la même raison.
    @Published var lireCombat: Bool = true { didSet { save() } }
    /// Le tableau des combinaisons élémentaires sur le jeu, en combat avec un Huppermage.
    @Published var aideHuppermage: Bool = true { didSet { save() } }
    /// Lire aussi le combat des persos qui ne sont pas devant (fenêtrés).
    @Published var lireCombatDerriere: Bool = false { didSet { save() } }

    /// Zones de lecture calibrées (onglet Lecture de l'écran), une par
    /// `GenreLecture` ; `nil` : son défaut (`GenreLecture.parDefaut`), qui
    /// suit ainsi ses corrections futures tant qu'on ne l'a pas remplacé.
    @Published var zonePosition: ZoneEcran? { didSet { save() } }
    @Published var zoneCombat: ZoneEcran? { didSet { save() } }
    @Published var zoneChasse: ZoneEcran? { didSet { save() } }
    @Published var zoneQuetes: ZoneEcran? { didSet { save() } }
    @Published var zoneVie: ZoneEcran? { didSet { save() } }
    @Published var zoneSurvol: ZoneEcran? { didSet { save() } }
    @Published var zoneTchat: ZoneEcran? { didSet { save() } }

    /// Icône du `NSStatusItem`. Le rafraîchissement est à la charge de l'appelant
    /// (`MenuBarController.refreshIcon()`) : les préférences ne pilotent pas l'UI.
    @Published var menuBarIcon: MenuBarIcon = .logo { didSet { save() } }

    /// Icône de l'app (Finder, Launchpad, alertes). Posée par `IconeAppliquee`,
    /// à la charge de l'appelant comme `menuBarIcon`.
    @Published var iconeApp: IconeApp = .parDefaut { didSet { save() } }

    /// Le thème de l'app (Réglages ▸ Thème : teinte, fond, clarté) : toutes les couleurs en viennent,
    /// par `ThemeCourant`, et l'apparence qu'il impose aux fenêtres.
    @Published var themeDeLApp: Jetons.Theme = Jetons.themeParDefaut { didSet { save() } }

    /// Achever les clients gelés à la fermeture (voir `FreezeWatcher`). Activé
    /// par défaut : la règle d'abattage est assez stricte pour ne viser que des
    /// processus déjà morts en pratique, et c'est tout l'intérêt de la fonction
    /// qu'elle agisse sans qu'on la lui demande à chaque fois.
    @Published var killFrozenClients: Bool = true { didSet { save() } }

    /// Dernière disposition de rangement appliquée — celle que rejoue le
    /// raccourci. `nil` = jamais rangé.
    @Published var lastArrangement: Disposition? = nil { didSet { save() } }

    /// Raccourci de rangement des fenêtres. Sans défaut, comme `toggleBar` :
    /// une combinaison réservée au système est une combinaison prise à
    /// l'utilisateur.
    @Published var arrangeHotKey: HotKey? { didSet { save() } }

    /// Raccourci du geste « lancer la session ». Sans défaut, même règle.
    @Published var sessionHotKey: HotKey? { didSet { save() } }

    /// Les équipes — leurs compositions, persistées. Pas de bascule : la
    /// fonction n'existe que par ses équipes, et la rangée de la barre
    /// n'apparaît que s'il y en a, ou le temps d'un glisser pour en créer une.
    /// L'équipe **active**, elle, est un état de session de `WindowManager` —
    /// Synfus démarre toujours sur « Tous ».
    @Published var equipes: [Equipe] = [] { didSet { save() } }

    /// Raccourci « équipe suivante ». Sans défaut.
    @Published var equipeSuivanteHotKey: HotKey? { didSet { save() } }

    /// Raccourci « copier l'invitation suivante ». ⌘: par défaut — un choix de
    /// l'utilisateur, posé par `adoptDefaults` sur les sauvegardes antérieures.
    @Published var inviteHotKey: HotKey? { didSet { save() } }

    /// Le texte posé dans le presse-papiers, `%nom` remplacé par le perso.
    @Published var inviteFormat: String = InvitationComposer.formatParDefaut { didSet { save() } }

    /// Le raccourci copie toutes les invitations en une ligne plutôt qu'une
    /// par appui.
    @Published var inviteGroupee: Bool = false { didSet { save() } }

    /// Raccourci « zaap le plus proche du /travel copié ». Sans défaut.
    @Published var zaapHotKey: HotKey? { didSet { save() } }

    /// Réécrire de soi-même chaque `/travel` copié. Éteint par défaut : il
    /// regarde chaque copie, de n'importe quelle app.
    @Published var zaapAuto: Bool = false { didSet { save() } }

    /// Les cartes que le zaap doit épargner pour être proposé.
    @Published var zaapGainMinimal: Int = ItineraireZaap.gainParDefaut { didSet { save() } }

    /// Passer par le zaap que le jeu rattache à la sous-zone visée, même plus
    /// loin qu'un autre (`ItineraireZaap.zaap(vers:)`).
    @Published var zaapDuJeu: Bool = true { didSet { save() } }
    /// Les commandes glissées entre `/zaap` et `/travel`, telles que saisies
    /// (`ItineraireZaap.intercalees`).
    @Published var zaapIntercalees: String = "/a" { didSet { save() } }

    /// Les zaaps ajoutés à la main.
    @Published var zaapsAjoutes: [Zaap] = [] { didSet { save() } }

    /// Activation choisie, par `Zaap.cle` ; absent : `CatalogueZaaps.actifParDefaut`.
    @Published var zaapsChoix: [String: Bool] = [:] { didSet { save() } }

    /// Les zaaps proposés au clic droit du bouton de la barre, par `Zaap.cle`,
    /// dans l'ordre où ils ont été marqués.
    @Published var zaapsFavoris: [String] = [] { didSet { save() } }

    /// Les vues des cartes du jeu, téléchargées de DofusDB à la première
    /// ouverture : en vignette dans la palette, les listes et le panneau des
    /// quêtes, en fond des zaaps de l'onglet Zaaps — d'où sa clé.
    @Published var vuesCartes: Bool = true { didSet { save() } }

    /// Les lieux de la carte mis en avant dans la palette, par `Lieu.cle`.
    @Published var lieuxFavoris: [String] = [] { didSet { save() } }

    /// Les PNJ mis en avant dans la palette, par `PNJ.cle` (l'identifiant
    /// DofusDB, stable d'un téléchargement à l'autre).
    @Published var pnjsFavoris: [String] = [] { didSet { save() } }

    /// Les étiquettes libres (« Fri 1 », « Bouftou »), par `Zaap.cle`,
    /// `Lieu.cle` ou `PNJ.cle` : la palette les cherche avant les noms.
    @Published var etiquettes: [String: String] = [:] { didSet { save() } }

    /// Les derniers textes copiés depuis la palette, le plus récent d'abord.
    @Published var paletteRecents: [String] = [] { didSet { save() } }

    /// L'ordre des résultats de la palette (⌘T).
    @Published var paletteTri: TriPalette = .auto { didSet { save() } }

    /// Les entrées de la palette choisies, combien de fois : le tri « Auto » les fait remonter.
    @Published var paletteFrequentation = FrequentationPalette() { didSet { save() } }

    /// Les quêtes épinglées dans leur panneau, dans l'ordre d'ouverture.
    @Published var quetesEpinglees: [Int] = [] { didSet { save() } }

    /// L'étape où l'on en est de chaque quête, par identifiant de quête.
    @Published var quetesEtape: [String: Int] = [:] { didSet { save() } }

    /// Les objectifs cochés de chaque quête (identifiants DofusDB), par
    /// identifiant de quête.
    @Published var quetesValides: [String: [Int]] = [:] { didSet { save() } }

    /// L'objectif en cours de chaque quête — le dernier dont on a copié le
    /// trajet —, par identifiant de quête ; il s'efface quand on le coche.
    @Published var quetesEnCours: [String: Int] = [:] { didSet { save() } }

    /// Les objectifs décochés à la main, par identifiant de quête : la lecture
    /// du suivi ne les recoche pas, tant qu'il ne les remontre pas ouverts.
    @Published var quetesDecoches: [String: [Int]] = [:] { didSet { save() } }

    /// Les objectifs que la lecture du suivi a cochés d'elle-même, par
    /// identifiant de quête : seuls ceux-là se décochent quand le suivi les
    /// remontre ouverts. Une coche posée à la main, ou d'avant ce réglage,
    /// n'y est pas.
    @Published var quetesCochesLues: [String: [Int]] = [:] { didSet { save() } }

    /// Les ressources déjà réunies de chaque quête (identifiants d'objet), par
    /// identifiant de quête : « Tout copier » ne redonne que le reste.
    @Published var quetesRessourcesCochees: [String: [Int]] = [:] { didSet { save() } }

    /// Accès volontaire à l’assistant de forgemagie.
    @Published var forgemagieActive = false { didSet { save() } }

    /// Les objets épinglés de la forgemagie et leurs cibles, le dernier épinglé en tête.
    @Published var objetsFM: [ObjetFMEpingle] = [] { didSet { save() } }

    /// Les objectifs que le suivi du jeu montre faits se cochent à sa lecture.
    @Published var quetesCocherSuivi: Bool = true { didSet { save() } }

    /// Les objets de quête hors des ressources à réunir : ils ne s'achètent pas.
    @Published var quetesMasquerObjets: Bool = false { didSet { save() } }

    /// Le panneau des quêtes resserré : il tient au-dessus du jeu sans en
    /// cacher trop (`MetriquesQuete`).
    @Published var quetesCompact: Bool = true { didSet { save() } }

    /// Les panneaux posés sur le jeu pliés sur leur en-tête (`PanneauJeu`), avec la hauteur que
    /// chacun retrouve déplié : le cadre gardé par AppKit est alors celui du panneau plié.
    @Published var panneauxPlies: [String: Double] = [:] { didSet { save() } }

    /// La consigne de l'étape, au-dessus de ses objectifs : souvent redite par
    /// les objectifs eux-mêmes.
    @Published var quetesConsigne: Bool = true { didSet { save() } }

    /// La vue de la carte en vignette à côté de chaque objectif ; sans elle,
    /// elle ne paraît qu'en grand, au survol de la ligne.
    @Published var quetesVignettes: Bool = false { didSet { save() } }

    /// Raccourci de la palette. ⌘: par défaut (génération 7).
    @Published var paletteHotKey: HotKey? { didSet { save() } }

    /// Raccourci du panneau de chasse au trésor. ⌥⌘C par défaut (génération 9).
    @Published var chasseHotKey: HotKey? { didSet { save() } }

    /// Raccourci du panneau des quêtes. ⌥⌘Q par défaut (génération 9).
    @Published var quetesHotKey: HotKey? { didSet { save() } }

    /// Raccourci de l'outil « Almanax » (la palette sur sa vue). Sans défaut, comme `toggleBar`.
    @Published var almanaxHotKey: HotKey? { didSet { save() } }

    /// Raccourci du panneau d'aide aux boss. ⌥⌘B par défaut (génération 9).
    @Published var bossHotKey: HotKey? { didSet { save() } }

    /// Raccourci « Marquer ma case » contre le Comte Harebourg : la case sous le
    /// pointeur devient le pivot de la visée. Sans défaut.
    @Published var marquerLanceurHotKey: HotKey? { didSet { save() } }

    /// Le calque de visée contre le Comte Harebourg (`ViseePanel`). Activation volontaire uniquement.
    @Published var harebourgVisee: Bool = false { didSet { save() } }

    /// Le boss que montre le panneau d'aide.
    @Published var bossChoisi: CibleBoss = .special(.harebourg) { didSet { save() } }
    /// Le nom du boss de donjon choisi en toutes langues, tel que DofusDB l'a rendu : il
    /// titre le panneau, dans la langue du moment, tant que la liste des donjons n'est
    /// pas là. `nil` : jamais connu.
    @Published var nomsBossChoisi: [String: String]? { didSet { save() } }

    private var loading = false
    /// Dans `enUneEcriture` : les `save()` attendent sa fin, et n'en font qu'un.
    private var ecritureDifferee = false
    private var aEcrire = false

    /// Clé unique sous laquelle tout est sérialisé, dans le domaine
    /// `UserDefaults` de l'app — lui-même nommé d'après le `BUNDLE_ID`.
    static let key = "fr.synseria.synfus.preferences"

    private let store: PreferencesStore

    private init(store: PreferencesStore) {
        self.store = store
        load()
    }

    /// Instance jetable adossée à un stockage fourni, pour les tests.
    static func forTesting(store: PreferencesStore) -> Preferences {
        Preferences(store: store)
    }

    /// Un emplacement par chiffre, toujours : combien servent dépend des persos
    /// connectés (`HotKeyManager.rebind`), pas d'un réglage. Un emplacement que
    /// la sauvegarde n'a pas encore prend son défaut ; un raccourci effacé à la
    /// main reste effacé.
    private func completerHotKeys() {
        let emplacements = HotKey.digitRow.count
        if hotKeys.count < emplacements {
            hotKeys += (hotKeys.count..<emplacements).map { HotKey.defaultHotKey(slot: $0) }
        } else if hotKeys.count > emplacements {
            hotKeys.removeSubrange(emplacements...)
        }
    }

    /// Montre ou masque un bouton de la barre.
    func montrer(_ bouton: BoutonBarre, _ montre: Bool) {
        if montre { boutonsMasques.remove(bouton) } else { boutonsMasques.insert(bouton) }
    }

    /// Permute deux persos dans l'ordre de préférence.
    func swapOrder(_ first: String, _ second: String) {
        guard let a = characterOrder.firstIndex(of: first),
              let b = characterOrder.firstIndex(of: second)
        else { return }
        characterOrder.swapAt(a, b)
    }

    /// Déplacement depuis une liste (fenêtre de réglages).
    func move(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        var order = characterOrder
        order.move(fromOffsets: offsets, toOffset: destination)
        characterOrder = order
    }

    /// Enregistre les persos rencontrés pour la première fois, en fin de liste.
    func registerIfNeeded(names: [String]) {
        let unknown = names.filter { !characterOrder.contains($0) }
        guard !unknown.isEmpty else { return }
        characterOrder.append(contentsOf: unknown)
    }

    func forget(name: String) {
        forget(names: [name])
    }

    /// Oublie plusieurs persos d'un coup. Une écriture, pas une par nom :
    /// chaque affectation de `characterOrder` sérialise le JSON et réveille
    /// toutes les vues qui observent les préférences — « oublier les hors
    /// ligne » sur une liste de trente persos en faisait autant de tours.
    func forget(names: [String]) {
        let aRetirer = Set(names)
        guard characterOrder.contains(where: aRetirer.contains) else { return }
        characterOrder.removeAll(where: aRetirer.contains)
        restreindreEquipes()
    }

    /// Ne conserve dans l'ordre que les noms retenus par `isKept`.
    ///
    /// Sert à purger les entrées héritées d'avant le filtre d'enregistrement —
    /// versions du client, homonymes suffixés. L'égalité des tailles court-circuite
    /// l'écriture : sans elle, chaque démarrage réenregistrerait les préférences
    /// pour rien.
    func purgeOrder(keeping isKept: (String) -> Bool) {
        let filtered = characterOrder.filter(isKept)
        guard filtered.count != characterOrder.count else { return }
        characterOrder = filtered
        restreindreEquipes()
    }

    /// Change un perso d'équipe — ou l'en retire, avec `nil`. Le pendant de
    /// `swapOrder` : la règle est dans `Equipes`, et rien n'est écrit si rien
    /// ne change.
    func affecter(_ nom: String, aEquipe index: Int?) {
        let nouvelles = Equipes.affecter(nom, a: index, dans: equipes)
        if nouvelles != equipes { equipes = nouvelles }
    }

    /// Les équipes restent un sous-ensemble de `characterOrder` : un perso
    /// oublié ou purgé en sort aussi.
    private func restreindreEquipes() {
        let restreintes = Equipes.restreintes(equipes, aux: Set(characterOrder))
        if restreintes != equipes { equipes = restreintes }
    }

    /// Génération courante des raccourcis par défaut. À incrémenter — avec la
    /// reprise correspondante dans `adoptDefaults` — chaque fois que les défauts
    /// changent, sans quoi les installations existantes resteraient sur les
    /// anciens à jamais.
    static let defaultsVersion = 14

    /// Les défauts de la génération 1, ceux qu'une installation existante peut
    /// encore porter sans que l'utilisateur les ait choisis. Seules ces
    /// valeurs-là sont reprises : un raccourci personnalisé, ou effacé
    /// délibérément, n'est jamais réécrit.
    private static let legacyCycleNext = HotKey(keyCode: 48, modifiers: UInt32(controlKey))
    private static let legacyCyclePrevious = HotKey(
        keyCode: 48, modifiers: UInt32(controlKey) | UInt32(shiftKey))
    private static let legacyToggleAutoFocus = HotKey(keyCode: 50, modifiers: UInt32(cmdKey))
    /// ⌘:, l'invitation des générations 6 : la palette le prend en 7.
    private static let legacyInvite = HotKey(keyCode: 47, modifiers: UInt32(cmdKey))
    /// Le tri de la palette jusqu'à la génération 7.
    private static let legacyPaletteTri = TriPalette.proximite
    private static let legacyZaapGainMinimal = 5

    /// Fait passer une sauvegarde ancienne au jeu de raccourcis courant.
    ///
    /// ⌘@ devient l'avancée dans la barre — le geste le plus répété, sur la
    /// touche la plus facile à atteindre — et la bascule du passage automatique
    /// migre vers un autre modificateur ; l'aperçu d'ensemble reçoit son
    /// premier défaut.
    ///
    /// Rend `true` s'il y a eu quelque chose à reprendre, pour que l'appelant
    /// n'écrive les préférences que dans ce cas.
    @discardableResult
    func adoptDefaults(from version: Int?) -> Bool {
        let from = version ?? 1
        guard from < Self.defaultsVersion else { return false }

        if from < 2 {
            if cycleNext == Self.legacyCycleNext { cycleNext = .defaultCycleNext }
            if cyclePrevious == Self.legacyCyclePrevious { cyclePrevious = .defaultCyclePrevious }
            // `nil` compris : la bascule est apparue après coup, une sauvegarde
            // plus ancienne que la clé ne l'a jamais eue. Passé cette reprise, un
            // raccourci effacé le reste — c'est la génération inscrite qui fait la
            // différence entre « jamais eu » et « retiré exprès ».
            if toggleAutoFocus == Self.legacyToggleAutoFocus || toggleAutoFocus == nil {
                toggleAutoFocus = .defaultToggleAutoFocus
            }
            // L'aperçu d'ensemble n'a jamais eu de défaut : le poser ne retire
            // donc rien à personne. Il ne déclenche aucune demande d'autorisation
            // — la capture ne part que si l'enregistrement de l'écran est déjà
            // accordé.
            if previewHotKey == nil { previewHotKey = .defaultPreview }
        }

        // La génération 2 posait la navigation sur le keycode 50 en le croyant
        // « la touche sous Échap ». C'est vrai d'un clavier ANSI seulement : sur
        // un ISO, cette position est le keycode 10 et le 50 est la touche `<>`.
        // Les raccourcis étaient donc bien enregistrés, mais sur une touche que
        // personne n'allait chercher — muets, en pratique.
        if from < 3 { moveToEscapeRow() }

        // Les générations 4 et 5 donnaient et déplaçaient le raccourci qui
        // armait le mode « enchaîner ». Le mode a disparu au profit du clic
        // modifié (`ClickModifier`) : la clé `advanceArmHotKey` d'une
        // sauvegarde ancienne est simplement ignorée à la lecture.

        // L'invitation par presse-papiers est arrivée avec la génération 6 :
        // une sauvegarde plus ancienne ne l'a jamais eue.
        if from < 6, inviteHotKey == nil { inviteHotKey = .defaultInvite }

        // La palette arrive avec la génération 7 et prend ⌘: ; l'invitation,
        // aussi dans la palette (`/invite`), passe à ⇧⌘: si elle y était.
        if from < 7 {
            if inviteHotKey == Self.legacyInvite { inviteHotKey = .defaultInvite }
            if paletteHotKey == nil { paletteHotKey = .defaultPalette }
        }

        // La génération 8 range la palette par « Auto » ; une sauvegarde écrivait
        // toujours son tri, l'ancien défaut ne se distingue pas d'un choix.
        if from < 8, paletteTri == Self.legacyPaletteTri { paletteTri = .auto }

        // La génération 9 donne aux trois panneaux ⌥⌘Q, ⌥⌘C et ⌥⌘B. Seulement à qui n'avait rien réglé,
        // et jamais une combinaison qu'un autre geste tient déjà : elle reste vide.
        if from < 9 {
            for (chemin, defaut) in [(\Preferences.quetesHotKey, HotKey.defaultQuetes),
                                     (\.chasseHotKey, .defaultChasse), (\.bossHotKey, .defaultBoss)]
            where self[keyPath: chemin] == nil && !raccourcisGlobaux.contains(defaut) {
                self[keyPath: chemin] = defaut
            }
        }
        if from < 11 {
            lirePosition = true
            lireCombat = true
        }
        // Une visée activée par défaut ne vaut pas accord pour une aide expérimentale.
        if from < 13 { harebourgVisee = false }
        reprendreGainZaap(depuis: from)
        return true
    }

    /// Les générations 10 à 12 proposaient déjà une carte. Un seuil de cinq y est volontaire.
    private func reprendreGainZaap(depuis generation: Int) {
        guard generation < 10 || generation == 13, zaapGainMinimal == Self.legacyZaapGainMinimal else { return }
        zaapGainMinimal = ItineraireZaap.gainParDefaut
    }

    /// Le geste de l'éclair de la barre, de son raccourci et du menu : passer au perso qui réclame
    /// l'attention, ou seulement le signaler.
    var passageAuto: Bool { attentionAction == .focus }

    func basculerPassageAuto() {
        attentionAction = passageAuto ? .highlight : .focus
    }

    var raccourciVisee: HotKey? { harebourgVisee ? marquerLanceurHotKey : nil }

    /// Tous les raccourcis globaux — ceux dont un doublon se signale, quel
    /// que soit l'onglet qui les règle.
    var raccourcisGlobaux: [HotKey?] {
        hotKeys + [
            cycleNext, cyclePrevious, toggleBar, previewHotKey, arrangeHotKey, sessionHotKey,
            equipeSuivanteHotKey, inviteHotKey, zaapHotKey, chasseHotKey, quetesHotKey, bossHotKey, paletteHotKey,
            almanaxHotKey, toggleAutoFocus, raccourciVisee,
        ]
    }

    /// Remet tous les raccourcis à leur défaut — ceux qui n'en ont pas sont
    /// effacés. L'appelant réenregistre (`HotKeyManager.rebind`).
    func resetShortcuts() {
        hotKeys = HotKey.digitRow.indices.map { HotKey.defaultHotKey(slot: $0) }
        cycleNext = .defaultCycleNext
        cyclePrevious = .defaultCyclePrevious
        toggleAutoFocus = .defaultToggleAutoFocus
        previewHotKey = .defaultPreview
        inviteHotKey = .defaultInvite
        paletteHotKey = .defaultPalette
        toggleBar = nil
        arrangeHotKey = nil
        sessionHotKey = nil
        equipeSuivanteHotKey = nil
        zaapHotKey = nil
        almanaxHotKey = nil
        marquerLanceurHotKey = nil
        chasseHotKey = .defaultChasse
        quetesHotKey = .defaultQuetes
        bossHotKey = .defaultBoss
    }

    /// Reporte sur la touche sous Échap les raccourcis restés sur le keycode 50.
    /// Sur un clavier ANSI, où les deux coïncident, c'est sans effet.
    private func moveToEscapeRow() {
        guard HotKey.escapeRowKey != HotKey.ansiGraveKey else { return }
        func replaced(_ hotKey: HotKey?) -> HotKey? {
            guard let hotKey, hotKey.keyCode == HotKey.ansiGraveKey else { return hotKey }
            return HotKey(keyCode: HotKey.escapeRowKey, modifiers: hotKey.modifiers)
        }
        cycleNext = replaced(cycleNext)
        cyclePrevious = replaced(cyclePrevious)
        toggleAutoFocus = replaced(toggleAutoFocus)
        previewHotKey = replaced(previewHotKey)
        toggleBar = replaced(toggleBar)
    }

    // MARK: - Persistance

    /// Chaque réglage, une ligne : sa clé dans la sauvegarde et sa propriété.
    /// Le défaut n'y figure pas — c'est la valeur initiale de la propriété, que
    /// garde une clé absente : `load()` ne passe qu'une fois, sur une instance
    /// neuve. Les clés sont celles des sauvegardes existantes, à ne jamais
    /// renommer ; une clé inconnue de cette table est ignorée à la lecture.
    private static let reglages: [Reglage] = [
        .requis("characterOrder", \.characterOrder),
        .requis("hotKeys", \.hotKeys),
        .optionnel("cycleNext", \.cycleNext),
        .optionnel("cyclePrevious", \.cyclePrevious),
        .requis("barVisible", \.barVisible),
        .point(x: "barOriginX", y: "barOriginY", \.barOrigin),
        .requis("showNumbers", \.showNumbers),
        .facultatif("showClasses", \.showClasses),
        .facultatif("reduirePersosInactifs", \.reduirePersosInactifs),
        .facultatif("attentionAction", \.attentionAction),
        // Sans défaut à la lecture : un raccourci vide est un choix. Les
        // sauvegardes plus anciennes que la clé sont rattrapées par
        // `adoptDefaults`, une fois.
        .optionnel("toggleAutoFocus", \.toggleAutoFocus),
        .optionnel("toggleBar", \.toggleBar),
        .facultatif("barOnlyWithDofus", \.barOnlyWithDofus),
        .facultatif("panneauxSeulementDofus", \.panneauxSeulementDofus),
        .facultatif("autoCenterBar", \.autoCenterBar),
        .facultatif("menuBarIcon", \.menuBarIcon),
        .facultatif("iconeApp", \.iconeApp),
        .theme("theme"),
        .facultatif("showPreviewOnHover", \.showPreviewOnHover),
        .optionnel("previewHotKey", \.previewHotKey),
        .facultatif("advanceOnClick", \.advanceOnClick),
        .facultatif("advanceModifier", \.advanceModifier),
        .facultatif("signalerBascule", \.signalerBascule),
        .facultatif("lirePosition", \.lirePosition),
        .facultatif("lireCombat", \.lireCombat),
        .facultatif("aideHuppermage", \.aideHuppermage),
        .facultatif("lireCombatDerriere", \.lireCombatDerriere),
        .optionnel("zonePosition", \.zonePosition),
        .optionnel("zoneCombat", \.zoneCombat),
        .optionnel("zoneChasse", \.zoneChasse),
        .optionnel("zoneQuetes", \.zoneQuetes),
        .optionnel("zoneVie", \.zoneVie),
        .optionnel("zoneSurvol", \.zoneSurvol),
        .optionnel("zoneTchat", \.zoneTchat),
        .facultatif("killFrozenClients", \.killFrozenClients),
        .optionnel("lastArrangement", \.lastArrangement),
        .optionnel("arrangeHotKey", \.arrangeHotKey),
        .optionnel("sessionHotKey", \.sessionHotKey),
        .facultatif("equipes", \.equipes),
        .optionnel("equipeSuivanteHotKey", \.equipeSuivanteHotKey),
        .optionnel("inviteHotKey", \.inviteHotKey),
        .facultatif("inviteFormat", \.inviteFormat),
        .facultatif("inviteGroupee", \.inviteGroupee),
        .optionnel("zaapHotKey", \.zaapHotKey),
        .facultatif("zaapAuto", \.zaapAuto),
        .facultatif("zaapGainMinimal", \.zaapGainMinimal),
        .facultatif("zaapDuJeu", \.zaapDuJeu),
        .facultatif("zaapIntercalees", \.zaapIntercalees),
        .enTexte("canalDeMiseAJour", \.canalDeMiseAJour, ecrit: \.rawValue, lu: CanalDeMiseAJour.init(rawValue:)),
        .optionnel("derniereVersionLancee", \.derniereVersionLancee),
        .optionnel("derniereVersionNotifiee", \.derniereVersionNotifiee),
        .facultatif("partagerStatistiques", \.partagerStatistiques),
        .facultatif("zaapsAjoutes", \.zaapsAjoutes),
        .facultatif("zaapsChoix", \.zaapsChoix),
        .facultatif("zaapsFavoris", \.zaapsFavoris),
        .optionnel("chasseHotKey", \.chasseHotKey),
        .optionnel("bossHotKey", \.bossHotKey),
        .optionnel("quetesHotKey", \.quetesHotKey),
        .optionnel("almanaxHotKey", \.almanaxHotKey),
        .optionnel("marquerLanceurHotKey", \.marquerLanceurHotKey),
        .facultatif("forgemagieActive", \.forgemagieActive),
        .facultatif("harebourgVisee", \.harebourgVisee),
        .facultatif("bossChoisi", \.bossChoisi),
        .optionnel("nomsBossChoisi", \.nomsBossChoisi),
        .facultatif("lieuxFavoris", \.lieuxFavoris),
        .facultatif("pnjsFavoris", \.pnjsFavoris),
        .facultatif("etiquettes", \.etiquettes),
        .optionnel("paletteHotKey", \.paletteHotKey),
        .facultatif("paletteRecents", \.paletteRecents),
        .enTexte("paletteTri", \.paletteTri, ecrit: \.rawValue, lu: TriPalette.init(rawValue:)),
        .facultatif("paletteFrequentation", \.paletteFrequentation),
        .facultatif("quetesEpinglees", \.quetesEpinglees),
        .facultatif("quetesEtape", \.quetesEtape),
        .facultatif("quetesValides", \.quetesValides),
        .facultatif("quetesMasquerObjets", \.quetesMasquerObjets),
        .facultatif("quetesCompact", \.quetesCompact),
        .facultatif("panneauxPlies", \.panneauxPlies),
        .facultatif("quetesConsigne", \.quetesConsigne),
        .facultatif("quetesVignettes", \.quetesVignettes),
        .facultatif("quetesEnCours", \.quetesEnCours),
        .facultatif("quetesCocherSuivi", \.quetesCocherSuivi),
        .facultatif("quetesDecoches", \.quetesDecoches),
        .facultatif("quetesCochesLues", \.quetesCochesLues),
        .facultatif("quetesRessourcesCochees", \.quetesRessourcesCochees),
        .facultatif("objetsFM", \.objetsFM),
        .facultatif("zaapsVueCarte", \.vuesCartes),
        .boutonsMasques("boutonsMasques"),
    ]

    /// Les booléens qui portaient chacun un bouton de la barre avant
    /// `boutonsMasques` : relus tant qu'une sauvegarde n'a pas la nouvelle clé.
    private static let boutonsHerites: [(BoutonBarre, Cle)] = [
        (.quetes, "quetesBouton"), (.boss, "bossBouton"), (.chasse, "chasseBouton"), (.palette, "zaapBouton"),
    ]

    /// Génération du jeu de raccourcis par défaut appliqué à la sauvegarde.
    /// Absente des sauvegardes d'avant la refonte, d'où le repli sur 1 à la
    /// lecture (`adoptDefaults`).
    private static let cleGeneration: Cle = "defaultsVersion"

    /// Plusieurs réglages changés par un même geste — une coche, une lecture
    /// du suivi — ne s'écrivent qu'une fois : chaque écriture encode tout en
    /// JSON et passe par `cfprefsd`. Imbriqués, les lots n'en font qu'un.
    func enUneEcriture<Resultat>(_ modifier: () -> Resultat) -> Resultat {
        guard !ecritureDifferee else { return modifier() }
        ecritureDifferee = true
        let resultat = modifier()
        ecritureDifferee = false
        if aEcrire {
            aEcrire = false
            save()
        }
        return resultat
    }

    private func save() {
        guard !loading else { return }
        guard !ecritureDifferee else { aEcrire = true; return }
        if let data = try? JSONEncoder().encode(Ecriture(prefs: self)) {
            store.enregistrer(data, pour: Self.key)
        }
    }

    private func load() {
        loading = true

        guard let data = store.donnees(pour: Self.key),
              let lecture = try? JSONDecoder().decode(Lecture.self, from: data)
        else {
            // Premier lancement : ⌘1 à ⌘0 pour l'accès direct, et toute la
            // navigation sur la touche sous Échap.
            premierLancement = true
            hotKeys = HotKey.digitRow.indices.map { HotKey.defaultHotKey(slot: $0) }
            cycleNext = .defaultCycleNext
            cyclePrevious = .defaultCyclePrevious
            toggleAutoFocus = .defaultToggleAutoFocus
            previewHotKey = .defaultPreview
            inviteHotKey = .defaultInvite
            paletteHotKey = .defaultPalette
            quetesHotKey = .defaultQuetes
            chasseHotKey = .defaultChasse
            bossHotKey = .defaultBoss
            loading = false
            completerHotKeys()
            return
        }

        for affecter in lecture.affectations { affecter(self) }

        loading = false
        completerHotKeys()
        // La reprise se fait le drapeau `loading` relâché : c'est elle, et elle
        // seule, qui doit réécrire la sauvegarde — ne serait-ce que pour y
        // inscrire la génération, sans quoi elle se rejouerait à chaque lancement.
        if adoptDefaults(from: lecture.generation) { save() }
    }

    /// Une clé de la sauvegarde JSON.
    private struct Cle: CodingKey, ExpressibleByStringLiteral {
        let stringValue: String
        init(stringValue: String) { self.stringValue = stringValue }
        init(stringLiteral value: String) { stringValue = value }
        var intValue: Int? { nil }
        init?(intValue _: Int) { nil }
    }

    /// Comment un réglage s'écrit et se relit. La lecture n'affecte rien : elle
    /// rend l'affectation à faire, pour que la sauvegarde se lise entière ou
    /// pas du tout — une valeur mal typée la rend illisible, comme autrefois.
    @MainActor
    private struct Reglage {
        let ecrire: @MainActor (Preferences, inout KeyedEncodingContainer<Cle>) throws -> Void
        let lire: @MainActor (KeyedDecodingContainer<Cle>) throws -> (@MainActor (Preferences) -> Void)?

        /// Une clé des toutes premières sauvegardes : sans elle, la sauvegarde
        /// est illisible et l'on repart des défauts du premier lancement.
        static func requis<V: Codable>(
            _ cle: Cle, _ chemin: ReferenceWritableKeyPath<Preferences, V>
        ) -> Reglage {
            Reglage(ecrire: { try $1.encode($0[keyPath: chemin], forKey: cle) },
                    lire: { conteneur in
                        let valeur = try conteneur.decode(V.self, forKey: cle)
                        return { $0[keyPath: chemin] = valeur }
                    })
        }

        /// Une clé apparue après coup : absente ou `null`, la propriété garde
        /// sa valeur initiale.
        static func facultatif<V: Codable>(
            _ cle: Cle, _ chemin: ReferenceWritableKeyPath<Preferences, V>
        ) -> Reglage {
            Reglage(ecrire: { try $1.encode($0[keyPath: chemin], forKey: cle) },
                    lire: { conteneur in
                        guard let valeur = try conteneur.decodeIfPresent(V.self, forKey: cle)
                        else { return nil }
                        return { $0[keyPath: chemin] = valeur }
                    })
        }

        /// Une valeur qui peut manquer : `nil` n'est pas écrit du tout.
        static func optionnel<V: Codable>(
            _ cle: Cle, _ chemin: ReferenceWritableKeyPath<Preferences, V?>
        ) -> Reglage {
            Reglage(ecrire: { try $1.encodeIfPresent($0[keyPath: chemin], forKey: cle) },
                    lire: { conteneur in
                        guard let valeur = try conteneur.decodeIfPresent(V.self, forKey: cle)
                        else { return nil }
                        return { $0[keyPath: chemin] = valeur }
                    })
        }

        /// Une valeur écrite en texte : une valeur illisible (version plus récente, JSON
        /// retouché) laisse le défaut au lieu de rendre toute la sauvegarde illisible.
        static func enTexte<V>(
            _ cle: Cle, _ chemin: ReferenceWritableKeyPath<Preferences, V>,
            ecrit: @escaping @MainActor (V) -> String, lu: @escaping @MainActor (String) -> V?
        ) -> Reglage {
            Reglage(ecrire: { try $1.encode(ecrit($0[keyPath: chemin]), forKey: cle) },
                    lire: { conteneur in
                        guard let texte = try conteneur.decodeIfPresent(String.self, forKey: cle),
                              let valeur = lu(texte)
                        else { return nil }
                        return { $0[keyPath: chemin] = valeur }
                    })
        }

        /// Le thème, d'un bloc. Sans lui, une sauvegarde d'avant le thème continu : ses clés en texte
        /// (`themeDeLApp`, `nuanceDeLApp`, `fondDeLApp`, ou plus anciennes `couleurDeLApp` et
        /// `apparence`) se convertissent une fois (`ConversionDuTheme`) et ne s'écrivent plus. Un
        /// thème illisible (version plus récente) laisse le défaut sans rendre la sauvegarde illisible.
        static func theme(_ cle: Cle) -> Reglage {
            Reglage(ecrire: { try $1.encode($0.themeDeLApp, forKey: cle) },
                    lire: { conteneur in
                        if conteneur.contains(cle) {
                            guard let theme = try? conteneur.decode(Jetons.Theme.self, forKey: cle) else { return nil }
                            return { $0.themeDeLApp = theme }
                        }
                        func texte(_ cle: Cle) -> String? { try? conteneur.decodeIfPresent(String.self, forKey: cle) }
                        let ancien = ConversionDuTheme.Ancien(theme: texte("themeDeLApp"), nuance: texte("nuanceDeLApp"),
                                                              fond: texte("fondDeLApp"), couleurDeLApp: texte("couleurDeLApp"),
                                                              apparence: texte("apparence"))
                        guard ancien != ConversionDuTheme.Ancien() else { return nil }
                        let theme = ConversionDuTheme.relire(ancien)
                        return { $0.themeDeLApp = theme }
                    })
        }

        /// Les boutons masqués, écrits dans l'ordre de la barre pour que la
        /// sauvegarde ne change pas d'un lancement à l'autre. Relus en texte :
        /// un bouton inconnu (version plus récente) est ignoré au lieu de rendre
        /// la sauvegarde illisible. Sans la clé, les anciens booléens à `false`
        /// donnent les boutons masqués.
        static func boutonsMasques(_ cle: Cle) -> Reglage {
            Reglage(ecrire: { prefs, conteneur in
                        let masques = BoutonBarre.allCases.filter(prefs.boutonsMasques.contains)
                        try conteneur.encode(masques.map(\.rawValue), forKey: cle)
                    },
                    lire: { conteneur in
                        var masques: Set<BoutonBarre> = []
                        if let noms = try conteneur.decodeIfPresent([String].self, forKey: cle) {
                            masques = Set(noms.compactMap(BoutonBarre.init(rawValue:)))
                        } else {
                            for (bouton, ancienne) in Preferences.boutonsHerites
                            where try conteneur.decodeIfPresent(Bool.self, forKey: ancienne) == false {
                                masques.insert(bouton)
                            }
                        }
                        guard !masques.isEmpty else { return nil }
                        return { $0.boutonsMasques = masques }
                    })
        }

        /// Un point écrit en deux coordonnées ; il n'est relu que si les deux
        /// y sont — toutes deux décodées d'abord, pour qu'une valeur mal typée
        /// rende la sauvegarde illisible quelle que soit sa voisine.
        static func point(
            x cleX: Cle, y cleY: Cle, _ chemin: ReferenceWritableKeyPath<Preferences, CGPoint?>
        ) -> Reglage {
            Reglage(ecrire: { prefs, conteneur in
                        let point = prefs[keyPath: chemin]
                        try conteneur.encodeIfPresent(point.map { Double($0.x) }, forKey: cleX)
                        try conteneur.encodeIfPresent(point.map { Double($0.y) }, forKey: cleY)
                    },
                    lire: { conteneur in
                        let x = try conteneur.decodeIfPresent(Double.self, forKey: cleX)
                        let y = try conteneur.decodeIfPresent(Double.self, forKey: cleY)
                        guard let x, let y else { return nil }
                        return { $0[keyPath: chemin] = CGPoint(x: x, y: y) }
                    })
        }
    }

    /// La sauvegarde à écrire : chaque réglage, puis la génération courante.
    @MainActor
    private struct Ecriture: @MainActor Encodable {
        let prefs: Preferences

        func encode(to encoder: any Encoder) throws {
            var conteneur = encoder.container(keyedBy: Cle.self)
            for reglage in Preferences.reglages { try reglage.ecrire(prefs, &conteneur) }
            try conteneur.encode(Preferences.defaultsVersion, forKey: Preferences.cleGeneration)
        }
    }

    /// Une sauvegarde relue : les affectations à faire, et sa génération.
    @MainActor
    private struct Lecture: @MainActor Decodable {
        let affectations: [@MainActor (Preferences) -> Void]
        let generation: Int?

        init(from decoder: any Decoder) throws {
            let conteneur = try decoder.container(keyedBy: Cle.self)
            affectations = try Preferences.reglages.compactMap { try $0.lire(conteneur) }
            generation = try conteneur.decodeIfPresent(Int.self, forKey: Preferences.cleGeneration)
        }
    }
}
