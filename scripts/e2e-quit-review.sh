#!/bin/zsh
# Exercise Cancel and Quit against a throwaway Cocoa application. Never confirm deletion.
set -euo pipefail
cd "$(dirname "$0")/.."
name="ClenvraFixture$(uuidgen)"
bundle="$HOME/Applications/$name.app"
mkdir -p "$HOME/Applications"
mkdir "$bundle"
cleanup() {
    if [[ -n "${child:-}" ]] && [[ "$(ps -p "$child" -o comm= || true)" == "$bundle/Contents/MacOS/$name" ]]; then
        kill "$child" || true
    fi
    rm -rf -- "$bundle"
}
trap cleanup EXIT
mkdir -p "$bundle/Contents/MacOS"
cat > "$bundle/Contents/Info.plist" <<EOF
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.example.$name</string>
<key>CFBundleExecutable</key><string>$name</string>
<key>CFBundleName</key><string>$name</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
</dict></plist>
EOF
xcrun swiftc -o "$bundle/Contents/MacOS/$name" - <<'SWIFT'
import AppKit
let app = NSApplication.shared
app.setActivationPolicy(.regular)
app.run()
SWIFT
codesign --force --sign - "$bundle"
"$bundle/Contents/MacOS/$name" &
child=$!
TEST_RUNNER_CLENVRA_QUIT_FIXTURE="$name" TEST_RUNNER_CLENVRA_QUIT_BUNDLE="$bundle" xcodebuild -workspace Clenvra.xcworkspace -scheme Clenvra \
  -derivedDataPath .build/auditUI -destination 'platform=macOS,arch=arm64' test -only-testing:ClenvraUITests/QuitReviewUITests
