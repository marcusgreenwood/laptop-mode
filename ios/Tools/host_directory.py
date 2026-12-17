"""Generate an account-scoped Laptop directory from the local Tailscale client."""
import ipaddress
import json
import os
import re
import subprocess
import sys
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

    def do_GET(self):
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
            body = json.dumps(directory(state), separators=(",", ":")).encode()
        except (KeyError, ValueError, OSError, subprocess.SubprocessError):
            self.send_error(503)
            return
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


if __name__ == "__main__":
    if sys.argv[1:] == ["--serve"]:
        with ThreadingHTTPServer(("127.0.0.1", 17582), Handler) as server:
            server.serve_forever()
    else:
        print(json.dumps(directory(status()), separators=(",", ":")))
