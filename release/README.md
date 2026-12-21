# Laptop Mode releases

For local builds and signing your own copy, start with the [root README](../README.md). These scripts are for the maintainer’s UBIO distribution configuration. Supply your own team, identifiers and signing identities for a fork. Never commit credentials, provisioning profiles, test environments, signing overrides or release binaries.

## iPhone

The [listing](en-GB.json), [distribution settings](store-config.json), [pricing plan](pricing.json), [review notes](review-notes.md), [privacy worksheet](privacy.md) and [screenshots](screenshots/) are inputs for review. Changing a file does not update App Store Connect.

- Stage WebRTC and build the development Mac host per the root README. Check the current version and build number across all three iPhone project targets.
- Run `python3 release/privacy-site.py` when the policy changes. The generated page and bundled text must match.
- With a signed-in Xcode account and a registered iPhone, run `./release/archive-store.sh`. This requests provisioning updates and exports a local IPA. The archive uses the phone identity for the embedded Watch companion. During export Xcode applies its separate distribution profile.
- Verify the final IPA and entitlements for all three targets. Confirm the app and widget have the same battery Keychain group. Validate in Organizer and test in TestFlight before submitting. Use a clean test Mac for live screenshots and review. Keep private review credentials out of the repository.
- Verify contact details, rights, privacy answers, encryption, ratings, seller information, agreements, territories and local prices in App Store Connect. The automated checks cannot confirm these.
- Run `python3 release/check.py --store-archive PATH` with the signed archive. Local checks also expect the staged website downloads and local host. Add `--submission --evidence PATH` for private release records. The JSON evidence file maps each gate to a nonempty reference for manual review.

## Mac

1. Set `DEVELOPER_ID_APPLICATION` to the Developer ID signing identity and run `./release/build-mac-companion.sh`. The standalone app creates private per-user state on first launch.
2. Submit the resulting Mac archive to Apple with `xcodebuild -exportArchive -archivePath PATH -exportOptionsPlist release/Notarize.plist -exportPath OUTPUT -allowProvisioningUpdates`.
3. After acceptance use `xcodebuild -exportNotarizedApp -archivePath PATH -exportPath APPROVED`. Run `./release/package-mac.sh "APPROVED/Laptop Mode Host.app"` from the matching source revision. This verifies the ticket and stages the app, source and checksums under the ignored site/downloads directory.
4. Review the [installation instructions](mac-install.md) and test the published download and matching source on a clean machine. When changing the version update all package names and checksums.

The website directory is static. Keep the local deployment account configuration separate from the source. Never deploy the project root.
