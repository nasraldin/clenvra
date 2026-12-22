#!/bin/zsh
# Capture SwiftUI views with sample files inside the sandbox, in English and Arabic.
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p .build
run=$(mktemp -d "$PWD/.build/SpaceScreenshots.XXXXXX")
TEST_RUNNER_SPACE_SCREENSHOTS=1 xcodebuild test -quiet -project Store/ClenvraSpace.xcodeproj \
  -scheme ClenvraSpace -derivedDataPath .build/Space -destination "platform=macOS,arch=$(uname -m)" \
  -only-testing:SpaceTests/StoreScreenshots -resultBundlePath "$run/Test.xcresult"
xcrun xcresulttool export attachments --path "$run/Test.xcresult" --output-path "$run/images" >/dev/null
python3 -I - "$run/images" <<'PY'
from pathlib import Path
import json, shutil, subprocess, sys
source = Path(sys.argv[1])
files = {item['suggestedHumanReadableName'].split('_')[0]: source / item['exportedFileName']
         for test in json.loads((source / 'manifest.json').read_text()) for item in test.get('attachments', [])}
for language in ['en', 'ar']:
    destination = Path('docs/store/space/screenshots') / language
    destination.mkdir(exist_ok=True, parents=True)
    for index, page in enumerate(['map', 'largest', 'duplicates'], 1):
        image = files[f'space-{language}-{page}']
        metadata = subprocess.check_output(['sips', '-g', 'pixelWidth', '-g', 'pixelHeight', '-g', 'hasAlpha', str(image)], text=True)
        if not any(f'pixelWidth: {w}' in metadata and f'pixelHeight: {h}' in metadata for w, h in [(1280,800),(2560,1600)]) or 'hasAlpha: no' not in metadata:
            sys.exit(metadata)
        shutil.copyfile(image, destination / f'{index:02d}-{page}.jpg')
PY
