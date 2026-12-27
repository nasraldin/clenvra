#!/bin/zsh
# Disposable guest only. The profile must be new. Never target a pre-existing profile.
set -euo pipefail
cd "$(dirname "$0")/.."
read -r -d '' SETUP <<'EOF' || true
set -e
[[ $(sysctl -n kern.hv_vmm_present) == 1 && $HOME == /Users/admin ]] || exit 1
profile="$HOME/Library/Application Support/Google/Chrome/Default"
fixture="$HOME/Applications/ClenvraResetFixture.app"
cache="$HOME/Library/Caches/com.example.ClenvraResetFixture"
[[ ! -e "${profile:h}" && ! -e "$fixture" && ! -e "$cache" ]] || exit 1
mkdir -p "$profile" "$fixture/Contents/MacOS" "$cache"
echo history-fixture > "$profile/History"
echo cookies-fixture > "$profile/Cookies"
echo saved-fixture > "$profile/Bookmarks"
echo reset-fixture > "$cache/state"
cat > "$fixture/Contents/Info.plist" <<'PLIST'
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.example.ClenvraResetFixture</string>
<key>CFBundleExecutable</key><string>Fixture</string>
<key>CFBundleName</key><string>ClenvraResetFixture</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
</dict></plist>
PLIST
printf 'import AppKit\nlet app = NSApplication.shared\napp.setActivationPolicy(.regular)\napp.run()\n' | xcrun swiftc -o "$fixture/Contents/MacOS/Fixture" -
codesign --force --sign - "$fixture"
# A profile without an installed owner must remain blocked.
browser="$HOME/Applications/ClenvraBrowserFixture.app"
[[ ! -e "$browser" ]] || exit 1
cp -R "$fixture" "$browser"
plutil -replace CFBundleName -string ClenvraBrowserFixture "$browser/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string com.google.Chrome "$browser/Contents/Info.plist"
cp /bin/sleep "$browser/Contents/MacOS/BackgroundFixture"
codesign --force --sign - "$browser"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$browser"
refusal="$HOME/Applications/ClenvraRefusal.app"
[[ ! -e "$refusal" ]] || exit 1
cp -R "$fixture" "$refusal"
plutil -replace CFBundleName -string ClenvraRefusal "$refusal/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string com.example.ClenvraRefusal "$refusal/Contents/Info.plist"
xcrun swiftc -o "$refusal/Contents/MacOS/Fixture" - <<'SWIFT'
import AppKit
final class Delegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply { .terminateCancel }
}
let delegate = Delegate()
let app = NSApplication.shared
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
SWIFT
codesign --force --sign - "$refusal"
open -g "$refusal"
open -g "$fixture"
EOF
read -r -d '' VERIFY <<'EOF' || true
set -e
profile="$HOME/Library/Application Support/Google/Chrome/Default"
[[ ! -e "$profile/History" && $(cat ~/.Trash/History) == history-fixture ]] || exit 1
[[ $(cat "$profile/Cookies") == cookies-fixture && $(cat "$profile/Bookmarks") == saved-fixture ]] || exit 1
[[ -x ~/Applications/ClenvraResetFixture.app/Contents/MacOS/Fixture ]] || exit 1
[[ ! -e ~/Library/Caches/com.example.ClenvraResetFixture/state ]] || exit 1
[[ $(cat ~/.Trash/com.example.ClenvraResetFixture/state) == reset-fixture ]] || exit 1
[[ -x ~/Applications/ClenvraRefusal.app/Contents/MacOS/Fixture ]] || exit 1
echo "History and cache in Trash. Cookies, bookmarks and application intact."
EOF
VM="clenvra-owner-$(uuidgen)"
tart clone "${CLENVRA_UI_VM:-clenvra-ui}" "$VM"
trap 'tart delete "$VM"' EXIT
CLENVRA_UI_VM="$VM" CLENVRA_OWNER_E2E=1 CLENVRA_VM_SETUP=$SETUP CLENVRA_VM_VERIFY=$VERIFY \
  scripts/ui-tests-vm.sh ClenvraUITests/OwnerCleanupE2EUITests
