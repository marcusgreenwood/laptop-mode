"""Generate an account-scoped Laptop directory from the local Tailscale client."""
import ipaddress
import json
import os
import re
import subprocess
import sys
import secrets
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

CLI = "/Applications/Tailscale.app/Contents/MacOS/Tailscale"
TAILNET = ipaddress.ip_network("100.64.0.0/10")


def status():
    result = subprocess.check_output([CLI, "status", "--json"], timeout=4,
                                     env=dict(os.environ, TERM="dumb"))
    return json.loads(result)


def directory(state):
    me = state["Self"]
    owner = me["UserID"]
    if not owner or state["BackendState"] != "Running":
        raise ValueError("Tailscale is not connected to a user account")
    source = me["DNSName"].lower().rstrip(".")
    suffix = state["CurrentTailnet"]["MagicDNSSuffix"].lower()
    computers = {}
    for node in [me, *state.get("Peer", {}).values()]:
        if node.get("UserID") != owner or node.get("OS") not in ("macOS", "windows", "linux"):
            continue
        name = node.get("DNSName", "").lower().rstrip(".")
        if not re.fullmatch(r"[a-z0-9-]+\." + re.escape(suffix), name):
            continue
        for address in node.get("TailscaleIPs") or []:
            if ipaddress.ip_address(address) in TAILNET:
                computers[name] = address
                break
    if source not in computers:
        raise ValueError("Missing Tailscale address for this Mac")
    return {"source": source, "computers": computers}


def authorized(state, login, address):
    me = state["Self"]
    owner = me["UserID"]
    expected = state.get("User", {}).get(str(owner), {}).get("LoginName")
    if not owner or not expected or login != expected:
        return False
    return any(node.get("UserID") == owner and address in (node.get("TailscaleIPs") or [])
               for node in [me, *state.get("Peer", {}).values()])


class Handler(BaseHTTPRequestHandler):
    def setup(self):
        super().setup()
        self.connection.settimeout(5)

    def log_message(self, *args):
        # Request headers and device names stay out of logs.
        pass

    def authenticate(self):
        # Serve strips the mount prefix. Serve alone supplies the identity
        # headers; the helper listens exclusively on IPv4 loopback.
        if self.path not in ("/", "/api/laptop-hosts"):
            self.send_error(404)
            return
        logins = self.headers.get_all("Tailscale-User-Login", [])
        forwarded = self.headers.get_all("X-Forwarded-For", [])
        if ("Tailscale-Funnel-Request" in self.headers or len(logins) != 1
                or len(forwarded) != 1):
            self.send_error(403)
            return
        client = forwarded[0].split(",")[-1].strip()
        try:
            state = status()
            if not authorized(state, logins[0], client):
                self.send_error(403)
                return
            return state
        except (KeyError, ValueError, OSError, subprocess.SubprocessError):
            self.send_error(503)

    def do_GET(self):
        state = self.authenticate()
        if state:
            try:
                self.reply(directory(state))
            except (KeyError, ValueError):
                self.send_error(503)

    def do_POST(self):
        # The optional control channel also requires a per-install secret.
        # Never accept a browser request or fall back to Tailscale identity alone.
        if (not session or "Origin" in self.headers or "Transfer-Encoding" in self.headers
                or self.headers.get("Content-Type") != "application/json"):
            self.send_error(403)
            return
        try:
            length = int(self.headers["Content-Length"] or "0")
            if not 1 <= length <= 16384:
                raise ValueError()
            pair = json.loads(desk_dive.PAIR.read_text())
            supplied = self.headers.get_all("X-Laptop-DeskDive", [])
            if (len(supplied) != 1 or len(pair["token"]) != 64
                    or not secrets.compare_digest(supplied[0], pair["token"])):
                self.send_error(403)
                return
            state = self.authenticate()
            if not state:
                return
            if pair["host"] != state["Self"]["DNSName"].lower().rstrip("."):
                self.send_error(403)
                return
            data = json.loads(self.rfile.read(length))
            if not isinstance(data, dict):
                raise ValueError()
            self.reply(session.handle(data))
        except (TypeError, ValueError, KeyError):
            self.send_error(400)
        except OSError:
            self.send_error(503)

    def reply(self, obj):
        body = json.dumps(obj, separators=(",", ":")).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


session = None

if __name__ == "__main__":
    if sys.argv[1:] == ["--serve"]:
        # -I excludes the script path. Load only the sibling module in the
        # private installation directory, and only when explicitly paired.
        from pathlib import Path
        root = Path(__file__).resolve().parent
        if (root / "DeskDivePair.json").is_file() and (root / "desk_dive.py").is_file():
            sys.path.insert(0, str(root))
            import desk_dive
            session = desk_dive.Session()
        with ThreadingHTTPServer(("127.0.0.1", 17582), Handler) as server:
            server.serve_forever()
    else:
        print(json.dumps(directory(status()), separators=(",", ":")))
