#!/usr/bin/env python3
"""
Serveur maître (annuaire de lobbys) pour Open World Médiéval.

Il ne fait PAS tourner le jeu : il tient seulement la liste des lobbys publiés par les joueurs qui
hébergent une partie sur leur PC. Les joueurs se connectent ensuite DIRECTEMENT à l'hôte (UDP, ENet).

  python3 master_server.py --host 0.0.0.0 --port 8787

Python 3.8+, aucune dépendance. À héberger sur n'importe quelle machine joignable depuis Internet
(petit VPS, Raspberry Pi avec port TCP redirigé, etc.). Les joueurs saisissent son URL dans le jeu :
  http://<adresse-du-serveur>:8787

API (JSON) :
  GET    /api/ping                      -> {"ok": true, "version": 1}
  GET    /api/lobbies                   -> {"lobbies": [ {...}, ... ]}
  POST   /api/lobbies                   -> crée un lobby ; renvoie {"id", "token", "address"}
  PUT    /api/lobbies/<id>              -> heartbeat / mise à jour (token requis)
  DELETE /api/lobbies/<id>?token=...    -> retire le lobby
Un lobby sans heartbeat pendant EXPIRY secondes disparaît.
L'adresse publique de l'hôte est celle d'où vient la requête (ou X-Forwarded-For avec --trust-proxy).
"""
import argparse
import json
import secrets
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs

API_VERSION = 1
EXPIRY = 45.0            # secondes sans heartbeat
MAX_PER_IP = 3           # lobbys simultanés par adresse IP
MAX_LOBBIES = 500
MAX_BODY = 4096

_lock = threading.Lock()
_lobbies = {}            # id -> dict
TRUST_PROXY = False


def _clean(s, n):
    s = str(s)[:n]
    return "".join(ch for ch in s if ch.isprintable())


def _purge(now):
    for lid in [k for k, v in _lobbies.items() if now - v["last"] > EXPIRY]:
        del _lobbies[lid]


def _public(l, now):
    return {
        "id": l["id"], "name": l["name"], "host_name": l["host_name"],
        "address": l["address"], "port": l["port"],
        "players": l["players"], "max_players": l["max_players"],
        "version": l["version"], "password": l["password"], "seed": l["seed"],
        "age": int(now - l["created"]),
    }


class Handler(BaseHTTPRequestHandler):
    server_version = "OWMMaster/1"

    def log_message(self, fmt, *args):            # journal discret
        pass

    # --- utilitaires
    def _client_ip(self):
        if TRUST_PROXY:
            xff = self.headers.get("X-Forwarded-For")
            if xff:
                return xff.split(",")[0].strip()
        return self.client_address[0]

    def _send(self, code, obj):
        data = json.dumps(obj).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Access-Control-Allow-Origin", "*")
        self.end_headers()
        self.wfile.write(data)

    def _body(self):
        n = int(self.headers.get("Content-Length") or 0)
        if n <= 0 or n > MAX_BODY:
            return None
        try:
            return json.loads(self.rfile.read(n).decode("utf-8"))
        except Exception:
            return None

    def _route(self):
        u = urlparse(self.path)
        parts = [p for p in u.path.split("/") if p]
        return parts, parse_qs(u.query)

    # --- méthodes HTTP
    def do_GET(self):
        parts, _ = self._route()
        if parts == ["api", "ping"]:
            return self._send(200, {"ok": True, "version": API_VERSION})
        if parts == ["api", "lobbies"]:
            now = time.time()
            with _lock:
                _purge(now)
                out = [_public(l, now) for l in _lobbies.values()]
            out.sort(key=lambda l: (l["players"] >= l["max_players"], l["age"]))
            return self._send(200, {"lobbies": out})
        self._send(404, {"error": "inconnu"})

    def do_POST(self):
        parts, _ = self._route()
        if parts != ["api", "lobbies"]:
            return self._send(404, {"error": "inconnu"})
        body = self._body()
        if not isinstance(body, dict):
            return self._send(400, {"error": "corps JSON invalide"})
        try:
            port = int(body.get("port", 24565))
            max_players = max(2, min(16, int(body.get("max_players", 8))))
            players = max(1, min(max_players, int(body.get("players", 1))))
            seed = int(body.get("seed", 0))
        except (TypeError, ValueError):
            return self._send(400, {"error": "valeurs invalides"})
        if not (1024 <= port <= 65535):
            return self._send(400, {"error": "port invalide"})
        ip = self._client_ip()
        now = time.time()
        with _lock:
            _purge(now)
            if len(_lobbies) >= MAX_LOBBIES:
                return self._send(503, {"error": "serveur plein"})
            if sum(1 for l in _lobbies.values() if l["address"] == ip) >= MAX_PER_IP:
                return self._send(429, {"error": "trop de lobbys depuis cette adresse"})
            lid = secrets.token_hex(6)
            _lobbies[lid] = {
                "id": lid, "token": secrets.token_hex(16),
                "name": _clean(body.get("name", "Lobby"), 40) or "Lobby",
                "host_name": _clean(body.get("host_name", "Hôte"), 24) or "Hôte",
                "address": ip, "port": port, "players": players, "max_players": max_players,
                "version": _clean(body.get("version", "?"), 16), "password": bool(body.get("password", False)),
                "seed": seed, "created": now, "last": now,
            }
            rec = _lobbies[lid]
        self._send(200, {"id": rec["id"], "token": rec["token"], "address": ip})

    def do_PUT(self):
        parts, _ = self._route()
        if len(parts) != 3 or parts[:2] != ["api", "lobbies"]:
            return self._send(404, {"error": "inconnu"})
        body = self._body()
        if not isinstance(body, dict):
            return self._send(400, {"error": "corps JSON invalide"})
        with _lock:
            l = _lobbies.get(parts[2])
            if l is None or not secrets.compare_digest(str(body.get("token", "")), l["token"]):
                return self._send(404, {"error": "lobby inconnu ou expiré"})
            try:
                l["players"] = max(1, min(l["max_players"], int(body.get("players", l["players"]))))
            except (TypeError, ValueError):
                pass
            l["last"] = time.time()
        self._send(200, {"ok": True})

    def do_DELETE(self):
        parts, q = self._route()
        if len(parts) != 3 or parts[:2] != ["api", "lobbies"]:
            return self._send(404, {"error": "inconnu"})
        token = (q.get("token") or [""])[0]
        with _lock:
            l = _lobbies.get(parts[2])
            if l is not None and secrets.compare_digest(token, l["token"]):
                del _lobbies[parts[2]]
                return self._send(200, {"ok": True})
        self._send(404, {"error": "lobby inconnu"})

    def do_OPTIONS(self):
        self.send_response(204)
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, PUT, DELETE, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type")
        self.end_headers()


def main():
    global TRUST_PROXY
    ap = argparse.ArgumentParser(description="Serveur maître de lobbys - Open World Médiéval")
    ap.add_argument("--host", default="0.0.0.0")
    ap.add_argument("--port", type=int, default=8787)
    ap.add_argument("--trust-proxy", action="store_true", help="faire confiance à X-Forwarded-For (derrière nginx, etc.)")
    args = ap.parse_args()
    TRUST_PROXY = args.trust_proxy
    srv = ThreadingHTTPServer((args.host, args.port), Handler)
    print(f"Serveur maître en écoute sur http://{args.host}:{args.port}  (Ctrl+C pour arrêter)")
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
