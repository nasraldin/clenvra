#!/bin/zsh
# Inspect the distribution payload without installing it.
set -euo pipefail
pkg=${1:?Provide a Clenvra Space Mac App Store package}
tmp=$(mktemp -d)
trap '/bin/rm -rf "$tmp"' EXIT
pkgutil --check-signature "$pkg" > "$tmp/signature"
grep -E '1\. (3rd Party Mac Developer Installer|Mac Installer Distribution): .*\(CZU6ZC4LYQ\)' "$tmp/signature"
pkgutil --expand-full "$pkg" "$tmp/expanded"
app="$tmp/expanded/com.nasraldin.clenvra.space.pkg/Payload/Clenvra Space.app"
codesign --verify --deep --strict "$app"
codesign -dvvv "$app" 2>&1 | grep -E '^Authority=Apple Distribution: .*\(CZU6ZC4LYQ\)$'
codesign -d --entitlements - --xml "$app" > "$tmp/signed.plist"
security cms -D -i "$app/Contents/embedded.provisionprofile" > "$tmp/profile.plist"
python3 -I - "$tmp" "$app" <<'PY'
from datetime import datetime, timezone
import pathlib, plistlib, sys
tmp, app = map(pathlib.Path, sys.argv[1:])
profile = plistlib.loads((tmp/'profile.plist').read_bytes())
actual = plistlib.loads((tmp/'signed.plist').read_bytes())
info = plistlib.loads((app/'Contents/Info.plist').read_bytes())
team = 'CZU6ZC4LYQ'
bundle = 'com.nasraldin.clenvra.space'
identifier = 'com.apple.application-identifier'
expected = {
    identifier: team + '.' + bundle,
    'com.apple.developer.team-identifier': team,
    'com.apple.security.app-sandbox': True,
    'com.apple.security.files.user-selected.read-only': True,
    'com.apple.security.files.bookmarks.app-scope': True,
}
if info['CFBundleIdentifier'] != bundle or actual != expected:
    sys.exit('The distribution identity or entitlement set changed.')
if (profile['Entitlements'].get(identifier) != expected[identifier] or profile.get('ProvisionedDevices')
    or profile.get('ProvisionsAllDevices') or profile['ExpirationDate'].replace(tzinfo=timezone.utc) <= datetime.now(timezone.utc)):
    sys.exit('Invalid, expired or non-Store profile.')
print('Verified Mac App Store package', info['CFBundleShortVersionString'], 'build', info['CFBundleVersion'])
PY
shasum -a 256 "$pkg"
