# Clenvra 1.3 verification

[Clenvra-1.3.dmg](https://github.com/nasraldin/clenvra/releases/download/v1.3/Clenvra-1.3.dmg) is build 14 from commit `a9af4b5` for Apple silicon and macOS 26 or later. Developer ID signature checks passed for the app and helper. Apple accepted submission `97a14613-29f1-4894-bae6-cbdedddd2c92`. Stapler validation and Gatekeeper assessment passed.

The stapled DMG has SHA-256 `81a522c2ef84a67166c4d4b63c0d0c867878ee16227fb3f5ac4770b760d24c74`. See [SHA256SUMS](https://github.com/nasraldin/clenvra/releases/download/v1.3/SHA256SUMS) and the [test scope](../STATUS.md#verification).

## Historical 1.2.1 verification

[Clenvra-1.2.1.dmg](https://github.com/nasraldin/clenvra/releases/download/v1.2.1/Clenvra-1.2.1.dmg) is build 13 from commit `6718167` for Apple silicon and macOS 26 or later. Developer ID signature checks passed for the app and helper. Apple accepted submission `40612411-8b5f-406c-92d1-bd6e49907ec3`. Stapler validation and Gatekeeper assessment passed.

The stapled DMG has SHA-256 `17812188fb66e26fac755b2484843b8ac93b39c21e0b26f337290feadc5ac07c`. See [SHA256SUMS](https://github.com/nasraldin/clenvra/releases/download/v1.2.1/SHA256SUMS) and the [test scope](../STATUS.md#verification).

## Historical 1.2 verification

The 1.2 download was Clenvra-1.2.dmg (build 12, arm64, minimum macOS 26). Developer ID signature checks passed for the app and helper. Apple accepted the DMG under submission f116edb4-1735-4372-9f38-472d55c1d9de. Stapler validation and Gatekeeper assessment passed.

SHA-256 after stapling is 04cd2a697f3dcbc2938790a7399d8cc3b1b0243ef3cc9a9e88e1e1dd724356ea.

See [test scope](../STATUS.md#verification). Clenvra Space is versioned separately. Its screenshots were refreshed without submitting a new App Store build.

## Historical 1.0.0 release review

Checked 20 December 2026 against main `fff827b` plus local fixes, on Apple silicon with macOS and Xcode 27.3. Clenvra Space build 2 targets macOS 26. The most recent fetched tag is `v1.0.0-rc.1`.

## Separate Store product

[Clenvra Space](../../Store/README.md) has its own sandboxed Xcode project, signed local archive, read-only access, optional bookmark, offline policy, and [English and Arabic submission materials](space/listing.md). On 20 December 2026 Xcode automatically provisioned the Mac App Store profile and exported a signed installer. Organizer reported all validation checks passed for version 1.0.0 (1). Apple processed build 2. It replaced build 1 in the Ready for Review draft with manual release selected. No submission or release occurred. See the [App Store Connect record](https://appstoreconnect.apple.com/apps/6849848599/distribution/macos/version/inflight) for the currently selected build.

### Store verification

- The universal macOS archive contains only the Clenvra Space executable. Its signature and sandbox, user-selected read-only and app-scoped bookmark entitlements passed local inspection. The import check found no privileged helper, launch, removal, rename or deprecated shared-list symbols from the checked list.
- Six hosted tests and two UI tests passed on macOS 26.6.2 and 27.3 on Apple silicon. Hosted tests also passed under Rosetta. English and Arabic workflows exercised the system picker, file listing, duplicate comparison, saved access after relaunch, forgetting the folder and opening the privacy policy. Permission loss and recovery passed. The accessibility audit handles system chrome and measures macOS 26 contrast as described in the [Store guide](../../Store/README.md).
- Six 2560 × 1600 opaque JPEGs were captured with test data. All six screenshots and both localized listings were added to the draft. The [support page](https://nasraldin.com/clenvra-space/) and [privacy policy](https://nasraldin.com/clenvra-space/privacy/) returned HTTP 200 after deployment from nasraldin.com commit `cedee26`. Physical Intel machines and the initial 26.0 point release were not exercised.

### Distribution evidence

- The signed installer and embedded Apple Distribution app passed `scripts/store/verify-package.sh`. The profile matched team `CZU6ZC4LYQ` and the exact app ID. Local package SHA-256 is `97058eb3cfb6ffe63ac298a8869714795f55ae8acf89d11e57cb1feb8b38bcd4`.
- App Store Connect uses SKU `CLENVRA-SPACE-MAC`, Utilities, English (U.S.) primary and Arabic secondary. Apple calculated a global age rating of 4+ with regional exceptions.
- Data Not Collected was published. The existing App Review contact is saved in App Store Connect. Manual release is selected. All 175 storefronts showed Available on App Release with free pricing, using the US as the base. All Countries or Regions includes future storefronts.
- Build 1 uses Apple CryptoKit for SHA-256 file comparison. The encryption prompt was cleared. Both China mainland declarations showed Active. This offline scanner offers no AI generation, content distribution or messaging. Reassess these responses if capabilities change.

## Full edition only

**Do not submit the direct-download build.** The full feature set depends on privileges the Mac App Store prohibits. Keep the direct download build intact. The following findings informed the separate product.

| Priority | Evidence in this build | Acceptance criteria for a Store edition |
| --- | --- | --- |
| Blocker | Both app configurations disable App Sandbox. The archived app has empty entitlements. | Enable App Sandbox, use user-selected folders and security-scoped bookmarks for persistent access, and verify access after restart and denial. See [Apple 2.4.5(i)](https://developer.apple.com/app-store/review/guidelines/#hardware-compatibility). |
| Blocker | The archive includes ClenvraHelper and its launch daemon. System cleanup and uninstall can request administrator privileges. | Exclude the daemon, helper, registration UI and privileged operations from the Store product. Verify the exported bundle and all menus. See [Apple 2.4.5(v)](https://developer.apple.com/app-store/review/guidelines/#hardware-compatibility). |
| Blocker | Recent Items uses LSSharedFileList APIs deprecated since macOS 10.11. Permissions reads TCC databases directly. Developer and startup actions rely on external tools and access outside the container. | Remove deprecated APIs and omit operations without supported sandbox-compatible implementations. Test every remaining action without Full Disk Access. See [Apple 2.4.5(viii) and 2.5.1](https://developer.apple.com/app-store/review/guidelines/). |
| Blocker | No accessible policy link found in the app. Optional update lookups send app identifiers or request vendor feeds. Activity stores file paths locally. | Publish and link a policy in the app and App Store Connect. Cover local history, deletion, retention, consent, external requests and recipients. Check actual traffic and privacy answers. See [Apple 5.1.1](https://developer.apple.com/app-store/review/guidelines/#privacy). |
| Pending | The release script exports Developer ID builds. The local archive was development signed. | Export and validate a Store distribution build. Confirm listing, support URL, privacy answers, age rating, export compliance and review notes in App Store Connect. No upload was attempted. |

The 16 English and Arabic screenshots are opaque 2880 × 1800 PNGs, an [accepted Mac size](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/). Recapture screens and revise claims for the actual Store feature set. Apple's [required reason API guidance](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api) does not list native macOS. The missing manifest alone was not counted as a rejection.

## Direct download checklist

1. The direct helper test passed in a disposable macOS 26.6.2 guest with a freshly notarized build. Run the remaining direct UI, accessibility, gap-feature and Recent Items suites in an isolated VM. Do not run destructive scenarios on a working Mac.
2. Verify outstanding vendor signing IDs and third-party adapters in [the handoff](../STATUS.md#known-caveats). Check the new Activity warning and Recent Items failure behavior on macOS 26 and 27.
3. Build a new Developer ID DMG from the reviewed commit using [the release instructions](README.md). The existing October DMG predates this checkout and failed stapler validation. Verify notarization, stapling, Gatekeeper, clean install, upgrade and restore on the candidate.
4. Confirm the public download location before tagging and publishing. No release was published during the review.

## Local verification

- Strict formatting, Release build, archive and deep signature verification passed. The tightened export check accepted the previous Developer ID app and helper and rejected a same-team development app.
- Xcode reported 911 package tests passed across 90 suites, zero failures and zero skips. Opt-in benchmarks used a fixture home and the package source tree. The large scan used 100,000 generated files.
- Regression tests cover a truncated log without a newline, an unreadable monthly file alongside valid history and the incomplete-history state. Recent Items now requires a successful removal and a readable empty snapshot. Live clearing was not attempted.
- The VM runner now displays launch failures promptly. The idle CI guest was temporarily shut down with authorization and restored after the tests.
