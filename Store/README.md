# Clenvra Space

Clenvra Space 1.0.0 (2) is a separate macOS 26+ product. The app uses the original icon, storage scanner, duplicate finder and treemap layout. The Xcode project compiles an explicit subset of source files. It does not link the full ClenvraKit product or embed a daemon. The direct app retains its original bundle ID and capabilities.

Open [ClenvraSpace.xcodeproj](ClenvraSpace.xcodeproj) and use the ClenvraSpace scheme. The checked-in project is generated from [project.yml](project.yml) using XcodeGen 2.49.1. To regenerate after changing the source list, run `cd Store && xcodegen generate` from the repository root.

## Local verification

Run these from the repository root with Xcode 27.3.

```sh
scripts/store/space.sh
xcodebuild test -project Store/ClenvraSpace.xcodeproj -scheme SpaceUI -destination 'platform=macOS,arch=arm64' -derivedDataPath .build/SpaceUI
scripts/store/space-screenshots.sh
```

The first command lints, tests, archives and verifies the local signature, resource files, bundle ID, executable imports and entitlement allowlist. Output goes to `.build/Store/ClenvraSpace.xcarchive`. The separate UI test needs a logged-in graphical session and drives the app and folder picker. It creates its own files, compares them and tests access across relaunch when there is no existing saved bookmark. The audit excludes the disabled full-window AppKit wrapper and native window title. On macOS 26 it also identifies the empty disabled virtual Touch Bar outside the window and the disabled decoration inside the native full-screen control. When macOS 26 flags static text, the test measures its rendered text crop using relative luminance after trimming the top and bottom 1% of samples. It requires at least 4.5 to 1 contrast. Capture failure leaves the audit finding in place.

The release toolchain is Xcode 27.3 with Swift 6.4.4, macOS SDK 27.3 and XcodeGen 2.49.1. Swift 6 language mode and the macOS 26 deployment target are intentional. For clean test runs use a new sandbox identity in a disposable project copy. The English UI flow tests permission loss after relaunch and recovery after permission is restored.

## Distribution

1. Use the [existing App Store Connect record](https://appstoreconnect.apple.com/apps/6849848599/distribution/macos/version/inflight) for `com.nasraldin.clenvra.space`, SKU `CLENVRA-SPACE-MAC`, team `CZU6ZC4LYQ`.
2. Run `scripts/store/space.sh --export` with the team's Xcode account signed in. Xcode uses automatic provisioning for the local Store export. The script verifies the installer, embedded app, profile and signed entitlements without submitting the build. To check an existing package alone, run `scripts/store/verify-package.sh ".build/Store/Export/Clenvra Space.pkg"`.
3. Use the [live support page](https://nasraldin.com/clenvra-space/) and [privacy policy](https://nasraldin.com/clenvra-space/privacy/) in both localizations. The [listing, screenshots and review notes](../docs/store/space/listing.md) belong only to this edition.
4. In Xcode Organizer use Validate App, then upload the approved build separately. In App Store Connect, confirm processing, select the matching build and verify privacy, review contact, pricing, territories and compliance before submission. Increment the build number for any replacement binary after upload.
5. The universal binary includes Intel and Apple silicon. Local test execution covered Apple silicon on macOS 27.3. Test the minimum supported OS and Intel hardware before broad rollout.

The Store app uses three entitlements only. The macOS picker grants read-only access to user-selected folders. Remember Folder stores one read-only, app-scoped security bookmark. Closing a folder drops the scan results. Forget Folder deletes the bookmark. Quit to end the session. There is no app network entitlement, telemetry, external updater, purchase flow, privileged helper or Full Disk Access request.
