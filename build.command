#!/bin/zsh
set -eu
cd "$(dirname "$0")"
if [[ -x /Library/Developer/CommandLineTools/usr/bin/swiftc ]]; then
  export DEVELOPER_DIR=/Library/Developer/CommandLineTools
fi
app="../Hand Lens.app"
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/"
swiftc -swift-version 5 -module-cache-path "${TMPDIR:-/tmp}/HandLensModules" -target arm64-apple-macos13.0 -O main.swift Gestures.swift Tracking.swift Drag.swift Tilt.swift Nose.swift -o "$app/Contents/MacOS/HandLens"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
