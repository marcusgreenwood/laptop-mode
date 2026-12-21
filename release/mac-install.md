# Laptop Mode Host for Mac

The companion runs on the Mac you want to control. Use a Mac login you trust. Each paired phone can control the desktop, read and change clipboard contents and transfer files.

1. Install Tailscale in Applications on your Mac and install Tailscale on your iPhone. Sign in to the same private network. Enable MagicDNS and HTTPS certificates. Restrict the network to trusted devices.
2. Unzip the signed companion, drag **Laptop Mode Host** to Applications and launch it. Grant Screen Recording and Accessibility under System Settings → Privacy & Security. Quit and reopen the host. Look for the laptop menu bar icon. Only one host can listen on this Mac at a time.
3. In Terminal run the following check.

```sh
/Applications/Tailscale.app/Contents/MacOS/Tailscale serve status
```

If HTTPS 8443 points to 127.0.0.1:17643, go to the next step. If another service has that port, resolve the conflict before continuing. Only run the following command when the port is free.

```sh
/Applications/Tailscale.app/Contents/MacOS/Tailscale serve --bg --https=8443 http://127.0.0.1:17643
```

4. Choose **Pair iPhone** in the Mac menu. On the iPhone choose **Add computer** and scan the code or enter the full address and six digits. Tap **Pair and connect**. The code expires after two minutes, five failed attempts or one successful pairing.
5. Test typing in a blank note. If input fails, check Accessibility. If the picture is blank, check Screen Recording and WebRTC UDP connectivity. Keep the Mac awake and Tailscale connected.

**Remove access** from the Mac menu under Paired phones → Revoke. The standalone host stores private pairing data in your user Library under Application Support/Laptop Mode Host. Keep this folder private. Replacing the app preserves those pairings. The developer build has separate pairings.

For help email mg@ub.io. Leave out credentials, pairing codes, private hostnames and screenshots containing personal information.
