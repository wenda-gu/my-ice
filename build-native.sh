#!/bin/bash
# Build just the macOS 27 path without fetching the legacy target's packages.
set -euo pipefail
cd "$(dirname "$0")"
out="$(mktemp -d "${TMPDIR:-/tmp}/my-ice.XXXXXX")"
trap 'rm -rf "$out"' EXIT
app="$out/My Ice.app"
mkdir -p "$app/Contents/"{MacOS,Resources}
xcrun swiftc -target "$(uname -m)-apple-macos27.0" -parse-as-library -O -D NATIVE_ONLY \
    Ice/MenuBar/ControlItem/ControlItemImage{,Set}.swift \
    Ice/Main/IceApp.swift Ice/NativeMenuBar/*.swift Ice/UI/IceUI/IceGroupBox.swift \
    -o "$app/Contents/MacOS/My Ice"
xcrun actool Ice/Assets.xcassets --compile "$app/Contents/Resources" --platform macosx \
    --minimum-deployment-target 27.0 --app-icon AppIcon --output-partial-info-plist "$app/Contents/Info.plist"
plist="$app/Contents/Info.plist"
plutil -insert CFBundleIdentifier -string com.wendagu.MyIce "$plist"
plutil -insert CFBundleExecutable -string "My Ice" "$plist"
plutil -insert CFBundleName -string "My Ice" "$plist"
plutil -insert CFBundlePackageType -string APPL "$plist"
plutil -insert CFBundleVersion -string 1 "$plist"
plutil -insert CFBundleShortVersionString -string 0.11.12 "$plist"
plutil -insert LSMinimumSystemVersion -string 27.0 "$plist"
plutil -insert LSUIElement -bool true "$plist"
cp LICENSE "$app/Contents/Resources/"
identity="${SIGN_IDENTITY:-Apple Development}"
signing=(--force --options runtime --sign "$identity")
if [[ "$identity" == "Developer ID Application"* ]]; then
    signing+=(--timestamp)
fi
codesign "${signing[@]}" "$app"
codesign --verify --strict "$app"
dest="${BUILD_DIR:-$HOME/Library/Developer/MyIce}"
mkdir -p "$dest"
if [[ -e "$dest/My Ice.app" ]]; then
    if pgrep -x "My Ice" >/dev/null; then
        echo "Quit My Ice before replacing the build." >&2
        exit 1
    fi
    [[ "$(plutil -extract CFBundleIdentifier raw "$dest/My Ice.app/Contents/Info.plist")" == com.wendagu.MyIce ]]
    mv "$dest/My Ice.app" "$out/previous.app"
fi
if ! mv "$app" "$dest/My Ice.app"; then
    if [[ -d "$out/previous.app" ]]; then mv "$out/previous.app" "$dest/My Ice.app"; fi
    exit 1
fi
codesign --verify --strict "$dest/My Ice.app"
echo "Built $dest/My Ice.app"
