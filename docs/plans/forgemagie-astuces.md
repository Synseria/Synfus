# Forgemagie : astuces, probabilités, difficulté, plafonds (complément)

Recherche du 28/11/2026, en complément de `docs/plans/forgemagie-recherche.md` (la base). Version en ligne : 3.7. La 3.8 (Dracorunes) est annoncée pour début décembre 2026.

## Légende

Mêmes étiquettes que la base, plus une :

- **[OFF]** : officiel (devblog, notes de version).
- **[COM+]** : consensus, plusieurs sources indépendantes.
- **[COM-]** : une seule source communautaire, ou sources en désaccord.
- **[HIST]** : ancien (Dofus 1.27 à 2.x), jamais remesuré.
- **[SUP]** : inférence de ma part.
- **[DOF]** : modèle **DoFocus**. Une seule source, mais massive : formule ajustée sur 225 896 clics de FM relevés dans 112 vidéos de streamers (vidéo du 31/10/2026). Les constantes ont été lues dans le JavaScript public du simulateur [dofocus.fr/forgemagie](https://dofocus.fr/forgemagie/), le 28/11/2026.
  - C'est un **modèle ajusté**, pas le code du jeu.
  - Huz (Huzounet) et deux outils OCR le relaient. Cela ne fait **pas** un consensus : tous reprennent la même source.
  - Il est **compatible** avec deux mesures plus anciennes (§2.3) : le devblog 1.27 et le chiffre de 15 % de repassage du forum JOL. Ce n'est pas une preuve d'indépendance, car l'auteur pouvait connaître le devblog.

---

## 0. Ce qui change l'algorithme (10 règles de décision)

1. **Probabilités : partir de la formule DoFocus, puis apprendre.** [DOF]
   - Formules : difficulté `d` (détail au §2.1), **SC = max(2 %, (100 − d) / 2)**, SN par la courbe du §2.1, EC = le reste.
   - Le comptage bayésien de la base (§5.3) sert à **corriger** cet a priori case par case, au lieu de partir de zéro.
2. **Reliquat : le lire, ne pas le reconstruire.** [COM+]
   - Dofus 3 l'affiche (texte reliquat : X). Le delta du reliquat entre deux lectures, ajouté au delta des lignes, devrait donner l'issue (à confirmer sur captures réelles) :
     - SC : la ligne visée monte, le reliquat ne bouge pas ;
     - SN : la ligne visée monte, et le reliquat baisse ou d'autres lignes baissent ;
     - EC : la ligne visée ne monte pas, et il y a une perte.
   - L'échec sans perte sur un objet mono-ligne (par exemple un Gelano) est un cas normal, pas une erreur de lecture. [COM-]
   - DoFocus borne le reliquat à **100**. [DOF, une source] Ne jamais recommander d'en stocker au-delà de 100.
3. **Rang de rune : la règle du ×14.** [DOF]
   - La difficulté prend **4 × poids/point × (valeur actuelle − 14 × puissance de la rune)** dès que la ligne dépasse 14 fois la puissance de la rune.
   - Règle : prendre le plus petit rang tel que valeur ≤ 14 × puissance, puis passer au rang supérieur, sauf s'il dépasse la cible.
   - Pour une stat à rang unique (Do, Cri, So, % rés, Invo, PA/PM/PO), cette pénalité devient **inévitable** au-delà de 14 points.
   - Le ×20 des guides est trop tardif.
4. **Une grosse rune va plus vite, mais elle frappe les lignes lourdes.** [DOF] et [COM-]
   - À position égale, le SC ne dépend du poids de la rune que par le terme ×14. Mais le palier et l'over se mesurent **après** la rune : une grosse rune qui franchit 80 % ou le max paie ce terme.
   - Règle [SUP] : atterrir sous 80 % tant que c'est possible ; franchir le palier en un seul grand pas ; ne jamais dépasser le max sans viser l'over. Hors de ces franchissements, le gain espéré par clic est proportionnel à la puissance.
   - Mais une perte (SN ou EC) vaut le poids de la rune, et la ligne frappée est tirée avec une chance proportionnelle à min(1, poids de la rune ÷ poids/point de la ligne).
   - Règle : une rune légère près d'une ligne lourde à garder (un PA naturel saute sur 0,5 % des SN/EC avec une rune de poids 1, contre 4 % avec une rune de poids 20, chiffre de la vidéo rapporté par BenHard1). Une rune lourde quand les lignes exposées sont sacrifiables, ou quand on **veut** faire sauter la ligne lourde pour créer du reliquat.
5. **Le palier des 80 % : deux mondes.** [DOF] et [HIST], recoupés
   - La position se mesure **entre le min et le max** naturels, après la rune.
   - Sous 80 % : SC 47,5 %, SN 50 %, EC 2,5 % (niveau ≥ 170, objet moyen).
   - À partir de 80 % : SC 25 %, SN 50 %, EC 25 %.
   - Règle : faire d'abord tous les clics qui restent sous 80 %, et garder la fin de chaque ligne pour la fin.
6. **La qualité de l'objet ne pèse qu'à la toute fin, et les concessions aident tout le reste.** [DOF]
   - Terme de qualité : **+60 × q¹²**, où q est la part du max atteinte par les **autres** lignes, pondérée par leur poids.
   - Il vaut environ 4 à q = 0,8, 17 à 0,9, 32 à 0,95 et 60 à 1.
   - Règle : laisser basses les lignes sans intérêt fait baisser q, ce qui rend toutes les autres runes plus faciles. Le dernier 5 % de l'objet est le plus cher : le signaler.
7. **Over : petit, payé par le reliquat, et en dernier.** [DOF]
   - Le terme d'over remplace le palier : **+65 + 4 × poids d'over total après la rune**.
   - Sur un objet de niveau 200 à q = 0,9 : SC ≈ 4,6 % pour 1 de poids d'over, puis 2 % (le plancher) dès environ 3 de poids.
   - En over, le SN suit **max(5 %, 40 % − 0,375 × (d − 100))**. Il reste vers 40 % pour un petit over et tombe à 5 % vers 27 de poids d'over.
   - Un over progresse donc surtout **en SN, payé par le reliquat**. Au-delà d'environ 25 à 30 de poids d'over sur une ligne, il devient très coûteux.
8. **Ordre des pertes : les overs et exos partent avant le reliquat.** [DOF], qui rejoint Tofus (base §1.4)
   - Ordre de chaque perte :
     1. les **autres** lignes over et exo, chacune touchée avec la probabilité min(1, 0,75 × (poids de la rune ÷ poids/point de la ligne)^0,85) ;
     2. le reliquat ;
     3. sur un EC seulement, la ligne visée elle-même si elle est en over (facteur 1/3) ;
     4. les autres lignes ;
     5. l'excédent de perte devient du reliquat.
   - Conséquence : un over sur une stat légère (Vitalité, Initiative, Pods) est **touché presque à coup sûr** par n'importe quelle rune, **même avec du reliquat**.
   - Règle : poser les overs et exos après toutes les autres lignes, et ne plus cliquer d'autre ligne ensuite.
9. **Exo lourde (PA/PM/PO) : en dernier absolu, à environ 1-1,5 %.**
   - Taux : 1,5 % de SC, 0 % de SN pour DoFocus [DOF]. La communauté dit 1 % [COM+], et un relevé JOL compte 11 réussites sur 954 essais, soit 1,15 % [COM-].
   - **Une exo PA ou PM posée fait compter le reste de l'objet comme parfait** (q = 1, soit +60 de difficulté) [DOF]. Toute FM ultérieure devient quasi impossible : sur une ligne au-delà de 80 %, SC 2 %.
   - Avant de la tenter, le reliquat doit couvrir le poids de la rune (100, 90 ou 51). Avec un reliquat borné à 100, **un seul échec PA le vide**.
   - Les **exos légères** suivent une autre courbe (§4.1). Elles passent surtout en SN, et à partir d'environ 25 de poids elles tombent à 1 % de SC seul.
10. **Plafonds et verrous : à bloquer, pas à conseiller.**
    - Par ligne : la **valeur totale** de la ligne ≤ max(max naturel, ⌊101 / poids par point⌋) [DOF]. Une ligne à 400 Vi de max ne gagne donc que +105 d'over ; une ligne dont le max naturel dépasse déjà la borne n'a aucun over. Les guides parlent de 101 de poids par ligne sans préciser s'ils comptent la valeur ou le dépassement. [COM+] sur le principe.
    - **Par objet : la somme des dépassements (over) et des exos, en poids, ≤ 101** [DOF] et Tofus [COM-]. C'est une autre mesure que le plafond de ligne. Fashionista parle d'un plafond par ligne seulement. DoFocus applique **les deux**.
      - Exo PA (100) : il ne reste qu'1 de poids d'over sur tout l'objet.
      - Exo PM (90) : il en reste 11.
    - Par personnage : une seule exo PA, une PM et une PO comptent. [OFF, 2011]
    - Transcendance et Dracorune passent à 100 % mais **verrouillent** l'objet : toujours en tout dernier.
    - Niveau de l'objet : sous 170, la difficulté baisse de **20 × (1,1 − q)**, et de 15 de plus sous 100 [DOF]. Les objets bas niveau sont nettement plus faciles.

---

## Ce que cette recherche rend caduc dans la base

- **Base §0.1 (aucune formule publique)** : périmé. Il existe une formule empirique publique et détaillée [DOF] (§2). Elle devient l'**a priori**, et le comptage des issues observées sert à la corriger.
- **Base §0.3 (puits jamais affiché)** : périmé pour Dofus 3. Sous Unity, l'interface affiche **le reliquat (texte reliquat : X) en haut de la fenêtre de FM**. Sources indépendantes : le guide [Sigilos](https://beta.sigilos.fr/guides/poids-runes-forgemagie-dofus) (29/10/2026), le guide [Huzounet](https://huzounet.fr/guides/forgemagie) (30/09/2026), et deux outils OCR qui le lisent ([BenHard1/forgemagie-dofus](https://github.com/BenHard1/forgemagie-dofus) et [Assistant Forge](https://bworkshop.app/apps/assistant-forge/)). **[COM+]** Aucune note de version officielle trouvée, donc date d'apparition inconnue.
- **Base §0.4 (interface Unity non décrite)** : partiellement périmé (§6).
  - Colonnes Min, Max, Effets, Modif. (variation), puis les cases Rune, Pa et Ra **alignées en face de chaque ligne**.
  - Le texte du reliquat est en haut de la fenêtre.
  - Sources : le calibrage de BenHard1 (dont l'auteur dit l'overlay non testé en jeu) et la réplique de DoFocus. **[COM-]** pour la disposition : garder le prérequis de la base, une capture réelle avant tout calibrage.
- **Base §4, Dracorunes** : corrigé par le devblog (§5). **[OFF]**, lu par extraits de recherche (403 en direct).
  - Elles s'obtiennent par **fragments** en butin de fin de combat, fusionnés au concasseur. Quels combats les donnent n'a pas été lu (la base parlait du Titan Zuhul).
  - Elles sont **utilisables sur un objet over, exo ou transcendé**.
  - Elles **verrouillent** l'objet.

---

## 1. Astuces et stratégies des forgemages

### 1.1 Ordre de passage

- **Remonter les malus en premier** : une rune sur une ligne négative ne coûte que la moitié de son poids. [DOF] (règle 1 de la vidéo), Gamosaurus dans la base. **[COM+]**
- **Monter les lignes jusqu'à 80 % d'abord**, en parallèle, puis finir. DoFocus mesure deux régimes (sous et au-dessus de 80 %), ce que disait déjà le devblog 1.27 (difficulté constante sous 80 %). **[DOF] + [HIST]**, recoupés.
- **Lignes lourdes et précieuses avant les légères, over ensuite, exo en dernier** : consensus déjà dans la base. **[COM+]**
- **Une stat à la fois** : grosses runes tant que la ligne est basse, petites pour finir près du max ([Fashionista](https://dofusfashionista.gg/fr/forgemagie/)). **[COM+]**
- **Monter tout progressivement plutôt qu'une ligne à 100 %** ([Huzounet](https://huzounet.fr/guides/forgemagie)). **[COM-]** C'est cohérent avec le terme de qualité q¹², qui exclut la ligne en cours mais pèse sur elle quand les autres sont parfaites.

### 1.2 Simple, Pa ou Ra

- Le ×20 classique (Tofus, Fashionista, Gamosaurus) est remplacé par le **×14** [DOF]. La pénalité par point au-delà vaut 4 × le poids par point de la stat.
  - Exemple : une Rune Fo sur une ligne à 20 Force donne +24 de difficulté ; la Pa Fo n'a aucune pénalité.
- 1.27 : une Ra passe mieux que 2 Pa, et une Pa mieux que 3 simples ([Ponza Divizion](https://ponzadivizion.wordpress.com/aide-forgemagie/), qui cite le devblog de 2009). **[HIST]** C'est cohérent avec un SC indépendant du poids de la rune.
- **Ne pas dépasser la cible** : le mode optimisé d'[Assistant Forge](https://bworkshop.app/apps/assistant-forge/) propose la plus grosse rune qui reste sous l'objectif. **[COM-]**

### 1.3 Puits (reliquat) : comment le créer

Trois profils d'objet, décrits par [Huzounet](https://huzounet.fr/guides/forgemagie) et [Sigilos](https://beta.sigilos.fr/guides/poids-runes-forgemagie-dofus). **[COM+]**

- **Objet à puits naturel** (PA, PM ou PO natif).
  - Déroulé : faire sauter la grosse ligne, monter les jets et l'over avec le reliquat obtenu, puis remettre la stat lourde (elle ne passe qu'en SC).
  - Exemple : faire sauter le PA d'un masque Koutoulou pour faire un over Vitalité.
- **Objet à concessions** (aucune stat lourde) : sacrifier une ligne secondaire inutile. C'est le plus rapide.
- **Objet à brisage** (lourd, sans grosse stat) : tenter une exo PA à environ 1 %, puis la faire sauter pour un puits artificiel d'environ 100.

Deux points de méthode :

- **Taille de la rune qui fait sauter la ligne** : arbitrage entre deux approches.
  - Sigilos compte le reliquat comme le poids de la ligne moins celui de la rune (PA avec une Rune Ine : 100 − 1 = 99). Il pousse donc vers une petite rune.
  - DoFocus montre qu'une petite rune **touche rarement** la ligne lourde (0,5 % contre 4 %).
  - Synthèse [SUP] : grosse rune sur une ligne qu'on veut monter de toute façon. Le reliquat net est un peu plus faible, mais le PA saute en beaucoup moins de clics.
- **Lissage** : un échec volontaire avec une rune Pod (2,5 de poids) retire environ 13 Vitalité d'over. Il sert à repasser sous le seuil d'une transcendance (exemple : 213 sur 200 qui redescend à 200). Sources : Huzounet et Sigilos. **[COM-]**, non vérifié par Sigilos lui-même.

### 1.4 Over

- **Choisir la ligne d'over la plus lourde en points** (par exemple Vitalité), pour qu'elle serve aussi de réserve quand elle redescend. Source : guide Sirius, serveur privé, à ne pas transposer tel quel. **[COM-]**
- **Petits pas** : la difficulté monte de 4 par point de poids d'over **total** [DOF]. Au-delà d'environ 3 de poids sur un objet presque parfait, on ne compte plus sur le SC mais sur le SN, payé par le reliquat (règle 7).
- 1.27 et 1.29 (Rétro, [vTrance](https://vtrance.boards.net/thread/107/hallaws-magus-guide-nerds-calculating)) : échec quasi certain si la ligne dépasse 1,6 × son max, ou si l'objet dépasse 1,2 × son poids max. **[HIST]**, Rétro, sans équivalent mesuré en Dofus 3.

### 1.5 Exo PA, PM, PO

- **Quand** : jet voulu fini, overs posés, reliquat ≥ poids de la rune. **[COM+]**
- **Combien d'essais** : relevés de joueurs sur JOL, de 2 à 281 runes par réussite. Un joueur totalise 11 exos en 954 essais ([JOL, « EXO PA/PM, dossier stats »](https://forums.jeuxonline.info/sujet/1180900/exo-pa-pm-dossier-stats)). **[COM-]**, ancien.
- **Exo Invocation** : environ 2 % selon des joueurs ([JOL](https://forums.jeuxonline.info/sujet/1410162/taux-de-passage-de-pa-pm-po-par-rapport-a-invo-do-sort)). **[COM-]** DoFocus la classe parmi les exos de plus de 25 de poids : 1 % de SC.
- **Casser une exo mal tombée** : si l'exo passe mais que le jet est mauvais, une grosse rune la fait sauter, ce qui rend environ 90 de reliquat. Source : guide Sirius, serveur privé. **[COM-]**
- **Ne plus forgemager après une exo PA ou PM** : l'objet compte comme parfait [DOF]. La vidéo conseille de la poser en dernier, ou de la faire sauter vite si on veut retravailler l'objet.

### 1.6 Quand s'arrêter

- Un objet qui chute beaucoup se remonte souvent. Il n'est pas perdu. ([Ponza](https://ponzadivizion.wordpress.com/aide-forgemagie/), 1.27) **[HIST]**
- **Les essais sont indépendants** : l'idée qu'un échec facile prépare une réussite difficile, ou qu'un objet neuf passe mieux, est un mythe ([Ponza](https://ponzadivizion.wordpress.com/aide-forgemagie/), [forums JOL et Ankama](https://dofus.com/fr/forum/1069-dofus/2353788-forgemagie-proposition-explication-taux-echec-anormal-lors-repassage-pa-pm)). **[COM+]** Les séries d'échecs jugées anormales s'expliquent par l'état de l'objet (lourd, presque parfait, exo PA), et pas par une mémoire de l'algorithme. [SUP], appuyé par [DOF]
- **Critère de progression nette** [SUP], tiré de [DOF] :
  - Sans reliquat, le poids de l'objet varie en moyenne de **poids de la rune × (SC − EC)** par clic : un SN déplace du poids, un EC en retire.
  - Quand SC ≤ EC (au-delà de 80 % avec q élevé, ou en over), **l'objet se dégrade en moyenne**. Continuer n'a de sens que si le reliquat paie les SN/EC, ou si les lignes qui baissent sont sacrifiables.
  - Règle : signaler une progression nette négative et proposer d'arrêter, ou de recréer du reliquat.

---

## 2. Probabilités

### 2.1 Formule DoFocus (lue dans le simulateur) [DOF]

**Difficulté d'une rune sur une ligne existante**, de niveau ≥ 170 :

- **Base** : 5.
- **Terme ×14** : + 4 × poids de la rune × max(0, valeur actuelle ÷ puissance − 14). C'est la même chose que 4 × poids/point × (valeur − 14 × puissance).
- **Qualité** : + 60 × q¹². q = Σ poids/point × min(valeur, max) ÷ Σ poids/point × max, sur les **autres** lignes positives. Avec une exo **PA ou PM** sur l'objet, q = 1 (pas avec une exo PO).
- **Over** (valeur après la rune > max) : + 65 + 4 × (valeur après − max) × poids/point. Ce terme **remplace** le palier.
- **Sinon, palier** : + 45 si la position (valeur après − min) ÷ (max − min) ≥ 0,8. Pas de palier pour une ligne fixe (min = max : repassage).
- **Bonus de niveau**, à retrancher : 20 × max(0, 1,1 − q) si le niveau de l'objet est < 170, plus 15 s'il est < 100.

**Issues** :

- **SC** = max(2, (100 − d) ÷ 2) %.
- **SN** :
  - hors over : min(50, 100 − SC) % si d ≤ 100, sinon 50 − 0,375 × (d − 100) ;
  - en over : max(5, 40 − 0,375 × (d − 100)) ;
  - dans tous les cas, borné entre 0 et 100 − SC.
- **EC** = le reste.
- **Ligne en malus** (valeur après < 0) : la perte vaut la moitié du poids de la rune.

**Écarts avec la relecture de BenHard1** (`probability.py` et `REGLES_FORGEMAGIE.md`, issus de la transcription de la vidéo) :

| Point | BenHard1 | DoFocus (référence) |
|---|---|---|
| Exposant de qualité | q³ | q¹² |
| Terme ×14 | 12 × (multiplicateur entier − 14) | 4 × poids de la rune × (multiplicateur − 14) : 12 seulement pour une rune de poids 3 |
| Palier en over | +45 et over s'additionnent | l'over remplace le palier : un petit over n'est pas au plancher |
| Position du palier | valeur ÷ max | (valeur − min) ÷ (max − min) |
| Bonus de niveau | −20 fixe sous 170 | dépend de q, avec un second seuil sous 100 (−15) |
| SN | 50 % fixe | courbe variable (ci-dessus) |
| Exo lourde | 1 % | 1,5 % |
| Objet compté parfait | exo PA, PM ou PO | exo PA ou PM seulement |

Ces écarts changent les décisions : le rang de rune, le choix de l'over et le seuil d'arrêt. Il faut donc prendre la version du simulateur, quitte à rendre les constantes réglables (comme le fait BenHard1).

### 2.2 Exemples recalculés (formule DoFocus)

| Situation | d | SC | SN | EC |
|---|---|---|---|---|
| Niveau 200, q = 0,5, ligne sous 80 % | 5 | 47,5 | 50 | 2,5 |
| Même chose au-delà de 80 % | 50 | 25 | 50 | 25 |
| Niveau 200, q = 0,95, au-delà de 80 % | ≈ 82 | ≈ 9 | 50 | ≈ 41 |
| Niveau 200, q = 1, au-delà de 80 % | 110 | 2 | ≈ 46 | ≈ 52 |
| **Repassage** d'une ligne fixe (PA naturel), q = 1, niveau 200 | 65 | **17,5** | 50 | 32,5 |
| Over de 1 de poids, niveau 200, q = 0,9 | ≈ 91 | ≈ 4,6 | ≈ 43 | ≈ 52 |
| Over avec Ra Vi (10 de poids), même objet | ≈ 127 | 2 | ≈ 30 | ≈ 68 |
| Niveau 150, q = 0,5, sous 80 % | −7 | 53,5 | 46,5 | 0 |
| Niveau 90, q = 0,5, sous 80 % | −22 | 61 | 39 | 0 |

### 2.3 Recoupements indépendants (pourquoi croire DoFocus)

- **Devblog 1.27** (2009), via [Yin-Yang](https://yin-yang.over-blog.com/article-29549211.html) et [Ponza](https://ponzadivizion.wordpress.com/aide-forgemagie/) :
  - difficulté constante sous 80 % : retrouvé ;
  - SN plafonné vers 50 % : retrouvé ;
  - meilleur cas, remontée simple, à 66 % SC, 34 % SN, 0 % EC : DoFocus donne 61, 39, 0 sur un objet de niveau < 100 ;
  - pire cas, bonus max sur objet complexe, à 15 % SC, 50 % SN, 35 % EC : DoFocus donne 9 à 17 % de SC selon q.
- **Minimum de 15 % pour repasser un PA, PM ou PO sur un jet parfait**, chiffre cité sur les forums ([JOL](https://forums.jeuxonline.info/sujet/1408051/taux-de-repassage-des-runes), donné comme confirmé par Ankama mais sans texte officiel) : DoFocus donne **17,5 %**.
- **Plancher de 1 %** pour le SC, exo comprise (devblog 1.27) : DoFocus met 2 % de plancher hors exo et 1 à 1,5 % pour les exos. Cohérent.
- **Un objet plus léger passe mieux** ([forum Ankama](https://dofus.com/fr/forum/1069-dofus/2353788-forgemagie-proposition-explication-taux-echec-anormal-lors-repassage-pa-pm), par extrait) : c'est le terme de qualité q¹².

### 2.4 Autres chiffres empiriques

- **Exo PA/PM** : 11 réussites sur 954 essais (≈ 1,15 %) dans un relevé personnel ([JOL](https://forums.jeuxonline.info/sujet/1180900/exo-pa-pm-dossier-stats)). **[COM-]**, ancien, mais compatible avec 1 à 1,5 %.
- **Thèse du 1 % fixe quel que soit l'objet** pour l'exo lourde ([JOL](https://forums.jeuxonline.info/sujet/1315641/taux-de-reussite-exotique-taux-maximum-et-pas-taux-minimum-de-1-pourcents)) : DoFocus la rejoint, puisque l'exo lourde n'y dépend ni de q ni du niveau.
- **Rétro 1.29** (vTrance, 2018) : le taux de passage est un tableau par tranche de % du max (90 % entre 80 et 100 % du max, puis jusqu'à 1 % au-delà de 160 %), multiplié par niveau de métier ÷ 100. **[HIST]**, autre jeu.

### 2.5 Changements de 3.0 à 3.8

- **Reliquat affiché** sous Unity. **[COM+]** Aucune note officielle trouvée.
- **3.7** : potions de conversion à 100 % ou 10 %, l'orbe régénérant retire la transcendance, gemmes. Rien sur les runes de stats (base §4). **[OFF]**, relayé.
- **3.8** : Dracorunes (§5). **[OFF]**
- Aucune source ne signale de changement de l'algorithme SC/SN/EC en Dofus 3. Les streams analysés par DoFocus datent de 2026 (Unity). [SUP]

---

## 3. Estimer la difficulté d'un objet cible

### 3.1 Ce que font les outils

**Aucun outil ne publie de score de difficulté.**

| Outil | Ce qu'il calcule |
|---|---|
| [DoFocus](https://dofocus.fr/forgemagie/) | Chances SC/SN/EC de chaque case avant le clic, détail des termes de difficulté (palier, over, ×14, qualité, bas niveau), reliquat, cumul dépensé en kamas (prix par serveur), blocage des runes au-delà des plafonds |
| [BenHard1/forgemagie-dofus](https://github.com/BenHard1/forgemagie-dofus) | Lecture OCR, rune suivante encadrée ; Monte-Carlo de 300 FM qui donne le **minimum, la médiane et le p90** du nombre de runes, plus une liste de courses ; budget de clics (400 sous le niveau 170, 1 500 au-dessus, 2 500 pour un objet très lourd) ; exo lourde planifiée seulement si le reliquat la couvre |
| [Assistant Forge](https://bworkshop.app/apps/assistant-forge/) (bêta) | OCR, rune conseillée selon objectif et tolérance au risque, Monte-Carlo, courbes de succès observées par objet, rang de rune optimisé par coût par point en kamas |
| [Fashionista](https://dofusfashionista.gg/fr/forgemagie/) | Simulateur avec rentabilité (prix d'achat contre prix de vente estimé), sans formule de profit publiée |
| [yyayourt/SiteForgemagie](https://github.com/yyayourt/SiteForgemagie) | Simulateur Dofus 3 qui étiquette chaque règle (source primaire, empirique, hypothèse, contradiction, inconnu) avec des paramètres réglables : une bonne pratique à reprendre |

### 3.2 Proposition pour Synfus [SUP]

- **Coût espéré par Monte-Carlo** sur le modèle DoFocus : simuler N FM depuis l'état lu jusqu'à la cible, avec la politique de conseil elle-même. Afficher la médiane, le p90 en runes, et en kamas si les prix sont connus.
  - C'est le seul score honnête, car les pertes (lignes touchées) sont aléatoires.
- **Formule rapide pour l'exo lourde** (loi géométrique) :
  - à p = 1,5 % : espérance 67 essais, médiane 46, p90 152 ;
  - à p = 1 % : espérance 100, médiane 69, p90 229.
  - Coût ≈ essais × (prix de la rune + coût de remontée d'environ 100 de poids par échec, moins le reliquat).
- **Indicateurs de difficulté lisibles** : le nombre de lignes à monter au-delà de 80 %, le q final visé (terme 60 × q¹²), le poids d'over total visé (règle 7), la présence d'une exo lourde, et le niveau de l'objet (bonus sous 170 et sous 100).

---

## 4. Plafonds d'over et d'exo

| Plafond | Règle | Confiance |
|---|---|---|
| **Par ligne** | valeur totale ≤ max(max naturel, ⌊101 / poids par point⌋) : 505 Vi, 101 Fo, 33 Sa, 20 Do élémentaires, 16 % rés, 3 Invo, 1 PA/PM/PO | [COM+] : Fashionista, Sigilos, Huzounet, DoFocus |
| **Par objet** | somme des dépassements et des exos de toutes les lignes, en poids, ≤ 101 (le simulateur DoFocus refuse alors la rune) | [DOF] + Tofus, contre Fashionista (par ligne seulement) : **[COM-]**, à vérifier en jeu, mais DoFocus est la seule source qui s'appuie sur des données |
| **Reliquat** | borné à 100 | [DOF], une source |
| **Par personnage** | une seule exo PA, une PM et une PO prises en compte ; plafonds 12 PA, 6 PM (devblog 2011 : 12 PA, 6 PM, 9 PO ; [dofusbuilds](https://dofusbuilds.com/en/guides/exos-and-forgemagie), 08/2026 : 6 PO) | [OFF] pour la règle d'exo ([JOL, 2.3.4](https://dofus.jeuxonline.info/actualite/30454/devblog-nouvelles-restrictions-pa-pm-po)) ; PO 6 ou 9 : [COM-] |
| **Transcendance** | interdite si l'objet a un over ou une exo (sauf exo de chasse) ; poids de la ligne + rune ≤ 101 (100 selon Sigilos) | [COM+] |
| **Ligne spéciale** | une ligne à part (identifiant interne 696969 chez DoFocus, probablement l'arme de chasse) : plafond 1, exo à 1 % SC et 34 % SN | [DOF], identification [SUP] |
| Rétro 1.27 (exos) | 50 pour Fo/Agi/Int/Cha, 16 Sa, 4 Do, 3 Cri, 1 PA/PM/PO | [HIST] |
| Serveur privé Sirius | over limité à 2 × le max de base | à ignorer pour le jeu officiel |

**Cas particuliers** :

- **PA, PM, PO** : poids 100, 90 et 51. En exo, SC seul (1 à 1,5 %).
- **Invocation** (poids 30) : exo à 1 % SC seul chez DoFocus, environ 2 % selon des joueurs.
- **Stats en %** : % rés élémentaires (6) plafonnées à 16. % dommages et rés mêlée, distance, armes, sorts (15) : 6 de plafond calculé, contre 14 chez Millenium dans la base. Écart non résolu : le calcul par 101 ÷ 15 donne 6.
- **Exos légères** : comptent dans le plafond par ligne et dans celui de l'objet.

### 4.1 Exo légère selon DoFocus [DOF]

- Chance de **passage** (SC + SN) selon le poids de la ligne après la rune :
  - ≤ 2 de poids : ≈ 57 % ;
  - de 2 à 15 : décroît linéairement vers 19 % ;
  - de 15 à 25 : vers 0 ;
  - ≥ 25 : SC 1 % seulement.
- Sur un objet de niveau < 100 (jusqu'à 50 de poids), un plancher de 3 à 8 % s'applique.
- **Correction par la qualité** : les cotes sont multipliées par exp(1,2 × (0,85 − q)). Une exo est plus dure sur un objet presque parfait.
- **SC ≈ 7,7 % du passage** (au moins 1 %). Une exo légère passe donc surtout en SN, et c'est le reliquat qui la paie.
- **Seuil du SC seul** : trois valeurs selon les sources. 20 (Sigilos, Huzounet, next-stage), 30 (Fashionista), environ 25 (DoFocus). Retenir DoFocus et apprendre de l'observation.

---

## 5. Dracorunes (3.8) [OFF]

Source : devblog du 16/11/2026, lu par extraits de recherche (403 en direct).

- Elles **convertissent une caractéristique en une autre**, par exemple : Émeraude transforme une ligne élémentaire en Agilité ; Ivoire agit sur les résistances.
- **Ébène** fusionne les caractéristiques et dommages élémentaires positifs en une ligne de puissance et une ligne de dommages, avec **−30 %**. La valeur la plus haute sert de base, et un négatif reste en place.
- Les Dracorunes de couleur peuvent **remplacer une valeur négative** par un autre élément.
- **Réussite 100 %**, **une seule par objet**. Elles sont **utilisables sur un objet over, exo ou transcendé**, et l'objet draconisé **ne peut plus être modifié**.
- **Obtention** : fragments en butin de fin de combat, fusionnés au concasseur. Métier requis au niveau de l'objet.
- **Pour l'assistant** : c'est une issue déterministe et terminale, toujours en dernier. Elle ne touche ni au reliquat ni aux probabilités. [SUP]

---

## 6. Pour l'OCR (interface Dofus 3)

- **En haut de la fenêtre** : le texte reliquat : X. [COM+] Le reste de la disposition est [COM-] : capture réelle avant calibrage.
- **Tableau** : colonnes Min, Max, Effets (nom et valeur), Modif. (variation du dernier clic), puis les cases Rune, Pa et Ra **en face de chaque ligne**. Grille régulière, que BenHard1 calibre par quatre clics. [COM-]
- **Historique** : les mentions +X reliquat et −X reliquat apparaissent dans les entrées. [COM+] (DoFocus reproduit ces libellés, BenHard1 les cite.)
- **Robustesse** : BenHard1 n'accepte une lecture que si **deux captures successives** concordent. C'est une bonne pratique à reprendre. [COM-]
- **Couleurs** : SC vert, SN jaune, EC rouge, exo réussie en bleu (depuis la 2.58, [Gamosaurus](https://www.gamosaurus.com/?p=48232)). L'historique garde 200 messages, remis à zéro au relancement du jeu. [OFF] en 2.x, à vérifier sous Unity.

---

## 7. Sources

**Lues (contenu ou extraits)** :

- DoFocus, simulateur (constantes lues dans `/assets/index-*.js`, le 28/11/2026) : https://dofocus.fr/forgemagie/
- DoFocus, « J'ai CRACKÉ le secret de la forgemagie DOFUS » (YouTube, 31/10/2026 ; description et chapitres lus, transcription inaccessible) : https://www.youtube.com/watch?v=39Sx0dJGaJ4
- HUZ REPLAY, « L'IA a percé le secret de la forgemagie sur DOFUS » (02/11/2026, relais) : https://www.youtube.com/watch?v=G3-Wj5E8Tl0
- BenHard1, assistant OCR (README, `fmhelper/probability.py`, `docs/REGLES_FORGEMAGIE.md`) : https://github.com/BenHard1/forgemagie-dofus
- yyayourt, simulateur Dofus 3 : https://github.com/yyayourt/SiteForgemagie
- Bworkshop, Assistant Forge : https://bworkshop.app/apps/assistant-forge/
- Sigilos, poids des runes et puits (29/10/2026) : https://beta.sigilos.fr/guides/poids-runes-forgemagie-dofus
- Huzounet, la forgemagie (30/09/2026) : https://huzounet.fr/guides/forgemagie
- Dofus Fashionista, FM Dofus 3 : https://dofusfashionista.gg/fr/forgemagie/
- Dofusbuilds, exos (18/08/2026) : https://dofusbuilds.com/en/guides/exos-and-forgemagie
- Devblog 3.8, Dracorunes (par extraits) : https://www.dofus.com/en/mmorpg/news/devblog/tickets/1772495-maj-3-8-equipements-dracorunes et https://www.dofus.com/en/mmorpg/news/devblog/tickets/1772847-update-3-8-equipment-dracorunes
- JOL, devblog 2.3.4 sur les restrictions PA/PM/PO (2011) : https://dofus.jeuxonline.info/actualite/30454/devblog-nouvelles-restrictions-pa-pm-po
- Gamosaurus, 2.58 (11-12/2020) : https://www.gamosaurus.com/?p=48232
- Ponza Divizion, devblogs 1.27 (2009) : https://ponzadivizion.wordpress.com/aide-forgemagie/
- vTrance, guide du mage 1.29 (2018, Rétro) : https://vtrance.boards.net/thread/107/hallaws-magus-guide-nerds-calculating
- Sirius (serveur privé) : https://itreax.gitbook.io/sirius-wiki/en/sirius/forgemaging-on-sirius
- Forums JOL, par extraits de recherche (402 en direct) :
  - « EXO PA/PM, dossier stats » : https://forums.jeuxonline.info/sujet/1180900/exo-pa-pm-dossier-stats
  - « Taux de repassage des runes » : https://forums.jeuxonline.info/sujet/1408051/taux-de-repassage-des-runes
  - « Taux de passage PA/PM/PO par rapport à Invo/Do sort » : https://forums.jeuxonline.info/sujet/1410162/taux-de-passage-de-pa-pm-po-par-rapport-a-invo-do-sort
  - « Taux de réussite exotique, taux maximum ? » : https://forums.jeuxonline.info/sujet/1315641/taux-de-reussite-exotique-taux-maximum-et-pas-taux-minimum-de-1-pourcents
  - « L'échec sans retirer de stats (Gelano) » : https://forums.jeuxonline.info/sujet/1409660/l-echec-sans-retirer-de-stats-exemple-gelano
- Forum Ankama, par extraits (403 en direct) : « taux d'échec anormal lors de repassage PA/PM » : https://dofus.com/fr/forum/1069-dofus/2353788-forgemagie-proposition-explication-taux-echec-anormal-lors-repassage-pa-pm
- DofusDB, `/characteristics?id=1|23|19` : PA, PM, Portée (vérification des identifiants de DoFocus)

**Inaccessibles** :

- Tutoriel officiel de FM et forum officiel : 403.
- Forums JOL et wiki Fandom : 402.
- Reddit r/Dofus : aucun résultat de recherche.
- Sous-titres YouTube : vides.
- Pages FAQ et guide de DoFocus : non lues.

**Sans résultat ou non couverts** :

- Runes dites de secours : aucun résultat.
- Dofusbook et Dofus pour les noobs : pas de contenu FM trouvé au-delà de la base.
- ForgeMagix : aucun modèle publié (page et commentaires relus).

**Non retenus** :

- exofast.dev : un bot, contraire aux CGU.
- forgemage.tom-girou.dev : une place de marché, sans mécanique.
