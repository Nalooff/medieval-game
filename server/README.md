# Serveur maître (annuaire de lobbys)

Le multijoueur du jeu est **hébergé par un joueur** : celui qui crée un lobby fait tourner la partie sur son PC
(il joue aussi) et les autres s'y connectent directement (UDP, port 24565 par défaut).
Pour que les lobbys apparaissent dans le menu *Jouer en ligne*, il faut un **serveur maître** : un petit annuaire
HTTP qui ne fait pas tourner le jeu, il garde seulement la liste des lobbys publiés.

## Lancer le serveur maître

```
python3 master_server.py --host 0.0.0.0 --port 8787
```
Python 3.8+, aucune dépendance. À héberger sur une machine joignable depuis Internet (petit VPS, Raspberry Pi
avec le port TCP 8787 redirigé...). Derrière un reverse proxy (nginx, Caddy), ajouter `--trust-proxy`.
Les joueurs saisissent l'URL du serveur maître dans le jeu : `http://<adresse>:8787`
(on peut mettre l'adresse par défaut dans `NetManager.DEFAULT_MASTER_URL`, fichier `scripts/net/net_manager.gd`).

Un lobby sans signe de vie pendant 45 s disparaît ; 3 lobbys maximum par adresse IP.

## Côté joueur qui héberge
- Le jeu tente d'ouvrir le port UDP automatiquement (UPnP). Si le routeur refuse, redirigez le port UDP choisi
  vers votre PC, et autorisez-le dans le pare-feu.
- Sans serveur maître, la **connexion directe** (IP + port) fonctionne toujours, y compris via un VPN
  (ZeroTier, Tailscale, Radmin...).

## API
| Méthode | Chemin | Rôle |
|---|---|---|
| GET | `/api/ping` | test |
| GET | `/api/lobbies` | liste des lobbys |
| POST | `/api/lobbies` | publie un lobby (renvoie `id`, `token`) |
| PUT | `/api/lobbies/<id>` | heartbeat + nombre de joueurs (`token` requis) |
| DELETE | `/api/lobbies/<id>?token=...` | retire le lobby |
