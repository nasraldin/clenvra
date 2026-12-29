# Clenvra for Mac

Find what’s taking up space, compare files and review each cleanup before it runs. Clenvra is a native, open-source Mac utility for Apple silicon, available in English and Arabic.

**[Download Clenvra 1.3](https://github.com/nasraldin/clenvra/releases/download/v1.3/Clenvra-1.3.dmg)** · [Website](https://nasraldin.github.io/clenvra/) · [User guide](docs/guide.md) · [Release notes](docs/releases/v1.3.md)

![Clenvra Overview in dark mode showing disk usage, memory, network, battery, CPU, GPU and power readings](site/overview.webp)

## Get started

Requires **macOS 26 or later** on Apple silicon. Open the [signed and notarized DMG](https://github.com/nasraldin/clenvra/releases/download/v1.3/Clenvra-1.3.dmg), drag Clenvra into Applications and launch it there. To verify the download, save [SHA256SUMS](https://github.com/nasraldin/clenvra/releases/download/v1.3/SHA256SUMS) beside the DMG and run `shasum -a 256 -c SHA256SUMS` in that folder.

Choose **Scan Everything** for five read-only checks or open a specific tool. Inspect the results and check the selection before confirming an action.

| Workspace | What you can do |
| --- | --- |
| Overview | Monitor live resource use, inspect hardware and open recommendations, Activity or Settings. |
| Clean Up | Use Smart Clean for recommended items or review system junk, browser profiles and recent lists. |
| Files | Expand Downloads folders to select individual files. Find large files, screenshots, exact duplicates and visually similar photos. |
| Storage | Explore the Space Map, mounted disks, SMART readings and local snapshots. |
| Applications | Review updates, backups, uninstall candidates, leftovers, extensions and startup items. |
| System | Inspect processes, security checks and permissions. |
| Developer Tools | Review project builds, caches, simulator runtimes and virtual machines. |

## Smart Clean

Review recommended caches, logs, generated builds, Trash contents and supported developer commands together. Trash is selected by default. Uncheck it to keep those files. Emptying Trash and running cleanup commands are permanent, even when you move other files to Trash.

![Smart Clean recommendations and selection totals](site/smart-clean.webp)

## Safety and privacy

- **Move to Trash** preserves a recovery option. In Activity, use Put Back for eligible files still in the Trash. **Delete Permanently** cannot be undone. Some tool commands, snapshot removals and recent-list operations also bypass the Trash.
- Scans run locally. Activity can include file paths. Optional app update checks may contact vendor feeds, the App Store and Homebrew.
- Protected locations can require Full Disk Access. The optional system helper handles supported administrator tasks. See [permissions and recovery](docs/guide.md#permissions-and-recovery) and the [safety model](docs/architecture/safety-model.md).

## Build and contribute

Open `Clenvra.xcworkspace` in Xcode 27.3, select the Clenvra scheme and choose your signing team. The project uses Swift 6 mode and the local ClenvraKit package with no third-party runtime libraries.

Run `scripts/check.sh` for formatting, package tests and a Release build. Include regression tests and English and Arabic strings with changes. See [developer setup](docs/STATUS.md), [documentation](docs/README.md) and the [separate sandboxed Clenvra Space project](Store/README.md).

[Report a bug](https://github.com/nasraldin/clenvra/issues/new) · [Report a security issue privately](SECURITY.md) · [MIT license](LICENSE)
