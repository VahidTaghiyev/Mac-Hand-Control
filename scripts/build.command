#!/bin/zsh
set -eu
cd "${0:A:h:h}"
if [[ -z "${DEVELOPER_DIR:-}" && -x /Library/Developer/CommandLineTools/usr/bin/swiftc ]]; then
  export DEVELOPER_DIR=/Library/Developer/CommandLineTools
fi

# Build a fresh bundle so a failed compile cannot leave a partially updated app.
mkdir -p build
stage=$(mktemp -d build/staging.XXXXXXXX)
app="$stage/Hand Lens.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/HandLens.icns "$app/Contents/Resources/"
cp Resources/Info.plist "$app/Contents/"
# Ship the self-test entry point so the downloaded app can be verified offline.
swiftc -swift-version 5 -module-cache-path "${TMPDIR:-/tmp}/HandLensModules" \
  -target arm64-apple-macos13.0 -O Sources/HandLens/**/*.swift Tests/*.swift \
  -o "$app/Contents/MacOS/HandLens"
codesign --force --sign "${HAND_LENS_SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
if [[ -d "build/Hand Lens.app" ]]; then
  mv "build/Hand Lens.app" "$stage/previous.app"
fi
mv "$app" build/
rm -rf -- "$stage"
