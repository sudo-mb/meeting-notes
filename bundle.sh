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
# Resource bundles produced by dependencies (WhisperKit etc.)
find "$BIN" -maxdepth 1 -name '*.bundle' -exec cp -R {} "$APP/Contents/Resources/" \;

# SIGN_ID: a stable certificate keeps granted permissions across rebuilds; "-" is ad-hoc.
codesign --force --deep --sign "${SIGN_ID:--}" --identifier com.mb.MeetingNotes "$APP"
echo "Built $APP"

# Raycast and Spotlight only index the Applications folders.
mkdir -p "$HOME/Applications"
pkill -x MeetingNotes || true
rsync -a --delete "$APP/" "$HOME/Applications/MeetingNotes.app/"
echo "Installed ~/Applications/MeetingNotes.app"
