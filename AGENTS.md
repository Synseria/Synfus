# CLAUDE.md

Synfus : app AppKit `LSUIElement` (barre de menus, pas de Dock) qui montre les persos Dofus
connectés et bascule de l'un à l'autre. Cette page est la carte ; le détail de chaque domaine est
dans un skill de `.claude/skills/` (index en bas), à charger avant d'y toucher.

## Langue

Le dépôt est intégralement en français, accents compris : commentaires, clés et textes source de
l'interface, messages des scripts, documentation. L'interface est traduite en anglais et en
espagnol : aucun libellé en dur dans une vue, tout passe par `L("clé")` (skill `localisation`).

## Commandes

```sh
swift build                   # compilation debug rapide (pas de bundle)
sh test.sh                    # suite complète (Swift Testing), sortie filtrée
sh test.sh PreferencesTests   # une suite ou un test ; plusieurs filtres = l'un ou l'autre
sh run.sh [--start | --install [--start]]      # build Debug .build/dev/, ou Release dans /Applications
sh build.sh [--release [X.Y.Z] | --publish X.Y.Z[-rc.N]]   # dist/Synfus.app, DMG ou publication GitHub
```

Les lots visent `main`. Pour la livraison, voir la compétence `publier`. Dans ce dépôt,
`sh build.sh --publish X.Y.Z[-rc.N]` part de `main` propre, vérifie les notes dans
`CHANGELOG.md`, teste, pousse la branche et le tag, puis **publie depuis ce Mac**
(`PUBLICATION_PAR_CI=0`, le runner n'a pas Xcode 27) : `Tools/publier-release.sh` compile arm64 +
x86_64 en `DISTRIBUTION=1` (ad hoc), fait DMG, SHA256 et release GitHub, notes
tirées de `CHANGELOG.md`. `release.yml` ne fait que rejouer ce script.

Diagnostic en ligne de commande, **par le binaire installé** — l'autorisation Accessibilité est
liée à l'identité signée, celui de `.build/` ne l'a pas :

```sh
/Applications/Synfus.app/Contents/MacOS/Synfus --dump-dock dofus 30   # attributs AX du Dock
/Applications/Synfus.app/Contents/MacOS/Synfus --dump-windows         # fenêtres AX des clients
# Coût capture par zone / entière, relevé dans $TMPDIR/synfus-banc-captures.txt. Par `open` :
# l'autorisation d'enregistrer l'écran est celle du processus responsable, pas du terminal.
open -n -W -a /Applications/Synfus.app --args --banc-captures Code 30
SYNFUS_CAPTURE=~/Library/Logs/Synfus/captures/x.png sh test.sh RealCapture   # OCR sur une capture
```

## Contraintes dures

- **Toujours le Xcode et le Swift les plus récents** (Xcode 27, Swift 6.4) : `swift-tools-version`
  et runner de CI (`xcode-27`) suivent la dernière version. **macOS 26 minimum**, comme toutes les
  apps Synseria : jamais de repli pour 14/15 ; une API macOS 27 passe par `#available(macOS 27, *)`.
- **Swift 6, concurrence stricte, sans dérogation.** L'état vit sur main : toute classe à état est
  `@MainActor` (`Preferences` comprise) ; tout rappel livré sur main (Timer, notification, sink
  Combine, moniteur `NSEvent`) repasse par `MainActor.assumeIsolated` ; le callback C de `HotKeyManager` par `DispatchQueue.main.async`.
  Seules exceptions, des **acteurs sans état partagé** pour le travail bloquant, où n'entrent et
  ne sortent que des valeurs `Sendable` : `ClientInventoryEngine` (inventaire AX),
  `DockGeometryReader` (relevé AX du Dock), `PreviewCaptureEngine` (captures), `MoteurOCR` (Vision) ;
  la préparation d'une mise à jour vit dans `SynseriaKit` (`MiseAJour`).
- **Un seul foyer par logique.** Avant d'écrire une fonction, chercher celle qui existe ; quand une
  correction touche un chemin, vérifier que son jumeau en bénéficie. Foyers : lecture AX
  `AccessibilityReader` ; processus Dofus `DofusProcesses` ; titres `WindowTitle` ; fermeture
  `ClientTerminator` ; presse-papiers `PressePapiers` ; API DofusDB `DofusDB` (lots d'identifiants : `parIdentifiants`) ; images du jeu `ImagesDofusDB` (vues de carte : `VueCarte`, toujours réduites) ; effectif `republierEffectif` ; coût d'un trajet depuis le perso `ZaapClipboard` (`cout(depuis:)`, `tournee`) ; zaaps actifs indexés `ZaapClipboard.zaapsSitues` ; classes
  `ClassesStore.catalogue` ; marque `SynfusMark` (ses variantes `IconeApp`, posées par `IconeAppliquee`) ; emblème de classe d'un perso `EmblemeClasse` ; signe Synseria (À propos) `SigneSynseria` de la trousse, emblème `Resources/synseria-embleme-synfus.svg` (copie de `marque/` du SDS) ; couleurs, polices et tailles `Jetons` (paquet public SynseriaKit, `import SynseriaDesign` ; ce qui est propre à Synfus, `JetonsPropres.swift`, engendré par Synseria-Design, jamais retouché ; le thème courant : `Color.jeton(\.plaque)`, `Jetons.typoCorps.font`) ; composants communs (boutons `BoutonPrincipal`/`BoutonBorde`/…, `SegmenteTexte`, `ToucheDeClavier`, `Badge`, interrupteur `.interrupteur`, `carte(marge:)`, `Confirmation`, Réglages ▸ Thème `ReglagesDuTheme`) : la trousse du même paquet ; confirmation hors vue `ConfirmationHorsVue` ; libellés `L()` ; voix d'état `EtatVisuel` (`fondEtat`, `StyleEtat`), ce qui flotte `surfaceFlottante()` (son texte sur `plaquePleine()`, à `opacitePlaque` ; filet sur le verre `Color.traitSurVerre`), retour de copie `SignalCopie` + `IconeCopie`, mot à filet fin (« intérieur », « 3 positions ») `EtiquetteFilet`, autorisation d'écran manquante `LigneAutorisation` (`Interface/Composants.swift`), en tête d'une section de Réglages qui en dépend `LigneAutorisationSiManquante` ; actualisation des données DofusDB `DonneesDuJeu.actualiser` (une ligne, Général ▸ Avancé) ; place d'un panneau sur l'écran `PanneauxJeu` (`surUnEcran`, `rattraper`, `placer`) ; panneau posé sur le jeu, jamais clé, qui garde son haut `PanneauDeJeu` (quêtes comprises) ; sa forme, bandeau d'en-tête et corps sur plaque, `CadrePanneau` ; son pliage `PanneauxJeu.plie`/`basculerPliage` (`PanneauJeu`) et son bouton `BoutonPliage` ; son curseur (la main sur ce qui se clique) `SuiviCurseur` de `PanneauDeJeu` ; sa construction, à la hauteur de son contenu et à largeur réglable, `PanneauxJeu.construire` ; ses bords à saisir, tailles minimale et maximale, `bordsRedimensionnables` (`Interface/RedimensionPanneau.swift`) ; texte lu ou tapé comparé à des noms `Ressemblance` ; pertinence d'un résultat de la palette `ScorePalette` ;
  zones de lecture `GenreLecture` (retrouvées seules après un échec : `ZonesRetrouvees`) ; case ↔ point de la grille isométrique `GrilleIso` ; pointeur → fraction du contenu `ZoneEcran.fraction` ; cadre d'une fenêtre à l'écran sans Accessibilité `CrossSpaceTitles.cadreAffiche` ; pivot et arrivées de la visée du Comte `ViseeHarebourg` (calque `ViseePanel`) ; flèches d'un groupe à choix unique (segment, tuiles) `groupeSelection` + `elementDeGroupe` (`Interface/GroupeSelection.swift`) ; onglets à icône et libellé qui ne prennent pas le focus `SegmenteIcones` ; symbole d'une commande ou d'une variable de la palette `CommandeJeu.symbole` / `VariableJeu.symbole` ; symbole des boss `Boss.symbole` ; coches, décoches, objectif en cours et étape des quêtes `Preferences.cocher` / `appliquer` (`CochesQuete`) ; coût d'un trajet `ItineraireZaap.cartes` ; distance à pied `ItineraireZaap.aPied` ; case hors du Monde des Douze `ReseauSousZones.horsDesDouze` (une entrée de palette vers une case : `versCase`) ;
  poids d'une rune ou d'une ligne `CatalogueFM` ; issue d'une fusion `FusionFM` ; chances d'une rune `ProbabilitesFM` ; rune conseillée `ConseilFM` ; difficulté d'un jet `DifficulteFM` ; objet reconnu `ObjetConnu` ; plafonds `ObjetFM.depasseraitPlafond` ; infobulle d'un panneau posé sur le jeu `infobulleSurvol` (`InfobulleFlottante`, aussi celle de la barre) ; champ nombre (flèches, molette) `ChampNombre` ;
  grille de combat et case active retrouvées sur l'écran `PlateauCombat` ; portée du sort préparé `PorteeSort` ;
  calque qui dessine sur le contenu du jeu `CalqueSurJeu` (fenêtre du perso devant, pointeur : `FenetreJeu`) ;
  geste compté pour les statistiques `UsageStore.compter` ; plusieurs réglages d'un geste, une écriture `Preferences.enUneEcriture` ; résultat redemandé à chaque rendu
  `DernierCalcul` (sous la clé de ses entrées ; réglages des trajets et carte : `ZaapClipboard.revisionTrajets`).
- Les constantes `extern CFStringRef` de l'Accessibilité (`kAXTrustedCheckOptionPrompt`,
  `"AXFullScreen"`…) sont refusées par la concurrence stricte : citer leur valeur littérale.
- **Synfus n'émet, ne rejoue ni ne duplique aucun évènement.** Il change la fenêtre devant, pose
  position et taille, écrit le presse-papiers, termine des processus — jamais un clic ni une
  touche synthétisés, jamais de `CGEventTap`, aucun délai randomisé. Rejouer une action sur
  plusieurs clients serait un multiplicateur, interdit par les CGU de Dofus.
- **Aucun visuel du jeu dans le dépôt ni le bundle** (CGU Dofus, art. 13.2) : seulement des URL
  de DofusDB, téléchargées par l'app dans les caches de l'utilisateur (skill `marque-assets`).
  Les captures de `docs/screenshots` (`SYNFUS_CAPTURES=$PWD/docs/screenshots sh test.sh
  CapturesTests`, à part, écran allumé) s'en passent d'office : `Ressources.visuelsDuJeu`.
- **Identité TCC** : `signature.sh` choisit Developer ID, puis Apple Development de l'équipe
  `339WUY8TXY`, puis tout autre Apple Development, puis ad hoc (CI et toute distribution). Changer d'identité ou de `BUNDLE_ID`
  (`fr.synseria.Synfus`) fait réautoriser Accessibilité et enregistrement de l'écran ; le
  `BUNDLE_ID` nomme aussi le fichier de préférences. Signature en **runtime durci** (bibliothèque
  injectée refusée), sans entitlement : JIT, variable `DYLD_*`, bibliothèque hors du système ou
  Apple Event soumis à l'Automatisation en demanderaient un (le Quit de `terminate()`, non).
- **Tests sur la logique pure** : chaque décision testable a son fichier pur (`WindowTitle`,
  `ClientMemory`, `LayoutComputer`, `BounceDetector`, `FreezeStrikes`…). AX, Dock et AppKit se
  vérifient par un lancement réel (`sh run.sh --install --start`) et l'onglet Diagnostic.
  Préférences : `Preferences.forTesting(store: StockageEnMemoire())`, **jamais**
  `UserDefaults(suiteName:)` — un domaine persistant survit à `removePersistentDomain` (`cfprefsd`
  le réécrit) et chaque exécution sèmerait un plist dans `~/Library/Preferences`. Hors d'un bundle
  `.app` (les tests), `Preferences.shared` vit lui aussi en mémoire.

## Architecture

Point d'entrée `SynfusMain` (`App/App.swift`). Composants : singletons `@MainActor` (`.shared`),
la plupart `ObservableObject`. `applicationDidFinishLaunching` démarre, dans l'ordre :
`WindowManager` → `FreezeWatcher` → `HotKeyManager.rebind()` → `MenuBarController` →
`AttentionWatcher` → `ClickAdvanceWatcher` → `FloatingBarController` → `LecteurEcran` →
`CarteStore` → `ClassesStore` → `AideHuppermage` → `ViseePanel` → `QuetesStore.preparer()` → `DonneesDuJeu` → `PaletteModele` → `ZaapClipboard` → `MiseAJour` → `UsageStore` → `IconeAppliquee`.

`Sources/Synfus/` est rangé par domaine (SwiftPM compile les sous-dossiers sans déclaration). Un
nouveau fichier va dans le dossier de son domaine ; un fichier sans domaine en annonce un nouveau.

| Dossier | Contenu |
| --- | --- |
| `App/` | Point d'entrée et `--dump-*`, intégrité du bundle, démarrage automatique, `PressePapiers`, `DofusDB` (client de l'API), `ImagesDofusDB`, `Ressources` (bundle, dossier de l'utilisateur), `IconeAppliquee` (icône choisie posée sur le bundle), `DernierCalcul` (pur), `DonneesDuJeu` (données DofusDB gardées, jamais redemandées seules), `CachesDofusDB` (liste fermée de ce que « Vider les caches » efface) |
| `Accessibilite/` | `AccessibilityReader` (lecture AX, `DofusProcesses`), `--dump-windows`, `CrossSpaceTitles`, `FenetreAutreEspace` (fenêtre d'un client sur un espace non affiché, mise devant par `AXRaise`) |
| `Clients/` | `DofusClient`, `WindowTitle`, `ClientMemory`, `Equipes`, `Rotation` (purs) ; `WindowManager` (+`PremierPlan`, `+Effectif`, `+Focus`, `+Fermeture`), `ClientInventoryEngine`, `ClientTerminator`, `FreezeWatcher` |
| `Invitations/` | `/invite Nom` : `InvitationComposer` (pur), `InvitationClipboard` |
| `Carte/` | Tous les repères du jeu (zaaps, banques, ateliers, donjons…) et les sous-zones du Monde des Douze : `Lieu`, `CarteDuJeu` (pas `Carte` : le nom est celui de la carte de la trousse), `ReseauSousZones`, `ReperesCarte` (purs), `CarteDofusDB` (téléchargement, cache disque, `--exporter-carte` → `Resources/Carte.json`), `CarteStore` (lue et indexée hors main) |
| `Zaaps/` | `/zaap x,y ; /travel a,b` : `Zaap` (tiré de la carte), `CatalogueZaaps`, `ItineraireZaap` (purs : le zaap de la sous-zone visée — connue d'un PNJ ou d'un lieu, sinon celle de la case —, sauf s'il est d'une autre région et que celui des voisines, dans la région, épargne `ecartZaapDuJeu` cartes), `ZaapsSitues` (pur : zaaps actifs indexés par sous-zone et par carte), `Tournee` (pur : ordre le plus court de plusieurs cases), `ZaapClipboard` (raccourci, bouton, veille du presse-papiers) |
| `Palette/` | La palette (⌘:) : `RecherchePalette`, `CommandesJeu` (purs) — zaaps, lieux, `/` commandes, `%` variables, quêtes, PNJ, gestes, dernières copies, fautes de frappe tolérées ; `ScorePalette` (pur : tri « Auto »), `OngletsFiche` (pur : actions et onglets de la fiche d'un donjon, ←/→, ↵), `HomonymesPNJ` (pur : PNJ de même nom et même sous-zone réunis en une ligne), `ListePalette` (pur : la liste classée, doublons réunis — un donjon et ses boss en une ligne —, trois lignes par famille sur l'Accueil et la ligne « N de plus » ; capsule d'une entrée `FiltrePalette.famille` ; ⌘E/⌘D ont prise `EntreePalette.etiquetable` ; case du perso `RecherchePalette.estIci`), `PositionsPNJ` (pur : positions d'un PNJ en cartes, leur ordre, leur part de la largeur), `PositionsPNJVue`, `VidePalette` (pur : pourquoi la liste est vide), `OriginePalette` (pur : cause d'une position inconnue), `FrequentationPalette` (pur : habitudes, gardées sur le Mac, jamais envoyées) ; `PaletteModele`, `PalettePanel` (panneau key sans activer Synfus), `PaletteVue` |
| `Quetes/` | Quêtes et PNJ situés : `Quete` (pur : renvois, ressources, récompenses, suivantes), `QuetesDofusDB` (cache disque versionné relu au lancement, téléchargé s'il manque), `QuetesStore` (lu et indexé hors main), `QuetesEnVigueur` (pur : index et fiches gardées du jeu publié), `QuetePanel`/`QueteVue` (panneau transparent, jamais key, montré devant Dofus seulement), `MenuQuetes` (pur : la liste qui prend la place de la fiche, le menu « ⋯ », une quête qui en remplace une autre), `ListeQuetesVue`, `SuiviQuetes`, `SuiviObjectifs` (purs : suivi du jeu lu par OCR, objectifs à faire et faits), `RepliObjectifs` (pur : objectifs faits et à venir repliés dans la fiche), `HistoriqueSuivi` (pur : lectures par perso, quêtes sorties du suivi), `QuetesIci` (pur : quêtes qui commencent et PNJ sur la case du perso — liste du panneau), `LectureSuivi`, `DofusPourLesNoobs` (adresses candidates du guide) |
| `OuTrouver/` | Où trouver un monstre ou un objet : `OuTrouver` (pur : la case de chaque repaire — sous-zone par l'index inverse de la carte, donjon par son repère —, l'ordre des repaires et des lâcheurs), `OuTrouverDofusDB` (monstre, butins et recette à la demande, cache disque versionné), `OuTrouverStore`, `OuTrouverVue` (dépliée sous une ressource ou un objectif), `RecetteEpinglee` (pur), `RecettePanel` (la recette épinglée sur le jeu, jamais clé, une seule qui se remplace : un clic copie un ingrédient) |
| `Donjons/` | Fiche d'un donjon, la même cherchée par lui ou par un boss : `Donjon`, `Donjons`, `DetailDonjon`, `FicheCombat` (purs : niveau, PV, PA, PM, résistances au plus haut grade, aussi pour le panneau des boss), `DonjonsStore` (liste à la première palette, détail à l'ouverture), `FicheDonjonVue` (ses onglets ; `ActionsFicheDonjon`, les boutons de sa ligne : position, aide au combat de chaque boss, guide), `FicheCombatVue`, `ConseilsVue` |
| `MiseAJour/` | Mises à jour depuis les releases GitHub, sur le déroulé commun `SynseriaKit` ▸ `MiseAJour` (`SuiviDeMiseAJour`) : `ReleasesDeSynfus` (la part de Synfus : API publique, DMG de l'architecture, `SHA256SUMS.txt`, signature intacte, autorisations TCC effacées après la pose : les releases sont ad hoc), `MiseAJour` (vérification quotidienne, canal Stable/Bêta, proposition par alerte, Nouveautés), `APropos` (fenêtre « À propos de Synfus » : `GabaritAPropos` et la ligne de mise à jour commune), `MiseAJourVue` (la seule traduction de l'état vers `MiseAJourDesReglages`, pour Général et À propos) |
| `Usage/` | Statistiques d'utilisation, sur la télémétrie commune (`SynseriaKit.Telemetrie` : paquet public `Synseria/SynseriaKit`, épinglé `exact:` dans `Package.swift`) : `EvenementUsage` (pur : liste fermée des compteurs), `HistoriquePersos` (pur : persos connectés et joués par jour, `persos.json`, repris une fois de l'ancien `usage.json`), `UsageStore` (la source du registre commun : compte, `usage.json`, réglages, mesures `persos.*` ; envoi quotidien si `partagerStatistiques` et si `build.sh` a inscrit les clés `Synseria*`) |
| `AideClasses/` | Aides de classe en combat, posées sur le jeu : `CombinaisonsHuppermage` (pur : combinaisons élémentaires, règle d'affichage), `AideHuppermage` (tableau presque transparent devant un Huppermage en combat, à gauche par défaut, déplaçable ; fait lire son combat) |
| `Almanax/` | La vue « Almanax » de la palette (aujourd'hui et six jours) : `Almanax` (pur : jours de Paris, semaine, réponse de DofusDB, cache disque des jours), `NavigationAlmanax` (pur : flèches), `AlmanaxStore` (lu à l'entrée de la vue), `AlmanaxSemaineVue` |
| `Forgemagie/` | Assistant de forgemagie (lit, recommande, ne fusionne jamais) : `CatalogueFM` (pur : effets, poids par point, caractéristique et effet opposé de DofusDB, runes et leur rang, icônes), `ObjetFM` (pur : poids, plafonds de la ligne et de l'objet), `FusionFM` (pur : issue tirée de deux tables, lignes vues des deux côtés seulement), `TexteFM` (pur : historique et reliquat lus, icônes parasites), `AtelierFM` (pur : l'atelier retrouvé par l'en-tête de sa table, sans zone calibrée ; case de rune sous un clic), `SuiviFM` (pur : la séance d'un perso, lectures confirmées ou plausibles après un clic, issues comptées, lignes hors de la vue gardées), `ObjetConnu` (pur : l'objet reconnu par ses lignes et leurs bornes), `ObjetsConnusDofusDB` (ses candidats), `ObjetFMEpingle` (pur : objets épinglés et leurs cibles), `ProbabilitesFM` (pur : chances d'une rune, modèle DoFocus), `ConseilFM` (pur : runes conseillées par leur utilité, raisons), `DifficulteFM` (pur : difficulté simulée du jet voulu), `CatalogueFMDofusDB` (runes, effets et caractéristiques, cache disque), `ForgemagieModele` (une capture toutes les 50 ms, image inchangée sans OCR, table seule une fois trouvée ; cible de jet ; reconnaissance ; difficulté hors du fil principal ; rune conseillée entourée sur le jeu), `DiagnosticFM` (mesures de la lecture), `ForgemagiePanel` (panneau posé sur le jeu qui ne prend le clavier que pour une cible, barre, palette) |
| `Boss/` | Aide aux boss : `Boss` (pur : Kimbo, Toxoliath, Ilyzaelle, Tal Kasha, `SessionBoss`), `Harebourg`, `SuiviConfusion` (purs : confusion du Comte, vie et canal combat lus), `ToursCombat` (pur : tour du combat), `AideBoss`, `ViseeHarebourg` (pur : pivot marqué, case d'arrivée, raison d'inactivité), `SuiviPivot` (pur : la case cernée du perso devient le pivot, s'oublie quand il bouge), `ViseePanel` (calque qui laisse passer les clics, sur le contenu du jeu), `BossPanel` (panneau jamais key, montré devant Dofus), `BossVue` (+ `HarebourgVue`, `VuesBoss`, `SectionBoss` : section qui défile sous un plafond, tour à côté de sa consigne) |
| `Chasse/` | Chasse au trésor : `IndicesChasse`, `EtapeChasse` (purs), `ChasseDofusDB` (indices et rayons `x,y,direction` en cache disque, étape à la demande), `Chasses` (une instance de `ChasseModele` par perso, celle du perso devant est montrée), `ChassePanel` (panneau key sans activer Synfus), `ChasseVue` |
| `Attention/` | Rebond du Dock : `BounceDetector`, `DockPairing` (purs), `DockInspector`, `DockGeometryReader`, `AttentionWatcher`, `AttentionProbe` |
| `Raccourcis/` | Raccourcis Carbon, enregistreur, conflits, enchaînement au clic |
| `Rangement/` | `LayoutComputer` (pur), `AgencementPrincipal` (pur : le grand suit la bascule de Synfus), `WindowArranger` |
| `Apercus/` | Captures ScreenCaptureKit, panneau d'aperçu |
| `Lecture/` | OCR position, combat, suivis de chasse et de quêtes, vie et tchat : `ZoneEcran`, `PositionCarte`, `LectureCombat`, `LumaBitmap`, `Ressemblance`, `GrilleIso`, `PlateauCombat` (pur : grille du combat et case du perso actif retrouvées sur une capture), `PorteeSort` (pur : portée du sort préparé, cases bleuies par rapport au plateau sans sort), `DetectionZones`, `DetectionFleche` (purs : flèche de chasse par gabarits, en repli de l'OCR), `LecteurEcran` (+ `GenreLecture`, `DiagnosticLecture`, `MoteurOCR`), `CapturesCalibrage`, `AutoCalibrage` (zones retrouvées sur une capture) |
| `Preferences/` | `Preferences`, protocole `PreferencesStore`, `ConversionDuTheme` (les réglages d'avant le thème continu, relus une fois par `Jetons.Nuancier.migrer` : coloris ou Personnalisé, nuance, fond ; plus anciens, préréglage → coloris, `teinte:N` = angle OKLCH, Clair/Sombre → Jour/Pénombre) |
| `Classes/` | `DofusClass` (table intégrée, `Catalogue`, purs), `ClassesDofusDB` (liste `breeds`, cache disque, fusion), `ClassesStore` (emblèmes DofusDB ou icône de l'utilisateur) |
| `Marque/` | L'Œuf ajouré : `SynfusMark` (CoreGraphics pur, icône et glyphe), `Couvee` (l'autre motif), `IconeApp` (pur : motif × fond), `SynfusGlyph` (barre de menus, qui garde l'Œuf) |
| `Localisation/` | `L()`, choix de langue ; tables dans `Resources/Localisation/` |
| `Interface/` | `JetonsPropres` (engendré par Synseria-Design), `ThemeCourant` (le `Jetons.Theme` des préférences — teinte, fond, clarté —, seul code de couleur hors de Jetons ; `racineSynfus()` pose les couleurs de la trousse), `MenuBarController`, `ConfirmationFermeture` (et `ConfirmationHorsVue`), `Composants` (états, surface flottante, retour de copie), `CalqueSurJeu` (calque qui dessine sur le contenu du jeu, sans prendre de clic), `ImagesCarte` (vignette de carte, vue agrandie au survol, pictogramme d'un lieu) ; `Barre/` (barre flottante) ; `Reglages/` (la fenêtre commune `CadreDesReglages` : les onglets de Synfus, puis Général `ReglagesGeneraux` et Thème, communs ; un onglet de Synfus = une liste de sections à gauche et la section choisie seule à droite, `PageASections` + `SectionReglages` (table des sections, « Avancé » en dernier ; `OngletReglages` retient la section de chaque onglet, `show(section:)` y mène), chaque page une `PageReglages` de `Bloc` ; les réglages d'une aide à panneau vivent dans le « ⋯ » de son en-tête, jamais dans la fenêtre) |

## Skills de domaine

| Skill | Charger avant de toucher |
| --- | --- |
| `inventaire-clients` | découverte des persos, inventaire AX, dormants, ordre et slots, équipes (modèle), invitations |
| `attention-dock` | détection du rebond, appariement Dock ↔ persos |
| `raccourcis` | raccourcis globaux, défauts, enregistreur, fn-clic, signal de bascule, rotation |
| `lecture-ocr` | lecture de la position et du combat |
| `aide-boss` | aide aux boss (Comte Harebourg), lecture de la vie et du canal combat |
| `fermeture-gel` | fermeture des clients, abattage des gelés |
| `interface-barre` | barre flottante, réglages, menu, aperçus, rangement des fenêtres ; ses exceptions à la grille UI (skill global `grille-ui`) |
| `localisation` | tout libellé visible, tables JSON |
| `preferences` | ajouter ou changer un réglage, un défaut |
| `mise-a-jour` | mise à jour depuis GitHub, assets d'une release, rafraîchissement des données DofusDB |
| `forgemagie` | assistant de forgemagie : poids, runes, puits, issue d'une fusion, texte de l'atelier |
| `marque-assets` | classes et leurs emblèmes, visuels du jeu, marque et icône de l'app |
