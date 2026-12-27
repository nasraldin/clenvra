# Cleanup and dialog verification

Verification for the Clenvra 1.2.1 changes on Apple silicon. The host ran macOS 27.3.1. Guest and hardware checks below ran in separate sessions. The published 1.2 disk image predates these changes.

## What changed

- Applications, Reset, Browser, Recent Documents and rule-based cleanup now offer a separate quit review for identifiable running apps. Cancel leaves the app open. Confirm requests a normal quit, waits for exit and refreshes the review. An app that refuses or takes too long to quit stays protected. Removing data takes a separate decision.
- The review watches for app launches. The deletion engine independently checks ownership and file identity. Homebrew removal checks the reviewed bundle again before invoking a command.
- Rescanning keeps choices across categories and drops vanished items. Mixed cleanup can move ordinary items to Trash while deleting selected Trash contents permanently. Reports keep the two byte totals separate.
- App-owned sheets share a rounded surface and button styling. Decision dialogs use a common layout with an icon, a short message and explicit actions. macOS owns file pickers and authorization prompts.

## Verification record

| Check | Observed result |
| --- | --- |
| `scripts/check.sh` | Strict formatting and Release build passed. Xcode reported 934 package tests passed, zero failed and three performance tests skipped. |
| Local Release signature | `codesign --verify --strict --deep` passed. This checks the local app signature only. |
| Navigation and search | 11 navigation tests and four search tests passed. Navigation opened 25 sections in English and Arabic in light and dark mode. Search checked each section and exercised Overview search and Escape. |
| Accessibility | All 25 main sections passed the guest Xcode audit in light and dark mode with the exclusions documented in `AccessibilityAuditUITests.swift`. The audit waits for scan progress and completion banners to disappear. It measures contrast from a single window capture per screen and excludes table labels outside the viewport. |
| `scripts/e2e-quit-review.sh` | A disposable Cocoa app stayed open after Cancel. After Quit, the app exited and Move to Trash became available. Cancelling removal preserved the bundle. |
| Filesystem integration | Temporary fixtures exercised Trash and permanent removal, app backups, browser selection, changed files, owner checks, mixed cleanup and rescans. Homebrew commands used a test double. |

## Disposable macOS 26.6.2 guest

The UI runner used Xcode 27.1 and a fresh Tart clone with a read-only project share. The checks ran in separate targeted batches. Each destructive case used guest data. The tests below describe the exercised paths, including retries after failures.

| Flow | Evidence |
| --- | --- |
| Browser | Cancel preserved the history selection. Confirm moved only the seeded Chrome history to Trash. Cookies and bookmarks retained their contents. The fixture used a registered test bundle and a synthetic profile. A profile with no registered owner stayed blocked. A separate test ran a background executable inside the browser fixture. Clenvra offered Check Again, kept deletion disabled, and restored selection on rescan after the process exited. |
| Reset | The ellipsis menu was missing from the accessibility tree. A native menu label restored access. The test selected Reset, confirmed Quit, verified process exit, then confirmed Trash. The cache moved and the application stayed installed. |
| Refused quit | A Cocoa fixture rejected termination. Clenvra showed Check Again, kept both removal buttons disabled and left the process and bundle intact. |
| Recent Items | An isolated check ran before another test could relaunch Clenvra and add it to Recent Applications. Both result banners dismissed. Recent applications and documents were empty, Finder restarted, TextEdit’s list moved to Trash and the two test documents were unchanged. Switching tabs repeatedly kept the app running. |
| Application leftovers | A trashed app’s matching support folder left the Library and appeared in Trash. |
| External Trash | The test cleared the suggested selection, searched for one offscreen item on the attached APFS image, confirmed permanent deletion and checked that path on disk. |
| Photos | The test used Select None, selected one dark image and checked Trash. The other images matched the originals byte for byte. |
| Developer Tools | The xrOS and tvOS runtimes disappeared from simctl, but Details failed to open. After the decorative banner border stopped intercepting clicks, the watchOS removal opened a Finished report, Done closed it and simctl listed only the two original iOS runtimes. |
| Homebrew | A one-off UI test uninstalled a locally packaged cask with backup disabled. Its app, Caskroom directory and installed cask entry disappeared. |
| VM deletion | A one-off test selected a stopped Tart machine, cancelled, confirmed the selection persisted and deleted it. Both the Tart inventory and machine directories retained the other fixture. |
| Permissions | The read-only page check passed without presenting an inaccessible permissions database as empty. |
| Navigation | Activity Help opened in the shared sheet and its Done button was accessible. About and the inspector header, reopening Disk Health, dismissing the initial permission guide and returning to a VM scan passed in the guest. |

## Privileged operations and live device changes

A second disposable macOS 26.6.2 guest ran Developer ID builds accepted by Gatekeeper. These checks used the guest console and normal System Settings approval dialogs. No privacy database was edited. The base image had System Integrity Protection disabled, which made it possible to read protected paths without an explicit grant.

| Flow | Observed result |
| --- | --- |
| System Helper | Verified installation, approval, disabling and reapproval in Login Items, then removal. Returning to Settings refreshed the open pane. Checked the service state independently with launchctl. |
| Startup Items | Disabled a running test LaunchDaemon through Clenvra and the macOS authorization dialog. The job stopped, the disabled flag was set and the plist was retained. |
| Complete uninstall | Installed a guest-only package with a root-owned application and support directory. Chose Uninstall, disabled backup and confirmed permanent removal. Checked both paths, Trash and the installer receipt. The ordinary Delete action offered only the default selection. |
| Full Disk Access | The old check reported access while System Settings had no grant. With the revised check, turning the switch off and reopening showed the warning. Enabling access and reopening cleared it. A read-only query confirmed the bundle-specific grant changed from 0 to 2. This confirms the displayed grant, not OS enforcement with SIP enabled. |
| Mounted disks | Attached a writable APFS image while the page was open, inspected its details, ejected it in the app, remounted it and verified the test file. Detaching it outside the app closed its inspector and returned to the empty state. A controlled overlap test reproduced stale scan results before the fix and passed afterward. |

## Running VM shutdown

The host ran `DisposableShutdownUITests.testCancelThenStop` against a named disposable Tart clone. Cancelling left Stop available. Confirming the same name produced the success notice and removed Stop. Tart independently reported the clone stopped. The clone was deleted and the resumed CI guest responded to a command. The separate CI job stayed running.

The first attempt timed out synthesizing keyboard input into Search. The passing test locates the Stop button by exact VM name without typing. It does not cover Search.

## Full Disk Access with SIP enabled

A separate disposable clone booted macOS 26.6.2 (25G83) after enabling System Integrity Protection in Recovery. The guest reported SIP enabled before and after testing. The signed Clenvra build ran from Applications without a privileged helper. All permission changes used System Settings.

| Action | Observed result |
| --- | --- |
| Start with access off | Overview warned that access was off. System → Permissions showed the access prompt and opened the correct settings pane. |
| Enable access and choose Quit & Reopen | The guide reported access on and Overview cleared the warning. Permissions read 40 grants across six services. Searching for Clenvra showed one Full Disk Access grant. |
| Revoke access and choose Quit & Reopen | Overview restored the warning. Permissions returned to the access prompt without showing the previous grants. |
| Repeat both changes using Later and Refresh | The same process loaded grants after approval and returned to the prompt after revocation. Overview showed access off again. This behavior was observed on this guest only. |

## Physical USB SSD

The host detected a 2 TB ExFAT volume through a USB enclosure. Clenvra identified the external SSD and displayed the same volume format and free space as macOS. The enclosure reported SMART as unsupported. The health report showed unavailable readings. No report was saved and no file contents were inspected.

The opt-in `PhysicalCheckUITests.testDrive` takes `TEST_RUNNER_CLENVRA_EJECT_VOLUME_UUID` from the xcodebuild environment. Use only an idle test drive with no other volumes in use. Check open files from the host before running it. The UI test runner cannot enumerate other processes. The test checks the UUID and inspector path, invokes normal Eject, then checks the success notice, tile removal, inspector dismissal and mount path disappearance.

After eject the host reported both partitions unmounted. The still-connected device remained visible to Disk Health. Disk Health now listens for whole-device changes through Disk Arbitration in addition to volume notifications, since unplugging an already unmounted device does not produce another volume unmount.

The new observer received both arrival and removal for an unmounted RAM disk. The physical disconnect UI test timed out while macOS still reported the ejected USB device connected. Automatic dismissal of the report on physical unplug remains unverified.

## Browser drafts and performance tests

In a disposable macOS 26.6.2 guest, Safari opened a local form with a modified draft and a page-leave warning. Cancelling Clenvra’s quit review left Safari running. Confirming Quit triggered Safari’s own warning. Stay on Page preserved the draft in the same process. Clenvra timed out with Check Again and deletion stayed disabled. Retrying Quit and choosing Leave Page closed Safari and refreshed the review with nothing selected. The history database remained in place and Trash was empty.

The guest package run passed all 937 tests with the [three opt-in performance tests](benchmarks.md) enabled. The synthetic scan counted 100,000 files and 1,010 directories. These checks establish completion and counts, not a performance baseline for physical hardware.

## Regression and appearance checks

The full Xcode run passed 961 tests with zero failures. Nine opt-in cases were skipped in that invocation. The five cleanup scenarios and the Recent Items test passed in separate guest runs. The privileged helper, live Tart shutdown and physical drive tests above were separate hardware or system checks.

Screenshot review after that run caught a light footer in dark windows and a clipped Space Map at 1024 × 768. The layout and footer fixes passed the dark accessibility sweep and the package tests again. A repeat of the full plan was stopped during light mode. The signed build was then checked manually with Space Map open through light → dark → light, including the selection menu and scan target. The entire suite was not repeated after the final appearance changes.

## Remaining coverage

Thunderbolt and external SMART passthrough still require compatible hardware. Managed-device policies, unsaved work in browsers other than Safari and other virtualization providers remain outside this pass.
