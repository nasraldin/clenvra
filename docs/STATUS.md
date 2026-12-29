# Clenvra 1.3

The direct edition targets Apple silicon and macOS 26+. Version 1.3 is build 14. The separate sandboxed Clenvra Space app has its own version and release process.

## Setting up on a new Mac

1. Install Xcode 27.3 and open Clenvra.xcworkspace. Select the Clenvra scheme. Use a development team you control for local signing.
2. Run `scripts/check.sh`. It checks formatting, ClenvraKit tests and a Release build. Without the configured team identity the check uses ad hoc signing.
3. Run `scripts/sync-strings.sh` after changing text. Translate new entries into Arabic, remove verified stale keys and rerun checks.
4. Use a disposable macOS test environment with sample data for cleanup tests. See `scripts/ui-tests-vm.sh` for Tart setup. Local UI tests take control of the active desktop.

The release toolchain is Xcode 27.3 (27C47), Apple Swift 6.4.4, Swift language mode 6, package tools 6.4 and the macOS 27.3 SDK. ClenvraKit is a local package. There are no external Swift dependencies to resolve. The Apple menu’s global Recent Items feature isolates the legacy public LSSharedFileList API in LiveRecentListStore. App-specific recent documents and Finder history use separate paths.

## Verification

For 1.3, 971 package tests passed locally. The formatting checks, Xcode package tests and Release build also passed. See the [signed download verification](store/readiness.md). The earlier disposable guest run covered 937 tests including three opt-in benchmarks. See the [cleanup and accessibility audit](testing/cleanup-audit.md) for the UI checks, test environments and remaining hardware limits.

## Distribution

Follow the [publishing guide](store/README.md). The website lives in `site/`. Preview with `python3 -m http.server 8000 --directory site` and run `python3 scripts/check-site.py`. The Pages workflow publishes only that directory on every push to main. Update the download URL and release links when changing versions.
