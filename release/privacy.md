# Privacy and security worksheet

Use this as an inventory for the publisher. Reconcile the final build and service terms with [Apple's privacy questions](https://developer.apple.com/app-store/app-privacy-details/) and [review guidelines](https://developer.apple.com/app-store/review/guidelines/), particularly sections 2.1, 2.5, 4.2.7 and 5.1.2. Confirm how the rules apply to a general desktop client.

| Data | Handling to verify before release |
| --- | --- |
| Hostnames, directory, settings, events | Stored on the phone. Verify forgetting a Mac, uninstall and backup behaviour. The Mac can supply account-scoped candidate devices. Confirm diagnostics and retention on both ends. |
| Desktop pixels and input | Transmitted between phone and chosen computer. The last frame may be visible in the app switcher. Check that the viewer, WebRTC configuration, logs and crash reports do not expose private input. |
| Swipe typing | Local vocabulary and temporary correction context. Verify that clearing the UI removes the context. |
| Speech | In-app dictation requires microphone and speech permission. Test denial and offline recognition availability. Apple's keyboard has independent settings. |
| Actions | Separate pairing credential on the phone and Mac. Sharing starts disabled. The Session switch gives per-Mac permission and blocks new tasks when turned off. Stop ends an existing task. Instructions, screenshots and results may reach OpenAI via the Mac's signed-in account. Determine processing purposes, retention, linkage, deletion and consent withdrawal for each provider. Verify cancellation, prompt refusal and behaviour after closing the sheet. |
| Support | The published support mailbox (mg@ub.io) may receive email addresses, message contents and diagnostics. Decide retention and deletion handling for support requests. Review web hosting logs too. |

The [bundled manifest](../ios/Duo/PrivacyInfo.xcprivacy) currently lists no tracking or collected data types. Its required-reason entries cover app preferences (CA92.1) and elapsed time (35F9.1). Confirm each use against [Apple's reasons](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api) and inspect the privacy report from the final archive. **Do not copy an empty declaration into App Store Connect without reviewing optional processing**, including user content, identifiers, audio, diagnostics and any data retained beyond a live request.

Review encryption and export compliance for the actual iOS binary, including HTTPS, WebRTC and any embedded crypto. Tailscale runs separately. Follow [Apple's export process](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance/). No exemption is assumed.

The updated [Privacy.txt](../ios/Duo/Privacy.txt) includes the support address. Verify retention practices and the effective date before submission. Run `python3 release/privacy-site.py` and rebuild the archive. Check access to the policy before connection and in settings.
