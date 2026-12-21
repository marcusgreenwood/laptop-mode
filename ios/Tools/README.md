# Laptop Mode discovery helper

This optional per-user service provides discovery and the Actions endpoint on the native host’s private HTTPS port.

The helper binds to IPv4 loopback on port 17582. The private Tailscale Serve route forwards the directory path on the existing viewer port. The handler checks the Serve identity and the source device against the Mac’s current Tailscale account, excludes Funnel traffic and returns only desktop hostnames and Tailscale IPv4 addresses. Laptop Mode checks each candidate over HTTPS before showing it. As with other localhost backends, this assumes trusted software on the Mac.

## Install

From the repository root, check `/Applications/Tailscale.app/Contents/MacOS/Tailscale serve status`. Confirm that HTTPS port 8443 serves the viewer privately and the directory path is unused. The helper uses the system Python 3 provided with Xcode Command Line Tools.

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
    /Applications/Tailscale.app/Contents/MacOS/Tailscale serve --bg --https=8443 --set-path=/api/laptop-hosts http://127.0.0.1:17582
)
```

The service starts when you sign in. Connect once to this Mac using [Laptop Mode](../README.md), then open **Computer settings → Session → Change Mac**. The picker fetches the current account list each time it opens or refreshes. If the source Mac is asleep the picker can still check previously known hosts.

## Disable

Remove only the discovery path before stopping the helper. The main remote desktop uses the same HTTPS port.

```sh
/Applications/Tailscale.app/Contents/MacOS/Tailscale serve --https=8443 --set-path=/api/laptop-hosts off
launchctl bootout "gui/$(id -u)/local.tailremote.laptop-discovery"
```

Move `~/Library/LaunchAgents/local.tailremote.laptop-discovery.plist` and `~/Library/Application Support/Laptop Discovery` to the Trash to remove the login item and helper files.

## Laptop Mode Actions

Laptop Mode Actions uses the same private Tailscale Serve route as discovery. Only POST requests with a separate per-Mac pairing token, a matching Tailscale identity and an account-owned device address can submit instructions or see results. Browser-origin and Funnel requests are rejected. Keep the pairing file private. No desk control is enabled for a discovery-only installation.

Install discovery first. This integration was tested on Apple Silicon with [DeskDive v0.3.0](https://github.com/lymvista/DeskDive/releases/tag/v0.3.0) and the ChatGPT desktop app's bundled Codex CLI. Check that `codex login status` reports ChatGPT. The bridge starts a temporary Codex app-server session with a read-only sandbox, shell tools disabled and DeskDive connected over standard input/output. It uses the local sign-in and does not copy account credentials to the phone. It does not change your normal Codex configuration. Account usage limits apply. The app-server protocol can change between CLI releases.

Verify the binary against the release digest and run `deskdive doctor --json`. Follow [DeskDive's macOS guidance](https://github.com/lymvista/DeskDive/blob/v0.3.0/docs/macos.md) for Screen Recording and Accessibility if requested. In the repository root, set `DESKDIVE` to the verified executable path and `DEVICE` to the paired iPhone's device identifier. Install Laptop Mode first. The following creates a new pairing only if none exists.

```sh
(
    set -eu
    umask 077
    dest="$HOME/Library/Application Support/Laptop Discovery"
    test ! -e "$dest/DeskDivePair.json"
    install -m 700 "$DESKDIVE" "$dest/deskdive"
    install -m 600 ios/Tools/desk_dive.py "$dest/desk_dive.py"
    install -m 600 ios/Tools/host_directory.py "$dest/host_directory.py"
    python3 -B ios/Tools/host_directory.py | python3 -I -c 'import json,secrets,sys; print(json.dumps(dict(host=json.load(sys.stdin)["source"], token=secrets.token_hex(32))))' > "$dest/DeskDivePair.json"
    xcrun devicectl device copy to --device "$DEVICE" --domain-type appDataContainer \
        --domain-identifier local.tailremote.Duo --source "$dest/DeskDivePair.json" \
        --destination Documents/DeskDivePair.json
    launchctl kickstart -k "gui/$(id -u)/local.tailremote.laptop-discovery"
)
```

Replace the bundle identifier if you use a different signing configuration. Connect once to the paired Mac to import the pairing into protected app storage excluded from backups. To revoke access, stop any active task, remove the pairing file from the helper directory and restart the helper. Discovery remains available.

Use a status-only test such as “Call session_status once without viewing or changing the desktop.” The paired phone sends runTask for voice actions and typed tasks. This grants session status, desktop control, up to 32 screenshots and session stop for that single task. The grant expires on completion, Stop or the five-minute timeout. The legacy run operation still prompts for approval. On macOS, permissions may be attributed to the bundled Codex CLI when run through the helper. Check Accessibility, Input Monitoring and Screen Recording for that entry if desktop control is unavailable. The helper keeps the last result in memory until the next run or restart. It does not log prompt text. ChatGPT account data settings still apply.

### Optional Benson engine

Laptop Mode can use [Benson](https://github.com/kenveroworks/benson/tree/14f4ebab633523fc5683f3ef3194dd32e26f0792) as the desktop controller for the same signed-in Codex session. The standalone Benson voice app and a separate model API key are unnecessary. On a Mac already paired for Actions, install the optional executable and keep its license.

```sh
(
    set -eu
    dest="$HOME/Library/Application Support/Laptop Discovery"
    test -f "$dest/DeskDivePair.json"
    src=$(mktemp -d)
    git clone https://github.com/kenveroworks/benson.git "$src"
    cd "$src"
    git checkout --detach 14f4ebab633523fc5683f3ef3194dd32e26f0792
    swift build --product Jarvis
    install -m 700 "$(swift build --show-bin-path)/Jarvis" "$dest/benson"
    install -m 600 LICENSE "$dest/Benson-LICENSE"
)
```

Use the updated Laptop Mode helper from this checkout. On the phone, enable **Computer settings → Session → Use Benson for Actions**. Turn it off to return to the standard controller. This preference applies to all Macs on the phone. If a Mac lacks Benson, the app stops before sending an instruction.

The paired runBenson operation allows Codex to read the frontmost app's accessibility context, request screenshots, launch apps, click, type, scroll and use hotkeys for one task. The five-minute timeout, Stop control and 32-screenshot limit apply. The accessibility context can include private text even without an image. Web search, URL tools and text-based clicks that could invoke another visual provider are excluded. Benson has its own safety checks. Do not assume it supports all of the standard controller's safeguards or gestures.
