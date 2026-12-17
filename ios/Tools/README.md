# Laptop discovery helper

This optional per-user Mac service supplies the same account directory as the modified TailRemote Mac host. Use it with the vendor-signed app if your version lacks `/api/laptop-hosts`. A Mac built from this repository provides the endpoint itself.

The helper binds to IPv4 loopback on port 17582. The private Tailscale Serve route forwards the directory path on the existing TailRemote port. The handler checks the Serve identity and the source device against the Mac’s current Tailscale account, excludes Funnel traffic and returns only desktop hostnames and Tailscale IPv4 addresses. Laptop checks each candidate over HTTPS before showing it. As with other localhost backends, this assumes trusted software on the Mac.

## Install

From the repository root, check `/Applications/Tailscale.app/Contents/MacOS/Tailscale serve status`. Confirm that HTTPS port 7443 serves TailRemote privately and the directory path is unused. The helper uses the system Python 3 provided with Xcode Command Line Tools.

```sh
(
    set -eu
    umask 077
    label=local.tailremote.laptop-discovery
    dest="$HOME/Library/Application Support/Laptop Discovery"
    plist="$HOME/Library/LaunchAgents/$label.plist"
    mkdir -p "$dest" "$HOME/Library/LaunchAgents"
    install -m 600 ios/Tools/host_directory.py "$dest/host_directory.py"
    install -m 600 "ios/Tools/$label.plist" "$plist"
    plutil -replace WorkingDirectory -string "$HOME" "$plist"
    launchctl bootstrap "gui/$(id -u)" "$plist"
    curl -sS -o /dev/null -w '%{http_code}\n' --retry 3 --retry-connrefused http://127.0.0.1:17582/ | grep -x 403
    /Applications/Tailscale.app/Contents/MacOS/Tailscale serve --bg --https=7443 --set-path=/api/laptop-hosts http://127.0.0.1:17582
)
```

The service starts when you sign in. Connect once to this Mac using [Laptop](../README.md), then open **Computer settings → Session → Change Mac**. The picker fetches the current account list each time it opens or refreshes. If the source Mac is asleep the picker can still check previously known hosts.

## Disable

Remove only the discovery path before stopping the helper. The main remote desktop uses the same HTTPS port.

```sh
/Applications/Tailscale.app/Contents/MacOS/Tailscale serve --https=7443 --set-path=/api/laptop-hosts off
launchctl bootout "gui/$(id -u)/local.tailremote.laptop-discovery"
```

Move `~/Library/LaunchAgents/local.tailremote.laptop-discovery.plist` and `~/Library/Application Support/Laptop Discovery` to the Trash to remove the login item and helper files.
