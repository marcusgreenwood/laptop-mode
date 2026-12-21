# Laptop Host

## Pair an iPhone

1. [Install the Mac host](../macos/README.md) and grant Screen Recording and Accessibility. Reopen the host after granting permissions.
2. Connect both devices to the [same private tailnet](../docs/TAILSCALE.md). Check Serve status and run the second command only when port 8443 is free. Keep Funnel off.

```sh
/Applications/Tailscale.app/Contents/MacOS/Tailscale serve status
/Applications/Tailscale.app/Contents/MacOS/Tailscale serve --bg --https=8443 http://127.0.0.1:17643
```

3. [Run the Duo scheme on your iPhone](../ios/README.md#run-on-your-iphone). On the Mac, click the laptop menu bar icon and choose **Pair iPhone…**. Only pair trusted phones. Each paired phone can control the Mac and use Mac tools.
4. On iPhone choose **Add computer** and scan the QR code, or enter the displayed Mac hostname and six digits. Tap **Pair and connect**. The code expires after two minutes, five failed attempts, closing the window or one successful pairing. Open **Pair iPhone…** again for another code.
5. Verify you can move the pointer. The Mac pairing window shows the new phone’s name for revocation. For discovery and agent Actions, configure the [optional helper](../ios/Tools/README.md).

### Optional developer file import

From `laptop-host`, run `./pair-mode.sh "$PHONE"` using the iPhone identifier from `xcrun devicectl list devices`. Quit and reopen Laptop Lab Host. Debug imports automatically. For a local Release build enter the Mac hostname under **Connect manually** and choose **Laptop Host pairing → Import pairing**.

## Manage phones

The original `./pair-mode.sh "$PHONE"` command provisions the default iPhone. To keep it and add another phone use `./pair-mode.sh "$PHONE" Work` with a different device identifier and a unique name of up to 32 ASCII letters, digits, underscores or hyphens. Restart the host after provisioning. The script targets local.tailremote.Duo and requires a device provisioned for developer access. It writes the default verifier to .build/control-pair.json and named verifiers to .build/phones. Keep that directory and pair.key private.

The Mac menu lists individual phones. **Revoke** removes that phone's verifier, drops its saved window layout and ends its active session. Revoking a phone also disables banner forwarding for all phones until you turn it on again. **Stop session** keeps the pairing. The separate benchmark credential cannot control the Mac or use tools.

## Mac tools and privacy

The iPhone reads the live Mac Dock through Accessibility while the Dock is visible. It follows the Mac’s ordering, dividers, running indicators, stacks and Trash. The Mac sends titles and icons to the paired phone and keeps paths and Accessibility references locally. A tap performs a normal press on the matching Dock item after verifying it is still present. A long press builds an iPhone-only menu using running apps, accessible windows and available app commands. The host never opens a visible Dock menu. Command IDs expire on dismissal, session disconnect or after 90 seconds.

In **Computer settings → Session → Mac tools**, the app launcher lists top-level applications in /Applications, /System/Applications and Utilities. Each phone can remember its own layout of currently open windows until the host quits. Restore applies to the same live windows. Apps may refuse resizing.

Clipboard transfers are manual. On the Mac, copy a file in Finder, then get it on the phone and choose Save to Files or Share. Uploads go to Downloads without overwriting existing files. Photos are converted to JPEG. The limit is 4 MiB per file or clipboard item. Tool requests require the paired credential and a session identifier issued over the active control channel. Anyone with approved tools can access clipboard contents and the file currently copied in Finder.

**Toggle privacy curtain** in the Mac menu covers connected screens with black windows while capture excludes the host. Press Escape on the Mac to reveal them. The curtain also clears on disconnect. This experimental feature leaves the computer unlocked. A new monitor, system dialogs and other windows above the curtain could reveal content. Check it on your displays before relying on it.

## Streaming checks

During an active phone session the host caps capture at 15 fps after four quiet samples and restores the selected rate on input or motion. Low Power Mode on the Mac requests the reduced profile. The phone can also request it on constrained or expensive networks and in Low Power Mode. A capture error triggers one local restart. A synchronous hardware encoding failure tries the WebRTC H.264 encoder. Full session retries use delays of one, two and four seconds. A connection can still require manual retry.


## Phone microphone

Follow the [voice app setup](../ios/README.md#use-a-mac-voice-app). The Mac checks the BlackHole 2ch output UID. One-tap voice requires Mac tools permission. It resolves the saved bundle identifier in the Mac’s Applications folders and brings that app forward before using its voice button or the saved shortcut. Only the optional temporary input setting changes the Mac’s default microphone. Output remains unchanged. The iPhone uses a separate ordered WebRTC channel without retransmission for 16 kHz mono PCM, even when desktop sound is off. Each 20 ms frame carries the current microphone request ID. The host starts the shortcut only after receiving audio for an approved phone session. Input revocation, lost audio and disconnect all tear down the bridge. A held key is released during teardown.

Run `bash laptop-host/Bench/voice.sh` from the repository root to exercise conversion and the local WebRTC transport with synthetic audio. It requires loopback networking and never records the microphone or generates input events. For a device check use a test voice app and confirm the input meter, key release, captions, and the silence after Stop and after backgrounding.

## Mac alerts

In the Laptop Lab Host menu, enable **Forward new Mac banners**. In Laptop Mode select **Laptop Host → Session → Mirror Mac banners**. Both settings are required. The Mac option defaults off on each host launch. The scanner only looks for new, visible Notification Center windows near the upper right of the main display. It skips existing windows. Accessibility allows reading visible banner text while connected. Generic alerts are used if text is unavailable. No notification history is stored. This is experimental and can miss grouped, suppressed, reused or differently sized banners. Live forwarding has not been verified on the test Mac.

### Optional development push

Apple rejected the push entitlement for the test Personal Team. To use background alerts, a push-capable Apple Developer team must provision the app ID with Push Notifications. Use `CODE_SIGN_ENTITLEMENTS=Push.entitlements` and add `LAPTOP_PUSH` to the Debug Swift compilation conditions alongside `DEBUG`. The provider targets the APNs sandbox and topic `local.tailremote.Duo`. If changing bundle IDs, update that topic and pair-mode.sh as well.

Store the Apple APNs signing key only on the Mac in `~/Library/Application Support/LaptopHost/AuthKey.p8` with owner-only read permissions. In the same private directory create `push.json` containing `{"teamID":"YOUR_TEAM","keyID":"YOUR_KEY_ID"}`. Keep both outside the repo. Restart the host, enable forwarding on the Mac first, then enable Background alerts on the phone and grant notification permission. Reconnect after restarting the host to register the device again. The Mac keeps one device token in memory. Disabling forwarding on the Mac clears it.

When the phone disconnects, the Mac sends a generic alert via Apple for new detected banners. This requires the Mac host to remain running and able to see banners. Notification text stays out of APNs. The optional build has been compile-tested only.

## Desktop size

Use **Computer settings → Display → Desktop size** to choose a standard resolution or match the phone viewport. The Mac host creates a virtual display using runtime macOS APIs that may vary between macOS releases. The host remembers the confirmed desktop size for each paired phone. It reuses an active desktop on reconnect and recreates it on the next connection after a host restart. On a headless Mac it may become primary. Windows can move when displays change.

Choose **Return to Mac display** on the phone or **Close phone desktops** from the Mac menu to remove virtual displays and clear the saved sizes. Quitting the host releases displays and keeps the saved sizes.

## Video resolution

Paired Laptop Mode sessions default to **High resolution**. The Mac uses ScreenCaptureKit’s backing scale and fits both axes within 2560 pixels at up to 60 fps and 18 Mbps. The encoder prioritizes resolution when adapting. **Decoded frame rate** counts actual decoded callbacks over the last sampling interval. Static desktops may produce few new frames. **Computer settings → Display → Receiving** reports the actual decoded frame dimensions. Turning off **High resolution** restarts the stream with logical dimensions capped at 1440 pixels, 30 fps and 5 Mbps. Choose a manual maximum of 1280, 1920, 2560 or 3840 pixels to cap the long edge. Capture preserves aspect ratio and never upscales. Power saving and adaptation can still lower video quality. Changing the main monitor mode requires an active control session with Mac tools enabled. The host keeps the original mode for restoration until it quits or detects a different mode.

With High resolution enabled, the phone reports its displayed frame rate each second (decoded rate for the compatibility renderer). The Mac compares this to changed frames supplied by ScreenCaptureKit. Two consecutive samples below 40 fps and below 70% of the expected rate trigger the reduced profile when the Mac is producing at least 12 fps. A quiet screen or a single missed sample does not trigger a reduction.

The host updates capture dimensions, cadence and WebRTC bitrate limits in place. The session, audio, and input channels stay open. After eight healthy seconds (at least 80% of the reduced source rate or an idle desktop), the host tries HD again. If HD fails again within 25 samples, the wait doubles up to one minute. The Display panel shows the temporary reduction. Manually disabling High resolution keeps the reduced profile for the entire session.

The paired iPhone trace used a test-only Mac build with `-D ADAPTIVE_TEST` to substitute two 8 fps reports during scrolling. The actual phone video changed from 2160 × 1448 to 1080 × 724 for samples 6–15 and returned to 2160 × 1448 at sample 16. Decoder counters continued across both changes. The phone recorded one freeze with a 358 ms decode gap during the downshift. This was a simulated playback slowdown, not a throttled network.

Run `./Bench/hd.sh` from this directory to test pixel sizing and actual H.264 encode/decode over local loopback. The test feeds 120 frames at 60 fps for each of five synthetic streams, including 2160 × 1448. It requires the expected decoded dimensions and at least 90 decoded frames per stream to catch accidental 30 fps limits. For a paired iPhone use the Debug launch argument `-checkVideoSize` to write the latest decoded dimensions and frame counters to Documents/video-size.txt and Documents/video-stats.txt in the app container. No screen images are saved.

## Mac sound

The paired iPhone requests system audio by default. Open **Computer settings → Session → Mac sound** to change it. Switching reconnects the stream so the Mac stops capturing audio when muted. The Mac needs Screen & System Audio Recording permission. Protected apps may exclude their audio. No microphone input is requested for playback.

ScreenCaptureKit supplies stereo system audio at 48 kHz. The host encodes 20 ms Opus packets at a target 128 kbps and sends them on a dedicated ordered WebRTC data channel with no retries. The iPhone decodes and plays through its current audio route. The playback queue is bounded to avoid accumulating lag. Packet loss can cause short audio gaps. The separate Laptop Lab test client does not request sound.

## Interactive input and video

With a paired phone advertising `X-Laptop-Pointer: local-v1`, the Mac excludes its cursor from capture and reports normalized cursor changes to the phone. Laptop Mode draws a local arrow at the configured size. This arrow does not reproduce app-specific cursor shapes. Older clients continue to see the cursor in the video.

The unordered `pointer.v1` WebRTC channel carries an eight-byte absolute position with a wrapping sequence number. The ordered channel carries drags, buttons, keys and a final position after 50 ms of inactivity or before a button event. The host rejects stale and duplicate positions and checks control permission before applying input. The phone ignores cursor corrections for older moves. The two channels share the same WebRTC connection.

The Mac prefers a hardware VideoToolbox H.264 encoder with low-latency rate control and frame reordering disabled. It falls back to WebRTC’s encoder if setup fails. The loopback test prints the active encoder and checks both pointer channels.
