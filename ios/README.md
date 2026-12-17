# Laptop for iPhone

Laptop opens the TailRemote desktop with a native keyboard on demand. The viewer runs in WKWebView and handles pairing, streaming, and WebRTC input. No change to the Mac host or additional listener is needed.

| Portrait | iOS keyboard | Half-open |
| --- | --- | --- |
| ![Portrait simulator test](Previews/Portrait.png) | ![iOS keyboard](Previews/Laptop.png) | ![Simulated horizontal fold](Previews/SideSwipe.png) |

The simulator previews show the local input test log in the desktop area.

## Run on your iPhone

1. Start TailRemote on the Mac with Screen Recording and Accessibility enabled. Use Tailscale mode and copy the HTTPS viewer address from its menu.
2. Connect both devices to Tailscale. Use a tailnet access policy that restricts who can reach the host. The [host setup](../README.md#quick-start) covers HTTPS certificates and UDP requirements.
3. Open [Duo.xcodeproj](Duo.xcodeproj) in Xcode 27.3 or newer for fold support. Select the Duo target, choose your development team under Signing & Capabilities, and supply a unique bundle identifier if required. Choose your iPhone running iOS 17 or later and click Run.
4. Choose a verified computer under **On Tailscale**, or enter your Mac's address, such as `https://mac.example.ts.net:7443/`, and tap Connect. Complete any authentication requested by TailRemote. The controls appear when video starts.

Only enter a machine name you trust. Laptop allows HTTPS on port 7443 at a machine.tailnet.ts.net hostname and requires standard certificate validation. This name check alone cannot verify tailnet membership or ownership. Laptop relies on the Tailscale app, tailnet policy and TailRemote host for access control. It uses an ephemeral website data store and closes the viewer on backgrounding. Controller preferences persist. The system typing field displays its draft locally, so use the laptop keys for sensitive input.

## Finding computers

Open **Computer settings → Session → Change Mac** to see **On Tailscale**. Laptop checks for TailRemote when the picker appears or returns to the foreground. Tap the refresh arrow to check again. Only a tap starts a new connection. Automatic reconnection still uses the last working Mac.

After the first manual connection to a Mac built from this source, the picker requests `/api/laptop-hosts` from that Mac via Tailscale Serve. The Mac uses its local Tailscale client to return names and tailnet IPv4 addresses of computers on its own account. Direct connections, unknown devices and other accounts cannot use this endpoint. Laptop checks each candidate’s HTTPS `/api/device` response, rejects redirects and lists only computers identifying themselves as TailRemote. No admin key is needed.

For an older signed Mac host, the [optional discovery helper](Tools/README.md) adds the directory without replacing the app. Older hosts can still be selected. If the directory source is offline or does not implement the endpoint, Laptop checks the cached list and the saved Mac. **Forget saved Mac** also clears the directory. For a development install, seed or update the list from a paired Mac by running these commands from the repository root with the phone app closed. Substitute your device ID and bundle identifier.

```sh
directory=$(mktemp -d)
python3 ios/Tools/host_directory.py > "$directory/LaptopHosts.json" &&
xcrun devicectl device copy to --device "$DEVICE_ID" --domain-type appDataContainer \
  --domain-identifier local.tailremote.Duo --source "$directory/LaptopHosts.json" \
  --destination Documents/LaptopHosts.json
```

The development app imports the file on its next launch.

## Controls

- With the hinge horizontal and the iPhone partially open on iOS 27.1 or later, the desktop stays above the fold. The left keyboard supports taps and English swipes. The trackpad is on the right. Use the buttons below Settings and Mac to copy, paste, undo and redo on the Mac. Escape, Tab and modifiers sit above the letters. The arrow keys give way to word suggestions after a swipe. Taller layouts also show window controls and Spotlight. Swipe consecutive words for automatic spaces. Tap another suggestion to correct the last word or press Delete to undo it. Moving the pointer clears suggestions.
- Choose **Mac → Use iOS keyboard** for [Apple’s keyboard with dictation and the trackpad above it](Previews/Fold.png). Enable **Settings → Input → Laptop mode → Keyboard beside trackpad** to restore the side-by-side layout. The custom recognizer uses a [local English frequency list](Duo/English-LICENSE.txt), path alignment adapted from [JBoard](https://github.com/nkrsn/jboard/tree/39e0909624de31cbb456f2a9e099468529f67166), and 218,168 weighted word pairs from [SymSpell](Duo/JBoard-Notices.txt). The previous swiped word helps rank matches locally. Picking a different suggestion gives that word a boost on similar swipes, especially in the same phrase. Correction preferences clear when the app goes into the background or the keyboard is discarded. The recognizer writes no typing history to disk.
- Tap the white bar or the toolbar gear to open **Computer settings**. Choose desktop size and HiDPI, then **Create matching display**. This extends the Mac desktop. Move windows to it or open apps there. The target uses the visible desktop area, including only the upper screen in laptop mode. Tap **Use matching display** after changing the layout to resize the same virtual display. Select the physical monitor under **Mac displays** to return. Monitor resolution choices depend on the modes the Mac offers.
- In laptop mode the white bar disappears. Open settings with the gear to the left of the trackpad. Turn off **Black screen border** in Computer settings for an edge-to-edge view. Laptop remembers this choice across layouts.
- Portrait fills the viewing area. Move the pointer toward either edge to pan, or pinch to zoom. Landscape starts with the whole desktop in view.
- Swipe with three or four fingers on the desktop or trackpad. Swipe up for Mission Control, down for App Windows, left for the next Space and right for the previous Space. These use the standard macOS Control–arrow shortcuts. To pan a zoomed desktop with three fingers, enable **Computer settings → Input → Three fingers pan zoomed desktop**. Four fingers still trigger Mac shortcuts.
- **Computer settings → Input → Laptop mode → Keyboard colour** changes the [custom keycaps](Previews/KeyboardColour.png). Labels automatically switch between black and white. The Return key and active modifiers stay blue.
- **Computer settings → Input → Laptop mode → Bottom screen colour** changes the background behind the trackpad and custom keyboard. The iOS keyboard keeps its system appearance. Choose **Restore automatic background** to use the original material.
- **Computer settings → Input → Pointer size** scales the phone’s pointer from 100% to 300% in 25% steps. The default is 200%. The Mac’s own pointer stays unchanged.
- **Computer settings → Input → Mouse sensitivity** adjusts relative pointer movement and dragging from 25% to 300% on the desktop and laptop trackpad. The default is 100%. Scrolling, pinch zoom and direct touch keep their usual behavior.
- Use the desktop as a trackpad. Tap once to click, tap with two fingers to right-click, scroll with two fingers, or hold then move to drag. On the trackpad or desktop, tap once, touch again nearby and drag without lifting. Lift to release.
- Tap the floating keyboard button to type with the iOS system keyboard in portrait or [landscape](Previews/Landscape.png). Use the blue dismiss button outside laptop mode. Slide to Type, suggestions, autocorrection, keyboard languages, emoji and keyboard feedback follow your iPhone settings and availability for the selected keyboard.
- Use the toolbar above the keys for Escape, Tab, modifiers and the **Mac** menu. Tap Command followed by a letter for shortcuts. The Mac menu has window controls, editing commands and navigation. In compact laptop mode it also has Escape, Tab and modifiers.
- Laptop keeps recent text in an invisible iOS field to apply corrections at the Mac cursor. Changing the remote cursor with Laptop clears this context. Moving the cursor on the Mac itself is not detectable, so tap the remote field again before continuing. The Mac cannot tell the iPhone which fields are passwords.
- To dictate, focus the destination on the Mac. On the side-by-side keyboard, tap the mic next to Space and allow microphone and speech recognition access. Speech recognition runs on the iPhone and sends stable text to the Mac after a short delay. Return sends pending text and Enter. Tap the red Stop key to finish. With Apple’s keyboard, use its built-in microphone instead.
- While the viewer is active it repeats the video acknowledgement every 2.5 seconds to keep the Mac session alive. If video stalls, Laptop requests a fresh frame while keeping the original stream attached and the last picture visible. **Reduce video bandwidth** is on by default. It prefers H.264 on Auto and requests up to 30 fps, 1440 pixels per side and 5 Mbps. The Mac desktop mode stays the same. Turn it off in Computer settings to restore the viewer’s usual quality. When the decoder advances while the image is stalled, supported iPhones can decode H.264 frames independently using WebCodecs in a worker. The worker passes the encoded frames to the original receiver unchanged. For other codecs it can read a cloned track instead. The canvas takes over after drawing its first frame. The original element continues handling audio and input coordinates. The viewer still reconnects after actual transport loss. **Computer settings → Session → Current session** shows counts since the viewer loaded. Network interruptions count WebRTC disconnect or failure events. Video recovery attempts count repeated requests for fresh frames during a stall. Connection replacements include viewer reconnects and display changes that require a new peer. Reopening the viewer resets these counts.
- Use **Computer settings → Session → Restart video stream** for a manual restart.
- **Computer settings → Idle** offers a [flying toaster preview](Previews/Toasters.png) and two independent timeouts. The screensaver starts after two minutes and the display goes black after ten minutes, both measured from the last interaction. Choose Never to disable either timer. Tap to wake without clicking the Mac.
- **Keep screen awake** is on by default. At screen-off the animation stops, the view turns black and iOS Auto-Lock is allowed again. iOS determines when the phone physically locks. Blacking out the view does not lock the Mac or stop the stream. Lock your phone manually or leave Laptop to end the session. Turn it off to keep the phone’s usual Auto-Lock behavior.
- **Computer settings → Session → Current session → Recent connection events** shows up to 12 timestamps and event names cached on the phone across reconnects. It contains no host addresses, keystrokes or desktop images. If the WebKit viewer process stops, Laptop retries once and stops retrying if it fails again within 30 seconds.
- Leaving Laptop ends the session. Reopening automatically connects to the last Mac that displayed video. Laptop remembers the last working hostname and, if used successfully, its Tailscale IPv4 fallback. If MagicDNS fails, a temporary loopback-only tunnel connects WebKit to that one Mac on port 7443. WebKit still checks the original hostname and HTTPS certificate. Forgetting the Mac clears both addresses. Sign in again if the host requests it. Use **Change Mac** then **Forget saved Mac** to clear the saved address.

## Verification

Run from the repository root with the full Xcode developer directory selected.

```sh
node --test tests/*.test.mjs ios/Tests/*.test.mjs
swiftc ios/Duo/HostDirectory.swift ios/Duo/MacAction.swift ios/Duo/IdleSchedule.swift ios/Duo/Endpoint.swift ios/Duo/DesktopSize.swift ios/Duo/KeyboardEdit.swift ios/Duo/SwipeMatcher.swift ios/Duo/LiveTranscript.swift ios/Tests/main.swift -o /tmp/duo-endpoint && /tmp/duo-endpoint
swiftc -O ios/Duo/SwipeMatcher.swift ios/Tests/SwipeBenchmark/main.swift -o /tmp/duo-swipe && /tmp/duo-swipe
xcodebuild -project ios/Duo.xcodeproj -scheme Duo -configuration Release \
  -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

TailRemote refuses a self-connection from the same Mac. To exercise the WebKit bridge independently, boot a simulator, then run the following with one simulator booted.

```sh
xcodebuild -project ios/Duo.xcodeproj -scheme Duo -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/DuoBuild build
xcrun simctl install booted /tmp/DuoBuild/Build/Products/Debug-iphonesimulator/Duo.app
container=$(xcrun simctl get_app_container booted local.tailremote.Duo data)
python3 ios/Tests/fixture.py > "$container/Documents/fixture.html"
SIMCTL_CHILD_DUO_HOST=demo.test.ts.net SIMCTL_CHILD_DUO_FIXTURE=1 \
  xcrun simctl launch --terminate-running-process booted local.tailremote.Duo
```

The simulator-only Debug fixture connects two local WebRTC peers. One streams moving canvas video to the viewer. The other uses the repository's input handlers and packet encoder to return input over an ordered data channel. The receiver displays **PASS** after it verifies Shift+A down and up, a Unicode greeting right-button down and up, a left-button drag, scrolling, Escape, Return, Shift–backtick, Command–Space and Command–Tab, then all six Mac window shortcuts in order (53 packets total). The green bar shows incoming video. Use the pad and keys to see additional packets in the log. Append `-previewFold` to the simulator launch command to simulate a horizontal fold. Launch normally to leave the fixture.

After **PASS**, tap once and immediately drag on the second touch. Check that the log shows one `↓ button 0`, then `Pointer moved`, then one `↑ button 0` on release. An extra click before the drag can cause macOS to interpret the press as a double-click. Repeat on the separate trackpad using `-previewFold`. Two taps without movement should still send two clicks.

For end-to-end verification, use a separate iPhone and a blank text document on the Mac. Check live video, single and double clicks, dragging the window by its title bar, drag selection, two-finger scrolling, Command+A, composed text, rotation, and disconnect on backgrounding. Check that connecting fails when Tailscale is disconnected. The fixture does not exercise the tailnet, physical device decoding, or macOS event injection.

Use `fixture.py --display-stall` to simulate two H.264 display stalls under active and passive viewing, checking that a fresh view presents frames without closing the original stream or input channel. Use `fixture.py --long-freeze` to stop the sender for 12 seconds during pointer activity and verify video resumes on the same WebRTC peer. Use `fixture.py --heartbeat` to verify three video acknowledgements arrive over the reliable channel. Use `fixture.py --stall` to pause WebKit playback or `fixture.py --freeze` to detach the sending video track while input stays connected. The simulator reports recovery after receiving a keyframe request and presenting video again.
