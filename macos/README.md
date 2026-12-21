# Install Laptop Mode on macOS

Use Xcode and Tailscale. From the checkout root, run as your login user.

```sh
./macos/laptop-mode doctor
./macos/laptop-mode install
open "laptop-host/.build/Laptop Lab Host.app"
```

The installer builds the native host in place and installs BlackHole 2ch for voice. Use `install --without-voice` to skip the audio driver or `install-voice` to add it later. Restart after installing the driver. Set `SIGN_IDENTITY` to a stable signing identity to retain privacy grants between updates. The default is ad hoc signing.

Grant the host Screen Recording and Accessibility. [Configure the network](../docs/TAILSCALE.md), then [pair the phone](../laptop-host/README.md#pair-an-iphone). Keep the checkout in place. The host reads pairing data alongside the app in `laptop-host/.build`. Keep that directory private and intact.

Quit the host before rebuilding or running `./macos/laptop-mode uninstall`. Uninstall moves the app to Trash and preserves your private pairing files. Remove any dedicated Serve routes separately.
