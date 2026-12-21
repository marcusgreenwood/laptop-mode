<div align="center">
  <img src="site/assets/icon.png" width="100" height="100" alt="">
  <h1>Laptop Mode</h1>
  <p><strong>Use your Mac from your iPhone, with a keyboard and trackpad that fit in your pocket.</strong></p>
  <p><a href="https://laptopmode.ubio.dev/">Website</a> · <a href="https://laptopmode.ubio.dev/downloads/Laptop-Mode-Host-1.0.zip">Download Mac host</a> · <a href="#build-from-source">Build from source</a> · <a href="https://laptopmode.ubio.dev/support.html">Support</a></p>
</div>

Laptop Mode streams your own Mac desktop over WebRTC. Pair once over a private Tailscale network, then open an app from the Dock, scroll through a document or finish a message. On a supported folding phone, the desktop sits above the hinge and the keyboard and trackpad sit below it.

## Try it

**Already have the iPhone preview?** [Download Laptop Mode Host 1.0](https://laptopmode.ubio.dev/downloads/Laptop-Mode-Host-1.0.zip) for Apple silicon running macOS 14 or later. Unzip it, move the app to Applications and open it. The download is signed by UBIO Limited and notarised by Apple. Follow [Connect your devices](#connect-your-devices) below.

**Want to try the controls without a Mac connection?** Build the iPhone app in Simulator, then choose **Try the offline demo**. Swipe a word into the scratchpad, slide on the trackpad to move the pointer and tap to change the sky.

<p align="center">
  <img src="release/screenshots/duo-practice.jpg" width="570" alt="Laptop Mode offline demo on a wide screen with the keyboard and trackpad below the scratchpad">
</p>

## What you can do

| Feature | Try this |
| --- | --- |
| Trackpad | Tap with two fingers to right-click, scroll with two fingers and swipe up with three for Mission Control. |
| Dock | Hold a mirrored Dock icon for an iPhone menu with windows and commands. |
| Display | Match the desktop to the phone or choose a size. Reconnect at the same zoom and position. |
| Workspace | Pin app-specific commands, customise shortcuts and move the floating keyboard. |
| Typing | Swipe English words, dictate or send text with Siri. Siri typing also presses Return, so check the focused field first. |
| Mac tools | Transfer files, exchange clipboard text or send a photo to Downloads. |
| Personalisation | Adjust the keyboard, pointer and border, or pick a retro screensaver. |

See the [iPhone guide](ios/README.md) for gestures, Watch controls, widgets, voice apps and optional Actions.

## Build from source

Use a Mac with full Xcode installed. The current project is built with Xcode 27.3. Install the iOS and watchOS platform components in Xcode. Use iOS 17 or later on the phone. The live connection also needs [Tailscale](https://tailscale.com/download) on both devices.

```sh
git clone https://github.com/marcusgreenwood/laptop-mode.git
cd laptop-mode
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
```

Run the remaining commands from the repository root. If you open another Terminal window, set `DEVELOPER_DIR` there too.

### 1. Build the iPhone app

Stage the pinned WebRTC framework. The script verifies its SHA-256 digest before unpacking it into `laptop-host/.build`. The Mac build also performs this step.

```sh
(cd laptop-host && source ./framework.sh)
open ios/Duo.xcodeproj
```

Select the **Duo** scheme and an iPhone simulator, then press **⌘R**. No Apple signing account is needed for the simulator. To compile without opening Xcode, run this instead.

```sh
xcodebuild -project ios/Duo.xcodeproj -scheme Duo -configuration Debug \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

For a physical phone, select your development team and set a unique base bundle ID in the ignored file `ios/Signing.local.xcconfig`. Replace both example values. The widget, Watch app and shared Keychain group use this base automatically.

```xcconfig
DEVELOPMENT_TEAM = YOURTEAMID
LAPTOP_BUNDLE_ID = com.example.yourname.LaptopMode
```

Choose your unlocked iPhone in Xcode, enable Developer Mode if prompted and press **⌘R**. Keep the same team and identifier across updates to retain access to saved pairings.

### 2. Build the Mac host

Skip this step if you installed the [signed download](https://laptopmode.ubio.dev/downloads/Laptop-Mode-Host-1.0.zip). Quit any running host first.

```sh
./macos/laptop-mode doctor
./macos/laptop-mode install --without-voice
open "laptop-host/.build/Laptop Lab Host.app"
```

The local host keeps pairing data beside the app in `laptop-host/.build`. Leave the folder in place and keep it private. The downloaded host stores its separate pairings in `~/Library/Application Support/Laptop Mode Host`. Switching between them requires a new pairing. Run one host at a time.

For optional microphone streaming, run `./macos/laptop-mode install-voice` and restart after installing BlackHole 2ch. See [Mac installation](macos/README.md) and [the optional helper](ios/Tools/README.md) for details.

## Connect your devices

1. Grant the Mac host **Screen Recording** and **Accessibility** under System Settings → Privacy & Security. Quit and reopen the host.
2. Connect both devices to the same private Tailscale network. Enable MagicDNS and HTTPS certificates. Limit access to trusted devices and allow WebRTC UDP traffic. Keep Funnel off.
3. Check the existing routes in Terminal.

```sh
/Applications/Tailscale.app/Contents/MacOS/Tailscale serve status
```

If HTTPS 8443 already points to `127.0.0.1:17643`, continue to pairing. If another app uses that port, resolve the conflict first. On a free port, run the following command.

```sh
/Applications/Tailscale.app/Contents/MacOS/Tailscale serve --bg --https=8443 http://127.0.0.1:17643
```

4. Click the laptop icon in the Mac menu bar and choose **Pair iPhone**. Keep this window open.
5. Tap **Add computer** on iPhone. Scan the QR code or enter the full Mac address and six digits. Check the name and tap **Pair and connect**.
6. Open a blank note and try typing. A blank screen usually points to Screen Recording access or network connectivity. If video works but clicks do nothing, check Accessibility.

Each paired phone can control your Mac. Codes expire after two minutes, five failed attempts or one successful use. Remove access under **Paired phones → Revoke** on the Mac. See [networking](docs/TAILSCALE.md), [host controls](laptop-host/README.md) and [privacy](https://laptopmode.ubio.dev/privacy.html).

## Test a change

```sh
python3 -m unittest discover -s ios/Tests -p 'test_*.py'
swiftc laptop-host/Host/ControlPair.swift laptop-host/Bench/ControlPairTests.swift \
  -o /tmp/laptop-mode-pair-tests
/tmp/laptop-mode-pair-tests
```

These tests use temporary credentials. The [iPhone verification guide](ios/README.md#verification) covers input, keyboard and display behaviour. Include your device, OS version, steps and expected result in a bug report. Never post pairing codes, tokens, private hostnames or desktop screenshots containing personal information.

## Project map

| Directory | Contents |
| --- | --- |
| [ios/Duo](ios/Duo) | SwiftUI client, trackpad, keyboard and Siri integration |
| [ios/Island](ios/Island) and [ios/Watch](ios/Watch) | Live Activities, widgets and Watch companion |
| [laptop-host/Core](laptop-host/Core) | Shared signalling and WebRTC code |
| [laptop-host/Host](laptop-host/Host) | Mac menu bar app, pairing, capture and input |
| [ios/Tools](ios/Tools) | Optional discovery and Actions helper |
| [site](site) | Public website |

## Licence and credits

Laptop Mode began in [LewisOrton’s TailRemote repository](https://github.com/LewisOrton/tailremote). The current project uses the native Swift Mac host. The historical browser viewer and other server targets have been retired.

Distributed under the [GNU Affero General Public License v3](LICENSE). See the [third-party notices](THIRD_PARTY_LICENSES.md), [WebRTC licence](laptop-host/WebRTC-LICENSE.txt), [keyboard credits](ios/Duo/JBoard-Notices.txt) and [English vocabulary licence](ios/Duo/English-LICENSE.txt). Laptop Mode is independent of Apple and Tailscale.
