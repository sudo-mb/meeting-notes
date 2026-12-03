#!/bin/bash
# Builds build/MeetingNotes.app. TCC permissions need a real bundle with an Info.plist.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
BIN="$(swift build -c release --show-bin-path)"
APP="build/MeetingNotes.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/MeetingNotes" "$APP/Contents/MacOS/MeetingNotes"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Resource bundles produced by dependencies (WhisperKit etc.)
find "$BIN" -maxdepth 1 -name '*.bundle' -exec cp -R {} "$APP/Contents/Resources/" \;

# macOS ties Screen Recording / Microphone grants to the code signature. An ad-hoc signature
# changes on every build, so the prompts return; a real certificate keeps the grant.
if [ -z "${SIGN_ID:-}" ]; then
  SIGN_ID="$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development|Developer ID Application/{print $2; exit}')"
fi
SIGN_ID="${SIGN_ID:--}"
echo "Signing with: $SIGN_ID"
codesign --force --deep --sign "$SIGN_ID" --identifier com.mb.MeetingNotes "$APP"
echo "Built $APP"

# Raycast and Spotlight only index the Applications folders.
mkdir -p "$HOME/Applications"
pkill -x MeetingNotes || true
rsync -a --delete "$APP/" "$HOME/Applications/MeetingNotes.app/"
echo "Installed ~/Applications/MeetingNotes.app"
