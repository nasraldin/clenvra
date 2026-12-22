#!/bin/zsh
# Test and inspect a local archive. --export creates a local App Store Connect package, never an upload.
set -euo pipefail
cd "$(dirname "$0")/../.."
[[ $# == 0 || ( $# == 1 && $1 == --export ) ]] || { echo "Usage: $0 [--export]" >&2; exit 2; }
out="$PWD/.build/Store"
archive="$out/ClenvraSpace.xcarchive"
app="$archive/Products/Applications/Clenvra Space.app"
mkdir -p "$out"
project=(-project Store/ClenvraSpace.xcodeproj -scheme ClenvraSpace -derivedDataPath "$out/DerivedData" -quiet)
xcrun swift-format lint --recursive --strict Store/App Store/Tests Store/UITests
xcodebuild "${project[@]}" -destination "platform=macOS,arch=$(uname -m)" test
xcodebuild "${project[@]}" -configuration Release -destination 'generic/platform=macOS' -archivePath "$archive" archive
codesign --verify --deep --strict "$app"
nm -u "$app/Contents/MacOS/Clenvra Space" > "$out/imports.txt"
if grep -E '(_renameatx_np|_unlinkat|_LSSharedFileList|_SMAppService|_AuthorizationCreate|_posix_spawn)' "$out/imports.txt"; then
  echo "Unexpected filesystem modification, helper or process APIs in Store executable" >&2
  exit 1
fi
codesign -d --entitlements - --xml "$app" > "$out/entitlements.plist"
python3 -I - "$app" "$out/entitlements.plist" <<'PY'
import pathlib, plistlib, sys
bundle = pathlib.Path(sys.argv[1]) / 'Contents'
info = plistlib.loads((bundle / 'Info.plist').read_bytes())
actual = plistlib.loads(pathlib.Path(sys.argv[2]).read_bytes())
expected = {
    'com.apple.security.app-sandbox': True,
    'com.apple.security.files.user-selected.read-only': True,
    'com.apple.security.files.bookmarks.app-scope': True,
}
for key in ('com.apple.application-identifier', 'com.apple.developer.team-identifier'):
    actual.pop(key, None)
if actual != expected:
    sys.exit(f'Unexpected signed entitlements: {actual}')
if info.get('CFBundleIdentifier') != 'com.nasraldin.clenvra.space' or not info.get('CFBundleIconName'):
    sys.exit('Incorrect application identity or missing icon')
if list((bundle/'MacOS').iterdir()) != [bundle/'MacOS'/'Clenvra Space'] or (bundle/'Library').exists():
    sys.exit('Unexpected executable or helper content')
for lang in ('ar', 'en'):
    if not (bundle / 'Resources' / (lang+'.lproj') / 'Localizable.strings').is_file():
        sys.exit(f'Missing localization: {lang}')
print('Verified sandbox, read-only folder access, scoped bookmarks, app identity and resources.')
PY
echo "Local archive: $archive"
if [[ "${1:-}" == --export ]]; then
  # Automatic provisioning is restricted to the explicit Store export.
  [[ "$(plutil -extract destination raw Store/ExportOptions.plist)" == export ]] || exit 2
  xcodebuild -exportArchive -archivePath "$archive" -exportPath "$out/Export" \
    -exportOptionsPlist Store/ExportOptions.plist -allowProvisioningUpdates
  scripts/store/verify-package.sh "$out/Export/Clenvra Space.pkg"
fi
