# Laptop Mode for iPhone

Laptop Mode connects to a [paired native Mac host](../laptop-host/README.md) over WebRTC.

Before the first Xcode build, run `(cd laptop-host && source ./framework.sh)` from the repository root to stage the pinned WebRTC framework. See its [licence](../laptop-host/WebRTC-LICENSE.txt).

| Portrait | iOS keyboard | Half-open |
| --- | --- | --- |
| ![Portrait simulator test](Previews/Portrait.png) | ![iOS keyboard](Previews/Laptop.png) | ![Simulated horizontal fold](Previews/SideSwipe.png) |

The simulator previews show the local input test log in the desktop area.

## Try it offline

Run the Duo scheme in Simulator and choose **Try the offline demo** on the connection screen. Type or swipe into the scratchpad and tap the trackpad to change the sky. **Reset** clears the draft. **Done** returns to connection setup. The [local Mac installer](../macos/README.md) is only needed for live sessions.

## Run on your iPhone

1. Start the host on the Mac with Screen Recording and Accessibility enabled.
2. Connect both devices to Tailscale. Use a tailnet access policy that restricts who can reach the host. The [host setup](../docs/TAILSCALE.md) covers HTTPS certificates and UDP requirements.
3. Open [Duo.xcodeproj](Duo.xcodeproj) in Xcode 27.3 or newer for fold support. Set DEVELOPMENT_TEAM and LAPTOP_BUNDLE_ID in the ignored Signing.local.xcconfig as shown in the root README. Choose your iPhone running iOS 17 or later and click Run.
4. Follow the [pairing instructions](../laptop-host/README.md), then select the paired Mac or enter its full machine.tailnet.ts.net name.

Use only trusted, paired hosts. The app checks the HTTPS certificate on port 8443.

## Finding computers

Open **Computer settings → Session → Change Mac** to see **On Tailscale**. Laptop Mode checks for compatible computers when the picker appears or returns to the foreground. Tap the refresh arrow to check again. Only a tap starts a new connection. Automatic reconnection still uses the last working Mac.

The [optional helper](Tools/README.md) supplies candidate names over /api/laptop-hosts. The app verifies paired Macs with authenticated requests to /v1/identify.

If the directory source is offline or does not implement the endpoint, Laptop Mode checks the cached list and the saved Mac. **Forget saved Mac** also clears the directory. For a development install, seed or update the list from a paired Mac by running these commands from the repository root with the phone app closed. Substitute your device ID and bundle identifier.

```sh
directory=$(mktemp -d)
python3 ios/Tools/host_directory.py > "$directory/LaptopHosts.json" &&
xcrun devicectl device copy to --device "$DEVICE_ID" --domain-type appDataContainer \
  --domain-identifier local.tailremote.Duo --source "$directory/LaptopHosts.json" \
  --destination Documents/LaptopHosts.json
```

The development app imports the file on its next launch.

## Mac Dock

Laptop Mode places the mirrored Mac Dock immediately below the hinge, above the keyboard and trackpad. When unfolded, the Dock appears below the desktop and moves above the keyboard when you type. Swipe for more items. Tap to click the corresponding item on the Mac. Hold an icon for an iPhone-only menu of available windows and actions. The Mac desktop stays clear. Custom commands supplied exclusively by the native Dock may be unavailable. Dots indicate running apps.

Under **Computer settings → Display → Show Mac Dock**, choose **Always**, **Laptop Mode only** or **Never**. The old on setting becomes Always and off becomes Never.

## Session and input updates

- Pin a computer with the star. The displayed time measures a full HTTPS probe including setup. Previously used and pinned computers can also appear as unreachable. Forgetting the saved Mac clears favourites and connection dates. Remove native credentials separately under **Laptop Host pairing** and revoke them on the Mac.
- **Session** can require Face ID or the device passcode on return. It also offers a metered network and Low Power Mode option for Laptop Host.
- On **Laptop Host**, open **Session → Mac tools**. See the [native host guide](../laptop-host/README.md#mac-tools-and-privacy) for pairing, app launch, clipboard, file transfer, privacy and window layouts.
- **Input → Two-finger scroll speed** adjusts scrolling from 25% to 250% independently of pointer speed. At 100%, swiping across most of the native trackpad scrolls about one desktop height. Swiping directly on the desktop follows its displayed scale, including pinch zoom.
- In **Input**, enable haptic clicks, pointer acceleration with slower drags or momentum on the native trackpad. Set Command shortcuts using space-separated letters, such as `S F +P` for ⌘S, ⌘F and ⇧⌘P. Use **Mac → Shortcuts** to run one or show the row where available. Back restores the standard keys.
- The Actions panel has reusable templates and up to ten recent prompts for this connection. Choose one to edit before running. Closing the connection clears that history.

## Workspace

Use Laptop Host with a paired iPhone. Tap the sliders beside Settings in a full-screen session or choose **Mac → Workspace** in Laptop Mode. Open **Settings → Session → Workspace** to change preferences. Settings such as automatic keyboard, focus zoom, Watch control and history start off.

- **App toolbar** follows the frontmost Mac application. Use Arrange to move or delete keys. Search for an enabled menu item to run it or pin it to that app. Apps that build menus only on demand may expose fewer commands. Record keys lets you build a sequence of up to twelve chords. Each step checks the target app again.
- **Floating keyboard and pad** switches between letters and pointer control. Move it by its handle. Lock drag holds the button until the next tap. You can also turn on drag lock for long presses. The physical input option supports common keyboard and mouse controls with the system keyboard hidden.
- **Layouts** can restore the viewport, pointer size, keyboard and toolbar per app. Automatic letter layouts cover QWERTY, QWERTZ and AZERTY. Autofocus features depend on the Mac app exposing an accessible text field. High-resolution zoom requests up to 3840 pixels on the long edge of the full display, subject to source resolution, bandwidth and power management.
- **Agent mode** sends text or reviewed dictation to the current composer. Leave Read replies after typing on to see the response. Action completion notices rely on the phone being able to poll the task. iOS can suspend this for long-running tasks.
- **Mac tools** includes Camera to Mac and optional clipboard history. Photos and short movies share the 4 MB transfer limit. Dictation history stores the last 100 entries on this iPhone when enabled.
- **Widgets and Control Centre** use the last connected Mac. Power controls require a paired phone and a reachable Mac. Wake requests display activity on a running host. The battery is the last reported value. Set a favourite instruction in Workspace before adding the favourite button.
- **Apple Watch** needs an active iPhone session with Watch control enabled. Request a still frame, dictate an Action, or use playback shortcuts when Music or Spotify is foremost.
- **Mac unlock** is optional. Use only with a trusted, paired host. The iPhone requires biometric authentication to release a saved Mac password to the Mac host. The host accepts it only if macOS exposes the focused secure field of the system login window in the locked console session. If that field is unavailable, unlock locally. It cannot unlock FileVault at boot.

## Controls

- Switching apps disconnects the Mac in the background. The iOS app switcher can show the last visible screen, including private content. Laptop Mode holds one preview in memory during reconnection and clears it when video resumes, the connection fails, or you switch Macs. An animated edge indicates reconnection. The centre stays clear for the first four seconds, then shows Reconnecting and offers Change Mac. The protected return mode skips the preview.
- On iOS 27.1 or later, a partial fold activates laptop mode and locks the screen orientation until you unfold the phone or leave the session. If iOS keeps the hinge vertical, Laptop Mode rotates the desktop and uses its own keyboard and trackpad until the window rotates. The left keyboard supports taps and English swipes. The trackpad is on the right. Use the buttons below Settings and Mac to copy, paste, undo and redo on the Mac. Escape, Tab and modifiers sit above the letters. Word suggestions appear after a swipe. Arrow keys are under **Mac → Navigation**. Taller layouts also show window controls and Spotlight. Swipe consecutive words for automatic spaces. Tap another suggestion to correct the last word or press Delete to undo it. Moving the pointer clears suggestions.
- Choose **Mac → Use iOS keyboard** for [Apple’s keyboard with dictation and the trackpad above it](Previews/Fold.png). Enable **Settings → Input → Laptop Mode → Keyboard beside trackpad** to restore the side-by-side layout. The custom recognizer uses a [local English frequency list](Duo/English-LICENSE.txt), path alignment adapted from [JBoard](https://github.com/nkrsn/jboard/tree/39e0909624de31cbb456f2a9e099468529f67166), and 218,168 weighted word pairs from [SymSpell](Duo/JBoard-Notices.txt). The previous swiped word or a word typed with Space helps rank matches locally. Short swipes use extra phrase context. Longer strokes also compare the direction of individual turns and account for fingertip drift. Picking a different suggestion gives that word a boost on similar swipes, especially in the same phrase. Correction preferences clear when the app goes into the background or the keyboard is discarded. The recognizer writes no typing history to disk.
- Open **Computer settings → Display**. Under **Video resolution**, choose **Maximum size** to cap the longer edge in pixels or select Automatic. **Receiving** shows actual decoded dimensions. Under **Desktop size → Change desktop size**, match the phone’s viewport or select a standard desktop. This creates a virtual display that may become primary on a headless Mac. **Bring front window here** moves the active Mac window to it. The Mac remembers the size for this phone across restarts. **Return to Mac display** closes it and clears the saved size. Change the physical monitor mode separately if macOS offers alternatives. Restore is available while the host remembers the previous mode.
- In laptop mode, open settings with the gear to the left of the trackpad. Adjust **Black screen border** from 0 to 48 pixels in Computer settings. Choose 0 for an edge-to-edge view. Laptop Mode remembers this choice across layouts.
- Portrait fills the viewing area. Move the pointer toward either edge to pan, or pinch to zoom. Landscape starts with the whole desktop in view.
- Tap a command in **Settings → Input** or swipe with three or four fingers on the desktop or trackpad. Swipe up for Mission Control, down for App Windows, left for the next Space and right for the previous Space. These use the standard macOS Control–arrow shortcuts. To pan a zoomed desktop with three fingers, enable **Computer settings → Input → Three fingers pan zoomed desktop**. Four fingers still trigger Mac shortcuts.
- **Computer settings → Input → Laptop Mode → Keyboard colour** changes the [custom keycaps](Previews/KeyboardColour.png). Labels automatically switch between black and white. The Return key and active modifiers stay blue.
- **Computer settings → Input → Laptop Mode → Bottom screen colour** changes the background behind the trackpad and custom keyboard. The iOS keyboard keeps its system appearance. Choose **Restore automatic background** to use the original material.
- **Computer settings → Input → Pointer size** scales the phone’s pointer from 100% to 300% in 25% steps. The default is 200%. The Mac’s own pointer stays unchanged.
- **Computer settings → Input → Mouse sensitivity** adjusts relative pointer movement and dragging from 25% to 300% on the desktop and laptop trackpad. The default is 100%. Scrolling, pinch zoom and direct touch keep their usual behavior.
- Use the desktop as a trackpad. Tap once to click, tap with two fingers to right-click, scroll with two fingers, or hold then move to drag. On the trackpad or desktop, tap once, touch again nearby and drag without lifting. Lift to release.
- Tap the floating keyboard button to type with the iOS system keyboard in portrait or [landscape](Previews/Landscape.png). Use the blue dismiss button outside laptop mode. Slide to Type, suggestions, autocorrection, keyboard languages, emoji and keyboard feedback follow your iPhone settings and availability for the selected keyboard.
- Use the toolbar above the keys for Escape, Tab, modifiers and the **Mac** menu. Tap Command followed by a letter for shortcuts. The Mac menu has window controls, editing commands and navigation. In compact laptop mode it also has Escape, Tab and modifiers.
- Laptop Mode keeps recent text in an invisible iOS field to apply corrections at the Mac cursor. Changing the remote cursor with Laptop Mode clears this context. Moving the cursor on the Mac itself is not detectable, so tap the remote field again before continuing. The Mac cannot tell the iPhone which fields are passwords.
- To dictate, focus the destination on the Mac. On the side-by-side keyboard, tap the mic next to Space and allow microphone and speech recognition access. Speech recognition runs on the iPhone and sends stable text to the Mac after a short delay. Return sends pending text and Enter. Tap the red Stop key to finish. With Apple’s keyboard, use its built-in microphone instead.
- Use **Computer settings → Session → Restart video stream** for a manual restart.
- **Computer settings → Screensaver** lets you [select and preview](Previews/Screensavers.png) all 14 designs. Tap a thumbnail to select it and tap again for a full-screen preview. The retro collection includes Chrome Pipes, Vector Trails, Green Screen, Disk Bounce, Wire Tunnel and Copper Bars. Flying Toasters remains the default. The selection is saved on this phone. There are two independent timeouts. The screensaver starts after two minutes and the display goes black after ten minutes, both measured from the last interaction. Choose Never to disable either timer. Tap to wake without clicking the Mac.
- **Keep screen awake** is on by default. At screen-off the animation stops, the view turns black and iOS Auto-Lock is allowed again. iOS determines when the phone physically locks. Blacking out the view does not lock the Mac or stop the stream. Lock your phone manually or leave Laptop Mode to end the session. Turn it off to keep the phone’s usual Auto-Lock behavior.
- Leaving Laptop Mode ends the session. Reopening automatically connects to the last Mac that displayed video. Laptop Mode remembers the last working hostname and, if used successfully, its Tailscale IPv4 fallback.

## Use a Mac voice app

1. Connect to the [native Laptop Host](../laptop-host/README.md#pair-an-iphone) with a paired iPhone. The Mac installer includes BlackHole 2ch. On older installations run `./macos/laptop-mode install-voice` from the project root.
2. Tap the purple waveform and choose **Voice apps → One-tap voice → App**. Choose BlackHole 2ch as the agent's microphone once. If the app follows the system microphone, you can instead enable **Use BlackHole as Mac input while talking**. This affects all Mac apps that follow the system input. The host restores the previous input on Stop unless you changed it during the session.
3. Tap **Save & talk**. Allow the phone permissions and any first-run prompts in the Mac app. Wait for the listening indicator in the agent before speaking. Use headphones for spoken replies. Captions use on-device speech recognition when available.
4. Next time tap the waveform once to open that app and start voice. Tap again or use **Stop** to end streaming. **Mac → Actions** opens the full panel, including Codex tasks, the manual microphone and **Reset waveform to Actions**. The phone remembers one choice per Mac.

Automatic activation looks for a labelled English voice button in the focused app window. If the app hides it, turn off **Find voice button automatically** and save the shortcut that app uses. Choose **Press once**, **Toggle** or **Hold key** for push-to-talk. For example, select **Hold key**, **Space** and **⌥** for an app that listens while you hold Option–Space. Start with the app's voice mode off. For an app already listening, use **Manual microphone** with **Microphone only**.

Streaming stops after one minute, on interruption or when the session ends. Laptop Host tries to press a matching end-voice button in automatic mode. Check the agent's own listening indicator after Stop, especially if the app has a separate end-call control. Other apps with access to BlackHole can hear the stream. No microphone audio resumes automatically. Voice control runs independently of the optional Codex helper.

## Siri and Shortcuts

For direct typing, click an editable field on your Mac. With the [Siri AI Developer Preview](https://developer.apple.com/documentation/appintents/siri-ai-developer-preview) on supported iOS 27.3 devices, say **“Siri, tell Laptop Mode to type hello there”** in one breath. The development build exposes typing and general Mac tasks as Siri tools. Siri can still ask for missing text. On older systems, use **“Siri, type with Laptop Mode”** and give the text when prompted.

For a single sentence without Siri, tap **Mac → Actions → Dictate**, say **“Laptop Mode, type hello there”** and pause. Only the words after “type” go to the Mac, followed by Return.

In ChatGPT, the native host restores focus to the composer when it can identify it and sends keyboard events directly to the frontmost process. Place the caret before dictating. The host checks that the app stays active and, when available, that the same window is focused before sending Return. Other native apps use text-range verification. ChatGPT and Original host sends are unverified.

For general tasks, say **“Siri, tell Laptop Mode”** or **“Siri, run a task with Laptop Mode.”** When Siri asks what to do, say the instruction. Shortcuts also offers **Tell Laptop Mode** with an Instruction field. Both shortcuts can run while you’re using another app. Authenticate on your iPhone when prompted. Laptop Mode uses the current Mac or the last connected Mac without starting a desktop stream.

Background typing requires the native Laptop Host paired with this iPhone. The host accepts typing over the paired HTTPS connection and rejects stale or duplicate requests. The Mac tools grant is unnecessary for typing. General tasks require the separately paired Actions helper. If the connection drops before a receipt arrives, check the Mac before repeating your instruction.

- **“Type good morning”** sends “good morning” and one Return directly to the focused Mac field. Check which field is focused first. Return may send a message or run a command. This also applies to instructions starting with **type** in Actions. Empty or multiline typing requests are rejected.
- **“Open Notes”** goes to the paired Actions helper. Use **Mac → Actions** to see results or stop a task.
- The Dynamic Island shows **Sent** for dispatched keystrokes and **Done** for verified typing or a completed task. **Check** and **Error** flag requests that need attention. Hold the Island for details. The result stays visible for ten seconds. If iOS suspends monitoring, reopen Actions to check longer tasks.

### Read replies after typing

With **Computer settings → Session → Read replies after typing** enabled (default), native Laptop Host on macOS 14 or later reads the active app window before typing and checks it once a second after Return. Three matching nonempty scans indicate a finished reply. A visible ChatGPT stop control resets the count. Keep the same conversation in front. The Mac uses Vision locally, filters the earlier text and outgoing prompt, and returns up to 4,000 new characters to Siri or Shortcuts. The expanded Island shows a shorter preview. Images stay in memory on the Mac. Monitoring stops after 90 seconds, on a window change, or when another typing request replaces it.

Only visible text can be read. A long pause without a visible generation indicator can look like completion, and other changes within the window may be included. Disable the setting for sensitive windows or immediate typing feedback. Original-host typing and general Actions tasks retain status feedback.

## Voice actions

Tap the purple waveform beside **123** on Laptop Mode’s keyboard or second from the left in the controls above the iOS keyboard. If the waveform is assigned to an agent, use **Mac → Actions** instead. Tap the field to type a task. **Done** or Return hides the keyboard and keeps the draft. Tap **Run task** to submit. For speech, tap **Dictate** and speak one instruction. Each submission authorizes that task without a separate sharing dialog. After about 1.1 seconds without a transcript change, Laptop Mode ends listening and submits the finalized instruction automatically. Tap **Run now** to finish sooner or **Cancel** to return to your draft. A pause mid-sentence can end your command. The regular microphone still types directly into the focused app.

[Set up the Mac helper](Tools/README.md#laptop-mode-actions) first. Enable **Computer settings → Session → Share Actions with OpenAI** for that Mac. Turning it off blocks new AI tasks. Use **Stop** to end an existing task. Speech recognition runs on the phone. Each task sent to the helper authorizes Codex through your Mac’s ChatGPT account to view up to 32 screenshots and operate the Mac for up to five minutes. Laptop Mode Actions runs without a Mac overlay. Actions requiring local confirmation stop. Closing the sheet after submission leaves the task running. Reopen Actions to check progress or tap **Stop**.

## Verification

Run from the repository root with the full Xcode developer directory selected.

```sh
python3 -B ios/Tests/test_desk_dive.py
swiftc ios/Duo/FoldLayout.swift ios/Duo/HostDirectory.swift ios/Duo/MacAction.swift ios/Duo/IdleSchedule.swift ios/Duo/Endpoint.swift ios/Duo/DesktopSize.swift ios/Duo/KeyboardEdit.swift ios/Duo/SwipeMatcher.swift ios/Duo/LiveTranscript.swift ios/Tests/main.swift -o /tmp/duo-endpoint && /tmp/duo-endpoint
swiftc -O ios/Duo/SwipeMatcher.swift ios/Tests/SwipeBenchmark/main.swift -o /tmp/duo-swipe && /tmp/duo-swipe
xcodebuild -project ios/Duo.xcodeproj -scheme Duo -configuration Release \
  -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```
