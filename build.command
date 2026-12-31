#!/bin/zsh
set -eu
cd "$(dirname "$0")"
if [[ -x /Library/Developer/CommandLineTools/usr/bin/swiftc ]]; then
  export DEVELOPER_DIR=/Library/Developer/CommandLineTools
fi
app="build/Hand Lens.app"
mkdir -p "$app/Contents/MacOS"
mkdir -p "$app/Contents/Resources"
cp HandLens.icns "$app/Contents/Resources/"
cp Info.plist "$app/Contents/"
swiftc -swift-version 5 -module-cache-path "${TMPDIR:-/tmp}/HandLensModules" -target arm64-apple-macos13.0 -O main.swift Gestures.swift Tracking.swift Drag.swift Tilt.swift Nose.swift Diagnostics.swift MotionTests.swift Preview.swift MouseAccess.swift -o "$app/Contents/MacOS/HandLens"
# Use the same trusted identity on each build when available.
identity="${HAND_LENS_SIGN_IDENTITY:--}"
if [[ "$identity" == "-" ]]; then
  echo "Local ad hoc build. Changed binaries may require new mouse access in System Settings." >&2
fi
# Remove only the local Finder override when replacing it with the embedded icon.
if [[ -f "$app/"$'Icon\r' ]]; then
  mv "$app/"$'Icon\r' "$(mktemp -d)/"
  xattr -d com.apple.FinderInfo "$app" 2>/dev/null || true
fi
codesign --force --sign "$identity" "$app"
codesign --verify --strict "$app"
