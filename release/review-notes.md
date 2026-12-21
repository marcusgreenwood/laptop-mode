# App Review notes for Laptop Mode 1.0

Laptop Mode is a general-purpose remote desktop client for a Mac the user controls. It does not host desktops or sell software inside the app. The iPhone app is a single paid download. There is no Laptop Mode account.

## Try the controls without a Mac

1. On a fresh install select **Try the offline demo**.
2. Type into the scratchpad, slide on the trackpad to move the pointer, then tap to change the sky. Rotate to landscape for a side-by-side keyboard and trackpad.
3. Choose **Reset**, then **Done**. Open **Help, privacy and licences** to find the policy, setup instructions and notices.

## Live control

Use the isolated review environment supplied in the private App Review information. The host requires Screen Recording and Accessibility. The phone and Mac must be on the same private Tailscale network with the host available over HTTPS on 8443.

1. Click the laptop menu bar icon on the review Mac and choose **Pair iPhone**. Tap **Add computer** on the phone. Scan the QR code, or enter the displayed hostname and six digits, then choose **Pair and connect**. Codes are single use and expire after two minutes. Camera access is optional.
2. Open a blank note. Use the trackpad, type a word, scroll with two fingers and pinch to zoom. Check settings under Display. A long press on a Dock icon shows commands on the phone.
3. For Siri typing, leave the cursor in a blank note and use **Type with Laptop Mode**. Return is automatic. Turn off **Read replies after typing** in Session to disable local recognition of changes in the Mac window.
4. Optional AI Actions use a separately configured helper. Enable **Share Actions with OpenAI** in Session only on the isolated test Mac. A task can send the prompt, window text, screenshots and results to OpenAI through the Mac account. Tap **Stop** to interrupt it. Disabling sharing prevents new tasks. The standard remote keyboard and trackpad work without this setting.
5. Revoke the review phone under **Paired phones** in the Mac menu.

Contact for product questions is mg@ub.io.
