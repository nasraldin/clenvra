# Publishing Clenvra

For the sandboxed edition, use [Clenvra Space](../../Store/README.md) and its [separate listing](space/listing.md). The DMG instructions and screenshots below apply only to the full edition.

See the [release verification record](readiness.md) and [user guide](../guide.md).

Clenvra ships as a signed, notarized download, not through the Mac App Store. The App Store requires the App Sandbox
and does not allow root helpers (App Review Guidelines 2.4.5); in a sandbox, uninstalling system files, startup and
extension changes, permissions, developer tool cleanup and Recent Items could not work.

## What is here

| File | What it is | How to remake it |
|---|---|---|
| `listing.md` | Name, subtitle, promotional text, keywords, description and release notes, in English and Arabic (Modern Standard Arabic), within Mac App Store limits | Edit by hand; every claim must match a shipped feature |
| `screenshots/en`, `screenshots/ar` | Eight 2880×1800 images with captions, dark mode | `scripts/store-screenshots.sh` for post-scan examples in a disposable VM. Version 1.3 uses native window captures with live Overview readings, sample cleanup data and captions from scripts/store/compose.py. The website also shows Smart Clean and Downloads in both languages. |

## Release steps

1. `scripts/release.sh` builds, signs, notarizes and staples `.build/release/Clenvra-<version>.dmg`.
2. Check it: `xcrun stapler validate` and `spctl -a -t open --context context:primary-signature -v` on the DMG.
3. Tag the reviewed source commit and push only the intended release tag.
4. Publish the notarized DMG and its SHA-256 checksum on [GitHub Releases](https://github.com/nasraldin/clenvra/releases).
5. Download the public asset and compare its digest to the tested disk image.
