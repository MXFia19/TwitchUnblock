"""Deux serveurs locaux pour ProxyTokenTests.swift.

« home » joue le Worker personnel ; « elsewhere », un autre serveur, qui note
tout ce qu'il reçoit (GET /seen). Écrit leurs ports dans le fichier donné.
"""
import json
import os
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlsplit

seen = []
ports = {}


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, code, body=b"", headers=None):
        self.send_response(code)
        for name, value in (headers or {}).items():
            self.send_header(name, value)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def token(self, value):
        body = {"tu": value, "tuExp": int((time.time() + 86400) * 1000)}
        self.reply(200, json.dumps(body).encode())

    def do_GET(self):
        parts = urlsplit(self.path)
        home = self.server.server_address[1] == ports["home"]
        if not home:
            if parts.path == "/seen":
                return self.reply(200, json.dumps(seen).encode())
            seen.append(self.path + "\n" + str(self.headers))
        elif parts.path.startswith("/moved/"):
            # Recopie toute l'adresse, paramètres compris.
            return self.reply(307, headers={"Location": f"http://127.0.0.1:{ports['elsewhere']}{self.path}"})
        elif parts.path.startswith("/inside/"):
            return self.reply(302, headers={"Location": self.path.replace("/inside/", "/plain/", 1)})
        if parts.path.endswith("/api/token"):
            return self.token("home-token" if home else "elsewhere-token")
        if parts.path.endswith("/api/proxy"):
            return self.reply(200, b"#EXTM3U\n")
        self.reply(404)


servers = {name: ThreadingHTTPServer(("127.0.0.1", 0), Handler) for name in ("home", "elsewhere")}
ports.update({name: server.server_address[1] for name, server in servers.items()})
threading.Thread(target=servers["elsewhere"].serve_forever, daemon=True).start()
with open(sys.argv[1] + ".tmp", "w") as f:
    f.write(f"{ports['home']} {ports['elsewhere']}")
os.replace(sys.argv[1] + ".tmp", sys.argv[1])
servers["home"].serve_forever()
