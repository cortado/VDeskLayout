#!/bin/zsh
# Builds a Release app signed with your own "Apple Development" certificate and installs it in
# /Applications, after a dated backup of the app and its data (~/Backups/VDeskLayout/<time>/).
# Refuses to touch a running VDeskLayout unless --restart is given (ask the user first).
# A stable signature lets macOS keep Accessibility/Automation across rebuilds.
# Never use this build for the public zip: the certificate holds the developer's Apple ID.
set -euo pipefail
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
cd "$(dirname "$0")/.."
identity="${SIGN_IDENTITY:-Apple Development}"
restart=0
[[ "${1:-}" == "--restart" ]] && restart=1
# Never quit a running copy without being told to: the user may be working.
if pgrep -xq VDeskLayout && (( ! restart )); then
  echo "VDeskLayout kjører. Avslutt den selv, eller kjør med --restart (bare når brukeren har sagt ja)." >&2
  exit 1
fi
security find-identity -v -p codesigning | grep -q "$identity" || { echo "Fant ikke signeringsidentitet «$identity»" >&2; exit 1; }
xcodegen generate --spec App/project.yml --project App -q
xcodebuild -project App/VDeskLayout.xcodeproj -scheme VDeskLayout -configuration Release \
  -derivedDataPath .build/xcode-local -allowProvisioningUpdates build -quiet
app=.build/xcode-local/Build/Products/Release/VDeskLayout.app
strip -S -x "$app/Contents/MacOS/VDeskLayout"
codesign --force --deep --sign "$identity" "$app"

stamp=$(date +%Y-%m-%d_%H%M%S)
backup=~/Backups/VDeskLayout/$stamp
mkdir -p "$backup"
data=~/Library/Application\ Support/VDeskLayout
[[ -d /Applications/VDeskLayout.app ]] && ditto /Applications/VDeskLayout.app "$backup/VDeskLayout.app"
[[ -d "$data" ]] && ditto "$data" "$backup/Application Support/VDeskLayout"
old=$( [[ -d /Applications/VDeskLayout.app ]] && defaults read /Applications/VDeskLayout.app/Contents/Info CFBundleShortVersionString || echo "ingen")
new=$(defaults read "$PWD/$app/Contents/Info" CFBundleShortVersionString)
cat > "$backup/MANIFEST.txt" <<MANIFEST
Backup før installasjon av VDeskLayout $new ($stamp)
Forrige versjon: $old
Innhold:
- VDeskLayout.app (fra /Applications)
- Application Support/VDeskLayout (oppsett og vindusminne)
Tilbakerulling: avslutt VDeskLayout, kopier VDeskLayout.app tilbake til /Applications og mappen tilbake til ~/Library/Application Support/.
MANIFEST

was_running=0
if pgrep -xq VDeskLayout; then
  was_running=1
  osascript -e 'tell application id "no.cortado.VDeskLayout" to quit' || pkill -x VDeskLayout
  sleep 1
fi
rm -rf /Applications/VDeskLayout.app
ditto "$app" /Applications/VDeskLayout.app
echo "Installert $new (forrige: $old). Backup: $backup"
(( was_running )) && open /Applications/VDeskLayout.app
exit 0
