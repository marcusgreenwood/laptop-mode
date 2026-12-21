#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
umask 077
phone=${1:?Supply the paired iPhone device identifier}
ts=${TAILSCALE:-/Applications/Tailscale.app/Contents/MacOS/Tailscale}
# Avoid silently upgrading an old request for a view-only pairing.
if [[ ${2:-} == --ask ]]; then
  echo "Pairing now grants automatic control and Mac tools. Run with a phone ID and optional name." >&2
  exit 2
fi
name=${2:-}
if [[ $name == --remember-control ]]; then name=${3:-}; fi
target=.build/control-pair.json
if [[ -n $name ]]; then
  [[ $name =~ ^[A-Za-z0-9_-]{1,32}$ && $(printf '%s' "$name" | tr '[:upper:]' '[:lower:]') != iphone ]] || exit 2
  mkdir -p .build/phones
  target=".build/phones/$name.json"
  if [[ -e $target ]]; then echo "Name already paired. Revoke it first." >&2; exit 2; fi
fi
file=$(mktemp .build/pair.XXXXXXXX)
trap 'unlink "$file"; if [[ -f "$file.digest" ]]; then unlink "$file.digest"; fi' EXIT
"$ts" status --json | python3 -c '
import json, sys, pathlib, ipaddress, hashlib, secrets, base64
device = json.load(sys.stdin)["Self"]
ip = next(ip for ip in device["TailscaleIPs"] if ipaddress.ip_address(ip) in ipaddress.ip_network("100.64.0.0/10"))
host = device["DNSName"].rstrip(".")
if not host.endswith(".ts.net"): sys.exit("Missing Tailscale DNS name")
secret = pathlib.Path(".build/pair.key").read_bytes()
token = secrets.token_hex(32)
digest = hashlib.sha256(secret + token.encode()).digest()
pathlib.Path(sys.argv[1]).write_text(json.dumps(dict(verifier=base64.b64encode(digest).decode())))
print(json.dumps(dict(host=host,ip=ip,token=token,display="main")))
' "$file.digest" > "$file"
xcrun devicectl device copy to --device "$phone" --domain-type appDataContainer --domain-identifier local.tailremote.Duo --source "$PWD/$file" --destination Documents/LaptopPair.json
mv "$file.digest" "$target"
echo "Restart Laptop Lab Host to activate this iPhone pairing."
