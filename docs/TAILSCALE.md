# Private networking

Join the Mac and iPhone to the same tailnet with MagicDNS and HTTPS certificates enabled. Limit access to trusted devices. The host needs WebRTC UDP connectivity and private HTTPS on TCP 8443. Keep Funnel off.

Use [the pairing guide](../laptop-host/README.md#pair-an-iphone) to configure Tailscale Serve. Confirm that port 8443 is free or already points to this host before configuring it.

| Path on HTTPS 8443 | Mac loopback backend |
| --- | --- |
| / | 127.0.0.1:17643 for native signalling and control |
| /api/laptop-hosts | 127.0.0.1:17582 for [optional discovery and Actions](../ios/Tools/README.md) |

To disconnect, remove the optional helper route first following its guide. Run these commands only if the remaining route on 8443 belongs to Laptop Mode.

```sh
ts=/Applications/Tailscale.app/Contents/MacOS/Tailscale
"$ts" serve status
"$ts" serve --https=8443 off
```
