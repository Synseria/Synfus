---
name: attention-dock
description: Détection d'un perso qui réclame l'attention — demande lue chez macOS (LaunchServices), rebond de son icône dans le Dock en témoin ou en repli — géométrie AX du Dock, BounceDetector, cache de structure, appariement icône ↔ processus ↔ perso. Charger avant de toucher Attention/ (AttentionWatcher, DemandesAttention, BounceDetector, DockInspector, DockGeometryReader, DockPairing, AttentionProbe), le passage automatique ou le Diagnostic d'attention.
user-invocable: false
---

# Détection d'attention

Aucune API publique ne dit qu'une *autre* app réclame l'attention : `AttentionWatcher` lit la
demande chez macOS quand il le peut (ci-dessous), et observe toujours la géométrie AX des icônes
du Dock (`DockInspector`), cinq fois par seconde au calme, dix dès qu'une icône est montée sans
conclure (`BounceDetector.suspect`, `cadence`) — un saut reste ~0,4 s au-dessus du seuil, deux
relevés à 5 Hz.

## Source macOS — `DemandesAttention`

- `requestUserAttention` lève `LSWantsAttention` chez LaunchServices, qui diffuse
  `wantsAttentionChanged` (`man lsappinfo`) au Dock ; on s'y abonne aussi, avec une sonde à 5 Hz
  en filet. API privées par `dlsym` : un symbole absent ou un abonnement refusé laisse `actif` à
  faux, et le Dock détecte seul.
- Écoute active, un saut au Dock n'est qu'un **témoin**, comparé aux demandes de *son* processus
  (« décalé » au Diagnostic) ; des sauts sans demande autour (3, ou 2 si macOS n'a jamais rien
  signalé) lui rendent la main. Délai de garde par pid, posé après la décision : 1,5 s pour
  macOS, 4 s pour le Dock. Un client que l'utilisateur active lui-même (`frontmostPID`) éteint
  ses alertes. Journal : `log show`, catégorie `attention`.

## Décision — `Sources/Synfus/Attention/BounceDetector.swift`

- Struct pure, nourrie d'un relevé par tour : les deux règles (aller-retour sauf au-delà de
  `certaintyRatio` ; mesure de l'**écart icône ↔ bandeau**, pas de la position à l'écran)
  sont expliquées en tête du fichier. `BounceDetectorTests` rejoue des relevés réels —
  toute retouche d'un seuil passe par eux.
- Le détecteur compte en **secondes** (`ingest(_:at:)`, horloge monotone, vol expiré à 1,5 s),
  jamais en tours : la cadence change en route.
- En masquage automatique, les icônes reposent **sous** le bord de l'écran : une position de
  repos n'a pas à tenir dans l'écran.
- Le survol est écarté par `mouseInDock`, sur le **bandeau entier** : un Dock masqué se
  dévoile dès que le curseur touche le bord, n'importe où. La taille écarte la
  magnification ; un cooldown évite les rafales.

## Coût — rien ne se relit s'il ne change pas

- `DockGeometryReader` est un **acteur** à exécuteur propre (comme `ClientInventoryEngine`) :
  aucun IPC vers le Dock sur main ; un relevé à la fois, un Dock lent fait sauter des tours. Il
  garde la structure (`DockInspector.Structure`, bâtie pour un ensemble de pids) et, en régime
  permanent, ne lit que position et taille en **un** IPC par icône. Le tour complet revient au
  premier tour, quand l'ensemble des pids Dofus change, quand une lecture échoue, chaque seconde
  tant que la structure ne compte pas une icône par processus, et en filet toutes les 30 s :
  `DockRefreshPolicy` (pur, testé).
- `AttentionDiagnostics` (appariement, relevé) est un objet séparé observé par les seuls
  réglages : sur `AttentionWatcher`, il réévaluerait la barre, qui n'a besoin que
  d'`alerting`, à chaque mouvement du Dock. Chaînes recomposées seulement si le relevé change.
- Le minuteur ne tourne que s'il y a un perso et que l'action n'est pas « Ignorer »
  (`AttentionAction.veilleLeDock`) ; désarmé, le détecteur repart de zéro et la sonde s'arrête.
  Questions au Dock bornées à 0,25 s ; un relevé vide alors que des clients vivent est ignoré.

## Appariement — une hypothèse, exposée au Diagnostic

- Rang de l'icône (triée par abscisse) ↔ rang par **heure de démarrage** (`proc_pidinfo` ; le pid
  reboucle) de `WindowManager.liveDofusPIDs`, puis pid → perso : les icônes appartiennent à des
  **processus**, `clients` porte un perso par **fenêtre** — un client au login décalerait
  tout. `DockPairing` (pur, testé) ; `fiable` dit si le compte d'icônes égale celui des
  processus, sinon le Diagnostic prévient.
- Seules les icônes de sous-rôle `AXApplicationDockItem` d'une app lancée comptent (une
  fenêtre réduite ou une entrée « récents » « Dofus » décalerait les rangs).
- L'identité d'une icône est son **rang**, jamais son abscisse (la magnification la déplace).

## Outils

`AttentionProbe` journalise tout changement d'attribut dans
`~/Library/Logs/Synfus/attention.log` ; `--dump-dock` (voir `CLAUDE.md`).
