#!/bin/zsh
# Builds a Release app and packs it as dist/VDeskLayout-<version>.zip with a SHA-256 sum.
# Ad hoc signed, not notarized: users must choose "Open Anyway" the first time.
set -euo pipefail
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
cd "$(dirname "$0")/.."
xcodegen generate --spec App/project.yml --project App -q
xcodebuild -project App/VDeskLayout.xcodeproj -scheme VDeskLayout -configuration Release \
  -derivedDataPath .build/xcode build -quiet
app=.build/xcode/Build/Products/Release/VDeskLayout.app
# Remove debug symbols (they hold the builder's file paths) and re-sign ad hoc.
strip -S -x "$app/Contents/MacOS/VDeskLayout"
codesign --force --deep --sign - "$app"
if LC_ALL=C grep -q -a "$HOME" "$app/Contents/MacOS/VDeskLayout"; then
  echo "STOPP: appen inneholder fortsatt stier fra $HOME" >&2
  exit 1
fi
version=$(defaults read "$PWD/$app/Contents/Info" CFBundleShortVersionString)
mkdir -p dist
zip=dist/VDeskLayout-$version.zip
rm -f "$zip"
ditto -c -k --sequesterRsrc --keepParent "$app" "$zip"
(cd dist && shasum -a 256 "${zip:t}" | tee "${zip:t}.sha256")
