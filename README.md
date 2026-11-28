# Open World Médiéval — Godot 4.7.x

Monde ouvert médiéval 3D (~5 km², 2,25 × 2,25 km) : villages, château, ruines, forêts, rivière avec gués, routes,
joueur à pied et à cheval, météo, jour/nuit, PNJ à emploi du temps, combat (épée, arc), inventaire, quêtes,
dialogues, marchands, sauvegarde/chargement.

## ⚠ État honnête du projet
- **Non testé dans Godot** : il a été écrit sans pouvoir lancer le moteur. Tous les scripts passent l'analyse syntaxique
  (gdtoolkit), mais des erreurs d'exécution/d'API sont probables au premier lancement. Lis la console de Godot et corrige/signale.
- **Addon Terrain3D non inclus** (binaires) : à télécharger (voir ci-dessous). Sans lui, le jeu affiche « addon introuvable ».
- Modèles, personnages, bâtiments et textures sont des **placeholders procéduraux** (remplaçables, voir plus bas).
- Pas de navmesh : les PNJ marchent en ligne droite (altitude analytique), ils ne contournent pas les obstacles.
- Le 60 FPS sur RTX 3060 est visé, pas mesuré. Réglages graphiques dans le menu pause (Échap).

## Installation
1. Installe **Godot 4.7.x** (https://godotengine.org/download).
2. Télécharge **Terrain3D** (≥ 1.0.2, MIT) : https://github.com/TokisanGames/Terrain3D/releases
   puis copie le dossier `addons/terrain_3d` dans ce projet (`res://addons/terrain_3d`).
3. Ouvre `project.godot`, laisse Godot importer, puis F5.
4. Au premier lancement, la génération du terrain peut prendre un moment ; elle est mise en cache dans `user://`.
   (Active le plugin Terrain3D dans Projet > Paramètres > Plugins seulement si tu veux ses outils d'édition.)

## Contrôles (touches physiques : ZQSD sur AZERTY)
Déplacement ZQSD · Souris : caméra · Shift : sprint · Espace : saut · E : interagir/monter/descendre · clic gauche : épée / tirer
· clic droit : viser à l'arc · H : siffler le cheval · I : inventaire · J : quêtes · Verr. Maj. : carte · F1 : aide · F3 : debug
· PageUp/PageDown : vitesse du temps · Échap : pause/options.
Cheval : W/S accélèrent/ralentissent (pas, trot, petit galop, galop), Espace saute.

## Structure
- `scripts/autoload/` : EventBus, réglages, état, horloge, météo, inventaire, quêtes, audio, sauvegarde.
- `scripts/world/` : génération déterministe (WorldGen), Terrain3D, ciel, eau, streaming de végétation (MultiMesh, LOD),
  sites (villages/château/ruines), bâtiments procéduraux.
- `scripts/player`, `horse`, `npc`, `combat`, `rpg` (données objets/quêtes/dialogues), `ui`, `util`. `shaders/` : ciel, eau, herbe, feuillage.

## Remplacer les placeholders
- **Modèles** : dépose des `.glb` dans `assets/models/...` (ex. `buildings/house_1.glb` … `house_4.glb`) ; voir `scripts/util/asset_lib.gd`.
- **Textures terrain** : `assets/textures/terrain/{grass,rock,dirt,sand}/` avec `*_albedo`, `*_normal`, `*_rough` (PNG/JPG).
  Constante `FLIP_GREEN_FOR_OPENGL` dans `terrain_textures.gd` si les normales semblent inversées.
- **Audio** : le projet inclut des sons et musiques (ogg) générés par synthèse (CC0) dans `assets/audio/`
  (bruitages d'épée/arc/pas, vent, pluie, grillons, oiseaux, musique de jour et de nuit de style médiéval).
  Régénérables avec `python3 tools/generate_audio.py` (numpy, scipy, ffmpeg). Pour de vrais enregistrements,
  remplace les fichiers en gardant les mêmes noms (voir `audio_manager.gd` et `CREDITS.md`).

## Sources d'assets gratuits
Voir `CREDITS.md` (licences CC0 : Poly Haven, ambientCG, Quaternius, Kenney, KayKit ; Mixamo, Freesound, OpenGameArt : vérifier chaque licence).

## Graphismes : ce qui est inclus et addons possibles
Inclus (sans addon supplémentaire) : tonemapping ACES + étalonnage, SSAO/SSIL (qualité Haute+), ombres douces,
brouillard volumétrique (Ultra), TAA, reflets du ciel et éclats sur l'eau, feuillage irrégulier avec lumière à
contre-jour, herbe dense avec fleurs, variation de teinte du terrain et texture double échelle (Terrain3D).
Addons optionnels que tu peux ajouter toi-même (non testés ici : je n'ai pas pu les télécharger) :
- **ProtonScatter** (MIT) : placer à la main des objets (arbres, rochers) sur le terrain.
- **Sky3D** / **Cozy Weather** : ciel et météo plus avancés (à brancher à la place de `sky_controller.gd`).
- **Godot Foliage / Spatial Gardener** : peinture de végétation dans l'éditeur.
- Fait : bâtiments (`VillageKit`) et végétation (`NatureLib`) en Quaternius. Reste : personnages et cheval animés (déposer `player.glb`, `npc_*.glb`, `horse.glb`).


## Graphismes Quaternius (ajout)
- `scripts/world/village_kit.gd` assemble les maisons à partir des modules du Medieval Village MegaKit (`assets/models/village/`) ; château et ruines utilisent ses textures.
- `scripts/util/nature_lib.gd` + `shaders/leaves.gdshader` : arbres, rochers, buissons, fleurs (`assets/models/vegetation/`).
- Si ces dossiers sont supprimés, le jeu revient aux placeholders procéduraux.
- Premier lancement : Godot réimporte les assets (quelques minutes). Non testé en Forward+ ni mesuré en performances.

## Maisons enterables (ajout)
- `scripts/world/house_door.gd` : porte interactive ([E] ouvrir/fermer), bloque le passage quand elle est fermée.
- `scripts/world/loot_chest.gd` : coffres à fouiller ([E]), butin déterministe par identifiant, état sauvegardé dans `GameState.flags` (`chest_<maison>_c<n>`).
- `VillageKit` génère murs collisionnés avec ouverture de porte, sol, mobilier (lit, armoire, cheminée, table, tonneaux, caisses), lumière intérieure. L'étage n'est pas accessible (plafond à 3 m).
- HouseDoor/LootChest accèdent aux autoloads dynamiquement (ils sont compilés avant leur enregistrement).

## Personnages et cheval (ajout)
- `scripts/util/character_lib.gd` : charge les personnages KayKit (CC0) ; accessoires affichés par rôle, animations en boucle, animations d'arc importées, arc procédural. Joueur = Knight ; PNJ selon leur rôle (`Npc._look()`).
- `scripts/horse/horse_model.gd` : cheval procédural lissé (5 robes via `Horse.coat_index`), jambes à genoux articulés, selle et harnais. Le joueur monté joue `Sit_Chair_Idle` (réglage : `MOUNT_SIT_OFFSET` dans player.gd).
- Si `assets/models/characters/Knight.glb` est absent, retour aux capsules d'origine. Un `player.glb`/`npc_*.glb`/`horse.glb` déposé reste prioritaire.

## Intérieurs : vue 1re personne, herbe, caméra à cheval (ajout)
- `HouseInterior` (zone par maison) : en entrant, fondu noir de ~0,3 s puis vue 1re personne ; en sortant, retour en 3e personne. Plafond collisionné (on ne le traverse plus en sautant).
- `VillageLayout` : plan déterministe des maisons calculé dans `WorldGen` ; l'herbe n'est plus générée dans l'emprise des maisons (`WorldGen.in_house`).
- À cheval : la caméra se replace derrière le cheval au moment de monter, puis le suit quand on avance sans toucher la souris (`CameraRig.follow_heading`).

## Performance / petites configurations (ajout)
- **Détection automatique** au premier lancement (`GameSettings.auto_quality`) : renderer, type de GPU (intégré / dédié / logiciel) et nombre de cœurs -> préréglage Bas / Moyen / Élevé. Modifiable dans le menu pause ; un changement de version des préréglages relance la détection.
- **Résolution dynamique** (menu pause) : l'échelle de rendu 3D baisse quand les FPS passent sous 40 et remonte quand la machine souffle moins (FSR 1.0 en Forward+/Mobile).
- Réglages dérivés du préréglage : distance des ombres, taille d'atlas et nombre de cascades, qualité du filtre, SSAO, anisotropie, seuil des LOD de maillages (`mesh_lod_threshold`), densité des arbres, fleurs, distances de détail des arbres, brins par touffe d'herbe, particules de pluie, maillage et collisions du terrain.
- Herbe : 1 touffe sur 3 (plus grosse) au-delà de ~55 m ; 3 / 4 / 6 brins par touffe selon la qualité.
- Maisons : mesh extérieur avec LOD automatiques + mesh d'intérieur séparé (masqué au-delà de 70 m, sans ombres) ; précalcul des variantes pendant le chargement.
- PNJ : animations en pause au-delà de 55 m ; fenêtre en arrière-plan limitée à 15 FPS.
- F3 : affiche FPS, appels de dessin, primitives, mémoire, qualité et échelle de rendu courante.
- Conseil GPU ancien : lancer avec `--rendering-method mobile` (ou `gl_compatibility` si Vulkan indisponible).

### Mesures (rendu logiciel Mesa/llvmpipe, 320x180 : seuls les compteurs par image sont significatifs)
| Scène | Avant | Après |
|---|---|---|
| Village, Bas | 1 700 appels de dessin, 1,95 M triangles | **609**, **0,43 M** |
| Village, Moyen | (n/a) | 1 035, 1,28 M |
| Village, Élevé | 2 405, 2,95 M | 2 059, 2,11 M |
| Forêt, Bas | (n/a) | 241, 0,48 M |
| Forêt, Élevé | 966, 2,69 M | 955, 1,98 M |
Ces chiffres ne remplacent pas un test sur une vraie petite machine : utilise F3 en jeu.

### Corrections de bugs (ajout)
- Erreurs au lancement : `global_shader_parameter_get_list()` est réservé à l'éditeur (le garde-fou échouait et les variables étaient « ajoutées » deux fois).
- Coffres : après chargement d'une sauvegarde, leur état est relu (un coffre déjà ouvert restait ouvert/inutilisable).
- PNJ : ils ne choisissent plus de destination à l'intérieur d'une maison.

## Points d'intérêt (ajout)
19 lieux générés de façon déterministe (`WorldGen._define_pois`, types dans `WorldGen.POI_TYPES`), traités comme des sites (terrain aplani, pas d'arbres/herbe dans l'emprise, chargement par distance, découverte « Vous découvrez : … », flag `visited_<id>`) :
| Type | Nb | Contenu |
|---|---|---|
| Sanctuaire (au bord des routes) | 3 | [E] Prier : soins complets + régénération 1 min (1 fois/jour), bougies la nuit |
| Cercle de pierres | 3 | 9 menhirs + autel à runes lumineuses (la nuit) ; [E] toucher : légende + or + potion (1 fois) |
| Camp de voyageur / colporteur | 3 | tentes, feu, [E] se réchauffer (1 fois/jour) ; voyageur = indique un lieu non découvert (le note sur la carte), colporteur = boutique |
| Ferme abandonnée | 2 | maison du kit enterable (coffres de valeur), clôtures, puits, foin, charrette |
| Belvédère | 3 | plate-forme + escalier ; [E] longue-vue : révèle les lieux dans 520 m ; panneau indicateur |
| Cache enterrée | 3 | coffre de valeur à demi enterré (dalle gravée, pelle) |
| Repaire de bandits | 2 | tentes, 3 bandits, coffre de valeur |
- La carte (M) n'affiche un lieu qu'une fois découvert (icône + nom) ou repéré (« ? ») ; compteur « Lieux d'intérêt : n / 19 ».
- Récompenses d'exploration à 3, 6, 10, 15 et 19 lieux découverts (or).
- Code : `poi_builder.gd` (construction), `poi_object.gd` (interactions), dialogues du voyageur dans `dialogue_db.gd`, rosters dans `npc_db.gd`. Le cache du terrain est invalidé (`CACHE_VERSION` = 2).

## Jeu en ligne (ajout)
Menu principal -> **Jouer en ligne** : liste des lobbys, création d'un lobby (le PC du créateur est le serveur), connexion directe par IP, aide réseau.
- **Architecture** : ENet/UDP, hôte = pair 1 (il joue aussi). Monde déterministe : tout le monde génère le même monde depuis la graine de l'hôte. Réseau : `scripts/net/net_manager.gd` (autoload `NetManager`, toutes les RPC), `remote_player.gd` (avatars), `lobby_client.gd` (annuaire HTTP).
- **Partagé** : positions/animations des joueurs (15 Hz, interpolées), personnage choisi, cheval des autres joueurs, heure et météo (autorité de l'hôte), PNJ hostiles (bandits : simulés par l'hôte, « marionnettes » chez les clients ; les coups des clients sont envoyés à l'hôte, qui renvoie la mort et les récompenses au tueur), chat (T / Entrée), liste des joueurs avec ping.
- **Local à chaque joueur** : inventaire, quêtes, coffres, portes, boutiques, villageois (suivent le même emploi du temps). La **sauvegarde est désactivée en ligne**.
- **Sécurité de base** : version/protocole/mot de passe/capacité vérifiés à la connexion, éjection si pas de « hello » sous 6 s, anti-spam du chat, coups de PNJ validés (distance, cadence, plafond de dégâts), pseudos assainis.
- **Serveur maître** : voir `server/README.md` (`python3 server/master_server.py`). Il faut en héberger un seul, public ; l'URL se saisit dans le menu.
- **Réseau domestique** : le port UDP du lobby (24565) doit être joignable ; le jeu tente l'UPnP, sinon redirection de port manuelle ou VPN.
- Pas de relais : un hôte derrière un CGNAT sans UPnP ne peut pas être joint depuis Internet (utiliser un VPN).
- Test sans interface : `tools/net_test.tscn` (hôte + clients, mot de passe, chat, serveur maître).

### Inviter / Rejoindre depuis le menu pause (ajout)
Aucun serveur tiers ni Python : l'hôte est le PC du joueur qui invite (Godot seul). En pleine partie, **Échap** -> deux boutons :
- **Inviter des joueurs** : la partie en cours devient une session hébergée par votre PC (même monde). On choisit le **nom de la session** et la visibilité :
  - **Publique** : annoncée par diffusion UDP (port 24566) dans la liste « Rejoindre » des joueurs du **même réseau local** ;
  - **Privée** : hors liste, protégée par un **mot de passe**.
  Une fois ouverte, le même bouton affiche l'état (joueurs, adresse **ip:port** avec bouton « Copier l'adresse ») et permet de **fermer** la session (la partie continue en solo).
- **Rejoindre une partie** : onglet « Sessions du réseau local » (liste en direct) et onglet « Par adresse » (coller l'adresse reçue ; `ip:port` accepté, mot de passe si besoin). La connexion est tentée **avant** de quitter la partie solo : en cas d'échec on reste dans son monde. La progression solo est mise dans l'emplacement « auto » avant d'inviter / rejoindre.
- **Par Internet** : sans point de rendez-vous, aucune liste ne peut traverser Internet ; l'hôte envoie son adresse `ip:port` à ses amis. Le port UDP (24565 par défaut) doit être joignable : le jeu tente l'UPnP, sinon redirection de port sur la box ou VPN (ZeroTier, Tailscale...).
- Code : `scripts/net/lan_discovery.gd`, `scripts/ui/invite_panel.gd`, `scripts/ui/join_panel.gd`, branchement dans `pause_menu.gd`, `ui_root.gd`, `main.gd` (`_host_in_game`, `_join_from_game`). Les bandits déjà tués par l'hôte sont transmis aux joueurs qui le rejoignent.
- Limites : ENet/UDP, hôte = pair 1, pas de relais (CGNAT sans UPnP : VPN) ; sauvegarde désactivée en ligne. Non testé dans Godot. L'ancien annuaire `server/master_server.py` n'est plus utilisé par ces boutons.

## Mode histoire : « Le Corbeau d'Aldermere » (ajout)
15 quêtes (3 à l'origine + 12 nouvelles), des dialogues qui évoluent avec l'histoire, des objets à ramasser dans le monde, un choix moral avec deux fins.

**Intrigue principale** (HUD : ★, anneau doré sur la carte) :
Prologue *Les bandits des ruines* -> *Une lettre pour le château* -> I. *Les insignes du Corbeau* (Edmund) -> II. *Murmures à Ravenhollow* (Wulf) -> III. *Le registre du Corbeau* (repaire des bois, registre à fouiller) -> IV. *Trahison au château* (confrontation du seigneur Roderick : **choix** « Je ne dirai rien au village » ou « Les gens ont le droit de savoir ») -> V. *La chute du Corbeau* (Aubert, frère de Roderick, chef des Corbeaux : 260 PV, masque). Récompense finale selon le choix : 300 or + chevalière de Roderick (silence) **ou** 180 or + épée de la garde (vérité). Les rumeurs des villageois et des gardes, ainsi que les épilogues d'Aldric, Edmund et Roderick, changent selon l'avancée et la fin choisie.

**Quêtes annexes** : *Le tonneau de Tom* (chambre gratuite ensuite), *Un colis pour Lina* (livraison en 2 étapes), *Le pain de l'hiver* (3 sacs de grain dans les repaires), *Minerai pour la forge* (4 minerais dans les ruines ; -20 % chez Gareth), *Fleurs de lune* (Mara ; fleurs visibles **la nuit** près des cercles de pierres ; +10 vie max), *Les cachettes du contrebandier* (Wulf ; marque les caches sur la carte), *Le pèlerinage* (nouveau PNJ frère Anselme à Stonefield ; visiter les sanctuaires ; +20 vie max).

**Mécanismes ajoutés**
- Quêtes : prérequis (`requires`), chapitres annoncés, récompenses par choix (`rewards_by_flag`), bonus de vie max (`max_hp`), objets rendus à l'étape (`take_items`), cible déjà tuée détectée, suivi de 3 quêtes dans le HUD, marqueurs d'objectif sur la carte (`QuestManager.objective_sites`).
- Objets de quête (`QuestPickup`, définis dans `QuestDB.PICKUP_DEFS`) : visibles seulement quand la quête est active ; ramassés une fois (flag `qp_<id>`).
- Dialogues : constructeur générique (`DialogueDB.GIVERS` : offre / rappel / remise de quête par PNJ), actions combinables (`set_flag`, `give_gold`, `give_item`, `reveal_poi`, séparées par `|`).
- Ajouter une quête : l'écrire dans `QuestDB._build`, l'ajouter à `GIVERS` du PNJ concerné (et à `PICKUP_DEFS` s'il y a des objets). Les lieux de l'intrigue s'adaptent à la graine du monde (repères de repli sur les ruines).
