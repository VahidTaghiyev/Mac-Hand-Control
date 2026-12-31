#!/bin/zsh
set -eu
cd "${0:A:h:h}"
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)
if [[ -n "${1:-}" && "$1" != "v$version" ]]; then
  echo "Release tag must match v$version" >&2
  exit 1
fi
zsh scripts/build.command
cd build
app='Hand Lens.app'
archive="Hand-Lens-$version-arm64.zip"
"$app/Contents/MacOS/HandLens" --self-test
check=$(mktemp -d ./validation.XXXXXXXX)
trap 'rm -rf -- "$check"' EXIT
ditto -c -k --norsrc --noextattr --keepParent "$app" "$check/$archive"
ditto -x -k "$check/$archive" "$check"
codesign --verify --strict "$check/$app"
cmp ../Resources/Info.plist "$check/$app/Contents/Info.plist"
cmp ../Resources/HandLens.icns "$check/$app/Contents/Resources/HandLens.icns"
"$check/$app/Contents/MacOS/HandLens" --self-test > /dev/null
mv "$check/$archive" .
shasum -a 256 "$archive" > "$archive.sha256"
shasum -a 256 -c "$archive.sha256"
