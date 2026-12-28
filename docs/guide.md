# Using Clenvra 1.2.1

[Download for Apple silicon](https://github.com/nasraldin/clenvra/releases/download/v1.2.1/Clenvra-1.2.1.dmg) · [Interactive tour](https://nasraldin.github.io/clenvra/) · [Release notes](releases/v1.2.1.md)

## First launch

On macOS 26 or later, open the disk image, drag Clenvra into Applications and open that copy. Quit older copies first. Keep a current backup before removing data.

Overview shows hardware and live system readings. A missing reading means the system did not supply it. **Scan Everything** checks System Junk, Developer Junk, Developer Tools, Startup Items and Security. For personal files, browser data or drive reports, open the individual tool. Back returns one step. Home opens the current group. Use Help for page-specific guidance.

## Clean Up

Open **System Junk** to review caches, logs, installers and backups. Expand groups and inspect the selected paths. Use the footer selection menu to start over. A skipped item may be in use or inaccessible.

For **Browser Cleanup**, choose Scan Browsers, expand a browser and review each profile. Save your work before letting Clenvra quit the browser. Review the refreshed selection and confirm removal separately. If a background process is still running, close it and choose **Check Again**. Clearing cookies can sign you out. Removing sessions can discard tabs. Read warnings about shared history and bookmark databases before continuing.

![Browser scan with results grouped by browser](../site/browser.webp)

Recent Items covers Mac lists. Recent Documents in Apps covers app-specific lists. Clearing a list removes its history and can’t be reversed. Finder may restart when clearing recent folders.

## Files

Start with Large & Old Files or Downloads and inspect the location before removing files. Screenshots has its own review. Duplicates verifies exact matches byte by byte. Similar Photos uses visual similarity and can preselect suggestions. Check every group, including blurry or dark suggestions, and retain originals you want to keep.

## Storage

Space Map shows folder usage as a treemap or sunburst. Mounted Disks shows available volumes. Snapshots allows review of local snapshots. Removing a snapshot can take away a restore point.

Choose **Disk Health → Check Drives**, then select a physical drive. The report shows identification, capacity and available SMART data. Clenvra detects connected and disconnected drives. Refresh manually if a change hasn’t appeared. A USB bridge can hide sensor data. An unavailable reading doesn’t establish drive health. Save Report exports a snapshot. Check identifiers before sharing it.

## Applications and System

Open Applications to inspect installs and related files. Review backups and restore options before resetting or uninstalling. Leftovers, Extensions and Startup Items have separate reviews. App update checks can query external services. System includes Processes, Security and Permissions. Save work before stopping a process and use the settings links to review changes.

## Developer Tools

Developer Junk covers build folders and simulator caches. The Tools tab includes installed runtimes, package managers and tool-managed storage. An older simulator can still be required. Read each command and check the active Docker context before pruning unused cache.

Virtual Machines checks known locations and folders you add. Tart and Lima can report live status when installed. Save work before requesting Stop. Only eligible stopped local machines can be deleted with their managers. Check the command and back up guest data first. Deletion bypasses the Trash. APFS clones can share blocks, so allocated bytes may exceed space actually recovered.

## Permissions and recovery

- If locations are skipped, open System Settings → Privacy & Security → Full Disk Access. Enable the copy in Applications only if you need that access. Quit, reopen and rescan.
- The optional system helper supports specific administrator actions. Keep it disabled if you don’t need them.
- Choose **Move to Trash** where offered. Open Activity from Overview and choose Put Back while the original item is still available. Permanent deletion, clearing lists and tool commands have no Put Back option.
- Activity can contain private paths. Remove identifiers before [reporting an issue](https://github.com/nasraldin/clenvra/issues/new). Use the [security policy](../SECURITY.md) for unsafe deletion or privilege issues.
