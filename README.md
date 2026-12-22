<div align="center">
  <img src="docs/assets/clenvra.png" width="128" height="128" alt="Clenvra app icon">
  <h1>Clenvra</h1>
  <p>Find what’s filling your Mac, review what you can remove, and reclaim disk space.</p>
  <p><strong><a href="https://github.com/nasraldin/clenvra/releases/download/v1.0.0/Clenvra-1.0.0.dmg">Download Clenvra 1.0.0 for Mac (.dmg)</a></strong></p>
  <p>Apple silicon · macOS 26 or later · English &amp; العربية</p>
  <p>
    <a href="https://github.com/nasraldin/clenvra/releases/tag/v1.0.0">Release notes</a> ·
    <a href="https://github.com/nasraldin/clenvra/releases/download/v1.0.0/SHA256SUMS">SHA-256 checksum</a> ·
    <a href="docs/store/screenshots/ar">لقطات الشاشة بالعربية</a> ·
    <a href="#build-from-source">Build from source</a>
  </p>
</div>

![Clenvra Overview showing free disk space, scan results and cleanup recommendations](docs/store/screenshots/en/01-overview.png)

## Get started

1. [Download the disk image](https://github.com/nasraldin/clenvra/releases/download/v1.0.0/Clenvra-1.0.0.dmg), open it, and drag **Clenvra** to **Applications**. If you’re upgrading, quit Clenvra first and replace the old copy.
2. Open Clenvra and choose **Scan Everything** in Overview. The scan is read-only.
3. Open a recommendation, review the selected files, and confirm the items you want to remove.

The Mac app is signed with Developer ID and the disk image is notarized by Apple. No Xcode installation is required to run it.

<details>
<summary>Verify the download</summary>

Save the [checksum file](https://github.com/nasraldin/clenvra/releases/download/v1.0.0/SHA256SUMS) beside the DMG. In Terminal, run this command from that folder.

```sh
shasum -a 256 -c SHA256SUMS
```

The expected result is `Clenvra-1.0.0.dmg: OK`.

</details>

## What you can do

| Task | In Clenvra |
| --- | --- |
| **Find large files** | Explore folders with a treemap or sunburst. Sort downloads by age, kind, or source website. |
| **Compare copies** | Verify exact duplicates byte by byte and keep one copy. Review visually similar photos separately. |
| **Clean up disk space** | Review caches, logs, old installers, disk images, device backups, and browser data. |
| **Manage apps** | See why a file is associated with an app, review leftovers after uninstalling, and inspect startup items and extensions. |
| **Clean development tools** | Find Xcode build data, simulator runtimes, package caches, and project build folders. Review tool commands before running them. |
| **Check system health** | Inspect memory pressure, CPU use, battery status, local Time Machine snapshots, and security settings. |

Clenvra supports light and dark appearances, keyboard shortcuts, VoiceOver labels, and a right-to-left Arabic interface.

| Storage map | Cleanup in Arabic |
| :---: | :---: |
| [![Storage visualization](docs/store/screenshots/en/03-storage.png)](docs/store/screenshots/en/03-storage.png) | [![Arabic cleanup review with right-to-left layout](docs/store/screenshots/ar/02-cleanup.png)](docs/store/screenshots/ar/02-cleanup.png) |

[English screenshots](docs/store/screenshots/en) · [لقطات الشاشة بالعربية](docs/store/screenshots/ar)

### Developer storage

**Developer → Junk → Scan** also checks tool-managed storage. Installed simulator platforms come from Xcode’s `simctl`. “Older” means a newer version of that platform is installed. An older version may still be needed for testing. Removal requires confirmation and uses the runtime UUID. The separate Simulator caches category contains temporary files.

**Developer → Tools** shows package managers, Go build cache, Docker build cache and model storage. Docker cleanup prunes all unused build cache in the selected Docker context. Tool commands bypass the Trash. Recognized Xcode caches under `/private/tmp` appear in Junk for review after an hour of inactivity.

**Virtual Machines → Scan** checks common VM locations. Add Folder checks the direct children of another location. Tart and Lima report live status when their command-line tools are available. Other disks and bundles may have unknown status. Modification time is not a last-use date. APFS clones may share blocks, so allocated sizes can overstate space freed. Review offers a command to copy for stopped local Tart and Lima machines. Clenvra never runs it. Use the VM manager for other providers.

## Before you clean

**Review the checkboxes.** Similar Photos preselects suggestions, including photos it considers blurry or dark. Use **Choose Photos → Clear Selection** to start with an empty selection.

Clenvra checks file identity again before removal and skips items that changed since the scan. Ordinary file cleanup moves items to the Trash. Use **Activity → Put Back** to restore eligible items while they’re still there.

> [!WARNING]
> Emptying the Trash, clearing recent lists, deleting snapshots, and some developer cleanup commands can permanently remove data. Keep a current backup.

Read the [safety model](docs/architecture/safety-model.md) for details on protected paths, exclusions, and restore checks.

## Privacy and permissions

- **Local scans.** Clenvra has no analytics or telemetry. Activity history can include file paths and stays on your Mac.
- **Optional update checks.** When you enable and run app update checks, Clenvra can contact vendor feeds, the App Store, and Homebrew to look up versions.
- **Full Disk Access.** macOS can hide protected folders such as Mail and Safari data. Grant access in **System Settings → Privacy & Security** if you want Clenvra to scan those locations.
- **System Helper.** Some system-wide tasks require administrator approval. You can use Clenvra without installing the helper.

## Build from source

Clenvra uses Swift 6 and SwiftUI. The app and its local ClenvraKit package have no third-party runtime dependencies. The 1.0.0 release was built with Xcode 27.3.

```sh
git clone https://github.com/nasraldin/clenvra.git
cd clenvra
open Clenvra.xcworkspace
```

Select the **Clenvra** scheme, choose your signing team if needed, and press **⌘R**.

Run `scripts/check.sh` for formatting checks, package tests, and a Release build. For graphical tests, [set up a disposable macOS VM](docs/STATUS.md#setting-up-on-a-new-mac) and run `scripts/ui-tests-vm.sh`. Cleanup tests that remove files belong in a disposable VM with sample data.

[Architecture](docs/architecture/technical-architecture.md) · [Testing](docs/testing/test-strategy.md) · [Benchmarks](docs/testing/benchmarks.md) · [Documentation](docs/README.md)

## Contributing

[Report a bug](https://github.com/nasraldin/clenvra/issues/new) with your macOS version, Clenvra version, and steps to reproduce it. Remove private paths and personal information from screenshots and logs.

For pull requests, include regression tests, preserve the cleanup safeguards, translate user-facing strings into English and Arabic, and run `scripts/check.sh`. Please discuss new dependencies before adding them.

## Credits and license

[Mole](https://github.com/tw93/Mole) and MacSai informed the [feature research](docs/research).

[MIT License](LICENSE) © 2026 Nasr Aldin
