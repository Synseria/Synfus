---
name: forgemagie
description: Assistant de forgemagie — poids des effets et des runes (DofusDB), atelier de Dofus 3 retrouvé dans l'OCR par l'en-tête de sa table, issue d'une fusion tirée de deux lectures, séance, panneau. Charger avant de toucher Forgemagie/ ou docs/plans/forgemagie.md.
user-invocable: false
---

# Forgemagie

Synfus lit l'atelier et l'affiche ; il ne pose ni ne fusionne jamais une rune (CGU). Plan et lots :
`docs/plans/forgemagie.md` ; sources et degré de confiance : `docs/plans/forgemagie-recherche.md`.

## Invariants

- `forgemagieActive` est éteint par défaut. Seule son activation dans En jeu ▸ Sur le jeu ▸
  Fonctionnalités expérimentales donne accès au panneau (barre, menu et palette). Le désactiver
  ferme le panneau et arrête la lecture sans perdre les objets épinglés.

- **Poids** : `effectPowerRate` de DofusDB (`GET /effects`) est le poids par point, seule source
  (`CatalogueFM`, arrondi au millième : le flottant simple ferait dépasser 505 Vitalité du plafond).
  Poids d'une rune = puissance × poids par point ; son rang (simple, Pa, Ra) suit l'ordre des
  puissances de son effet (`GET /items?typeId=78`). Chasse et signature hors catalogue.
  Téléchargé et gardé par `CatalogueFMDofusDB` (`Forgemagie.json`, gardé sans limite de temps).
- **Effet en %** (`5% Résistance Terre`) et fixe (`5 Résistances Terre`) : deux effets. Un nom à
  égale distance de deux effets ne lit rien. Une ligne non reconnue reste montrée (`inconnues`).
- **Malus** : une ligne en malus garde l'effet positif, à valeur négative.
- **Exo** : ni min ni max lus (« - »). Un min sans max est une case mal lue, pas une exo.
- **Issue** (`FusionFM.constater`) : de la différence de deux tables, jamais de la couleur ; la rune
  posée ne se lit pas. La table **défile** : seules comptent les lignes vues des deux côtés. Une ligne
  apparue n'est une exo gagnée que si aucune n'a disparu, qu'elle n'a ni min ni max et que sa valeur
  est la puissance d'une rune (sinon : une ligne revenue dans la vue). Deux lignes qui montent : pas
  une fusion ; un gain qui n'est la puissance d'aucune rune de l'effet (plusieurs runes entre deux
  lectures, « Fusionner tout ») non plus. Gain sans perte → critique, sauf reliquat en baisse (le puits a payé) ; gain et perte →
  neutre ; perte seule → échec ; rien → pas de fusion.
- **Séance** (`SuiviFM`, une par perso, oubliée à la fermeture du panneau) : une lecture ne compte que
  **confirmée** par la suivante, identique (animation du jeu, chiffre mal lu) — une image inchangée,
  sans OCR, rejoue la dernière lecture et la confirme — ou **sûre d'emblée** quand elle est l'issue
  plausible du clic en attente (`AttenteClic.plausible` : rien de changé, ou une fusion lisible sur
  le même objet, le gain sur la rune cliquée seulement) ; les jets max lus restent connus (une case mal
  lue n'en fait pas une exo). Un autre objet ou un autre perso oublie la cible réglée.
- **Chances** (`ProbabilitesFM`, pur) : modèle **DoFocus** (ajusté sur 225 896 clics, constantes du
  simulateur public ; `docs/plans/forgemagie-astuces.md` §2.1), seule source des probabilités.
  d = 5 + 4 × poids de la rune × max(0, valeur ÷ puissance − 14) + 60 × q¹² (q : part du max des
  **autres** lignes, pondérée ; 1 avec une exo PA ou PM) ; over : + 65 + 4 × points d'over × poids
  (remplace le palier) ; sinon + 45 au-delà de 80 % entre min et max (aucun sur une ligne fixe) ;
  niveau < 170 : − 20 × (1,1 − q), < 100 : − 15 de plus. Critique = max(2, (100 − d) ÷ 2) % ; neutre
  par la courbe du §2.1 ; exo lourde (PA, PM, PO) 1,5 % critique seul ; exo légère selon son poids.
  Les tests (`ProbabilitesFMTests`) recalculent la table d'exemples du §2.2.
- **Conseil** (`ConseilFM`, pur) : chaque rune d'une ligne sous sa cible (jet max par défaut, la cible
  voulue, ou une exo voulue sur un effet absent) vaut son **utilité** = passe × points utiles × poids
  − 0,5 × (neutre + échec) × perte nette − 0,2 × points au-delà de la cible × poids ; perte = poids de
  la rune (la moitié sur un malus), payée par le reliquat si aucun over ni exo n'est exposé (ils
  partent avant lui). Groupes : malus, ordinaires, puis overs et exos tant qu'une ligne ordinaire
  reste à faire. Une rune qui passerait un plafond n'est pas proposée. Utilité négative : `perteNette`
  (le jet se dégrade en moyenne, s'arrêter ou créer du reliquat). Le panneau montre la chance de
  critique ; raisons et chances en infobulle (`infobulleSurvol`).
- **Difficulté** (`DifficulteFM`, pur) : 120 essais simulés qui suivent le conseil (pertes : overs et
  exos des autres lignes, reliquat, puis une ligne tirée selon min(1, poids rune ÷ poids ligne)),
  graine fixe (l'affichage ne tremble pas) ; médiane → % (60 runes = 50 %) ; 600 runes au plus par
  essai, et 20 essais sans fin suffisent à conclure ; une cible au-delà d'un plafond est impossible
  d'emblée. Calculée hors du fil principal quand l'objet lu ou les cibles changent (~5 à 130 ms en
  Release). Un jet parfait sur un objet presque parfait ne finit pas : c'est le modèle, pas un défaut.
- **Puits** : le jeu l'**affiche** (« reliquat : 0.1 ») ; l'historique ne dit que « + reliquat » /
  « - reliquat ». L'ordre des pertes n'est pas publié : il se constate.
- **Plafonds** (`ObjetFM.depasseraitPlafond`, `ProbabilitesFM.plafondLigne`) : la valeur d'une ligne
  ≤ max(jet max, 101 ÷ poids par point) (une exo : 0 de jet max) ; la somme des overs et exos de
  l'objet ≤ 101 de poids (DoFocus applique les deux ; Fashionista ne parle que de la ligne).
- **Objet reconnu** (`ObjetConnu`, pur ; `ObjetsConnusDofusDB`) : l'atelier ne montre pas le nom de
  l'objet ; il se reconnaît à ses lignes lues avec min **et** max (`AtelierFM.mins`), parmi les objets
  de DofusDB qui portent ses trois lignes positives les plus lourdes (`$and` de `$elemMatch` sur
  `characteristic`, `from`, `to` — `effectId` ne s'y filtre pas). Un malus d'objet s'écrit par l'effet
  opposé (`oppositeId`). Une ligne mal lue tolérée sur trois ; deux candidats aussi bons : aucun.
  Reconnu : les bornes de l'objet remplacent celles lues, les lignes sorties de la vue gardent leur
  dernière valeur, celles jamais lues se montrent « ? ». Contredit (toutes les lignes sur une ou
  deux, deux au moins au-delà) : un autre objet.
- **Séance** (`SuiviFM`) : un autre objet (aucune ligne commune, un jet max qui change, ou l'objet
  reconnu contredit) repart de zéro ; « Nouvel objet » (bandeau) aussi.
- **Épingles** (`ObjetFMEpingle`, préférence `objetsFM`) : l'objet reconnu et ses cibles ; reposé sur
  l'atelier, il les reprend. La liste (bandeau) remplace la séance.
- **Panneau** (`PanneauForgemagie`) : ne prend le clavier que pour un champ de cible (`ChampNombre`,
  bornes 0…plafond, pas = la plus petite rune, flèches et molette, valeur prise en fin de saisie :
  une frappe ne relance pas la simulation) ; Entrée ou Échap le retire et le repose sans clé, pour
  que le jeu reprenne le clavier (à vérifier en jeu). Une cible sur une ligne pas encore lue n'est ni
  conseillée ni une exo (`ciblesLues`). Après un clic, lecture et atelier d'avant se comparent
  complétés (`SuiviFM.completer`) : une table défilée ne ferait pas tomber « Lecture… ».
  Hauteurs fixes au-dessus des lignes (trois rangées de conseil, pleines ou vides) : une cible
  changée ne fait pas sauter la ligne qu'on règle. Icônes des caractéristiques : `CatalogueFM.icone`
  (`dofusdb.fr/icons/characteristics`, caches de l'utilisateur).

## Lecture de l'atelier — `AtelierFM` (pur), `ForgemagieModele`

- Pas de zone calibrée ni de genre : la première lecture fait l'OCR du contenu entier
  (`LecteurEcran.imageDevant` puis `textes`), l'atelier se retrouve par l'en-tête « Min / Max / Effets /
  Carac. » (le premier complet : une infobulle peut porter « Effets » ; « Max » se lit parfois en
  lettres cyrilliques : c'est la case entre Min et les effets), et les suivantes se bornent à sa
  table et son reliquat élargis (`cadreTable`, stocks compris, sans l'historique : l'OCR y coûte
  moins). Une capture toutes les 50 ms, panneau ouvert et Dofus devant ; 3 s atelier absent ; une
  image identique à la précédente ne repasse pas par l'OCR ; sans clic en attente, deux OCR d'images
  qui bougent (survol, défilement) à 120 ms d'écart au moins. Mesuré sur captures : OCR de
  l'atelier entier ~80 ms à 1 700 px de large, ~50 ms à 850 ; la colonne des effets seule ~25 ms.
  En jeu : Diagnostic ▸ Forgemagie (`DiagnosticFM` : captures par seconde, capture, OCR, clic → image
  changée, clic → conseil).
- L'historique est sur cinq pas et demi de colonne (pas Min–Max) à gauche de « Min » : il se lit à la
  première lecture (contenu entier), pas dans la table seule ; le suivi de quêtes n'y entre pas. Il n'est pas encore recoupé avec la table.
- L'OCR rend les cases **une à une et dans le désordre** : rangées par position. Colonne des effets
  entre « Max » et « Modif. » (l'infobulle d'une rune, à droite, n'y entre pas) ; min et max à
  mi-pas de leur en-tête. Historique : à gauche de « Min », sous « FUSIONNER », au-dessus de
  « VIDER L'HISTORIQUE » (le suivi de quêtes, plus à gauche, n'y entre pas).
- L'icône d'une ligne se lit en caractères parasites (« 3 46 Sagesse », « - 7% Critique »,
  « 9 190 Pods ») : le nombre retenu est le dernier avant le nom, son signe seulement s'il y est collé.
- Stocks de runes (Pa, Ra) trop mal lus (« 55.0 », « 870 ») : leur nombre n'est pas lu, leur place
  si (`AtelierFM.runes`) : colonnes simple, Pa, Ra au milieu des stocks lus, sinon à un cinquième de
  pas à droite des en-têtes Pa et Ra ; rangée de chaque effet. Le calque (`CalqueForgemagie`, sur
  `CalqueSurJeu`) y entoure la case de la meilleure rune.
- **Après un clic** du joueur dans le cadre de l'atelier (observé par un moniteur global passif,
  jamais émis) : relecture aussitôt, la case de rune sous le clic retenue
  (`EmplacementsRunes.rune(sous:)`), jusqu'à une lecture sûre (`SuiviFM.AttenteClic` : sûre et
  différente d'avant le clic, ou la même 0,6 s après lui, ou 2 s passées) ; pendant ce temps,
  « Lecture… », conseils voilés et calque retiré.
  Le conseil n'a qu'une source : `ForgemagieModele.propositions`.
- Fixtures : `FixturesAtelierFM` (textes et cadres de quatre captures, sans image ni tchat).
