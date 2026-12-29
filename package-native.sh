#!/bin/bash
# Package a committed native build. Only --notarize submits anything to Apple.
set -euo pipefail
cd "$(dirname "$0")"

fail() { echo "$*" >&2; exit 1; }
usage="Usage: ./package-native.sh [--notarize]"
[[ $# -le 1 ]] || fail "$usage"
case "${1:-}" in
    "")
        identity="${SIGN_IDENTITY:-Apple Development}"
        suffix="-development"
        ;;
    --notarize)
        identity="${SIGN_IDENTITY:-Developer ID Application}"
        [[ "$identity" == "Developer ID Application"* ]] || fail "Use a Developer ID Application identity."
        [[ -n "${NOTARY_PROFILE:-}" ]] || fail "Set NOTARY_PROFILE to a notarytool Keychain profile name."
        identities="$(security find-identity -v -p codesigning)"
        [[ "$identities" == *"\"$identity"* ]] || fail "No matching Developer ID Application identity in Keychain."
        suffix=""
        ;;
    -h|--help) echo "$usage"; exit 0 ;;
    *) fail "$usage" ;;
esac

[[ "$(uname -m)" == arm64 ]] || fail "Run the macOS 27 build on Apple silicon."
commit="$(git rev-parse HEAD)"
git diff --quiet "$commit" -- build-native.sh package-native.sh Ice Tests LICENSE README.md ||
    fail "Commit the packaging and app changes first. The DMG uses HEAD."
work="$(mktemp -d "${TMPDIR:-/tmp}/my-ice-package.XXXXXX")"
mount="$work/mounted"
mounted=false
cleanup() {
    if [[ "$mounted" == true ]]; then
        diskutil eject "$mount" || { echo "Eject $mount before removing $work" >&2; return; }
    fi
    rm -rf "$work"
}
trap cleanup EXIT

# Use the same source archive for compilation, tests and distribution.
mkdir "$work/source" "$work/image" "$work/output"
git archive --format=tar.gz --prefix=My-Ice/ "$commit" > "$work/source.tar.gz"
tar -xzf "$work/source.tar.gz" -C "$work/source"
(
    cd "$work/source/My-Ice"
    Tests/NativeMenuBar/run.sh
    BUILD_DIR="$work/image" SIGN_IDENTITY="$identity" ./build-native.sh
)
app="$work/image/My Ice.app"
plist="$app/Contents/Info.plist"
version="$(plutil -extract CFBundleShortVersionString raw "$plist")"
build="$(plutil -extract CFBundleVersion raw "$plist")"
name="My-Ice-$version-$build-arm64$suffix"
destination="$PWD/build/$name-${commit:0:8}"
[[ ! -e "$destination" ]] || fail "Already packaged at $destination"
image="$work/output/$name.dmg"
ln -s /Applications "$work/image/Applications"
{
    echo "My Ice $version (build $build) for Apple silicon, macOS 27 or later"
    if [[ -n "$suffix" ]]; then
        echo "Development build for local testing. This disk image has not been notarized."
    fi
    cat <<EOF

Quit My Ice before updating. Drag My Ice to Applications, or replace your
existing copy in its current folder. Eject the disk image and open the
installed copy. Keep only one installed copy.

On first launch, click Allow Access. My Ice has already selected the
Control Center settings file it needs to show and hide app icons.
If you cancel, click the My Ice menu bar icon to try again.
Settings and permissions stay on each Mac.

On macOS 27.0–27.2, My Ice automatically requests control of all apps
when a hidden app is running. Approve in System Settings to connect menus.
You can still show and hide icons if you decline. Choose Retry Menu Access…
from a hidden app’s submenu to ask again.

Source revision $commit
EOF
} > "$work/image/Install My Ice.txt"

signing=(--sign "$identity" --identifier com.wendagu.MyIce.dmg)
if [[ -z "$suffix" ]]; then
    codesign -dv --verbose=4 "$app" 2>&1 | grep '^Authority=Developer ID Application:' >/dev/null ||
        fail "The app is missing a Developer ID Application signature."
    signing+=(--timestamp)
fi
hdiutil create -quiet -fs HFS+ -format UDZO -volname "My Ice" -srcfolder "$work/image" "$image"
codesign "${signing[@]}" "$image"
codesign --verify --strict "$image"
hdiutil verify -quiet "$image"

if [[ -z "$suffix" ]]; then
    xcrun notarytool submit "$image" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$image"
    xcrun stapler validate "$image"
    spctl --assess --type open --context context:primary-signature "$image"
fi

# Test the delivered bytes without launching a second menu bar app.
diskutil image attach --readOnly --nobrowse --mountPoint "$mount" "$image"
mounted=true
[[ "$(readlink "$mount/Applications")" == /Applications ]]
[[ -s "$mount/Install My Ice.txt" && -s "$mount/My Ice.app/Contents/Resources/LICENSE" ]]
codesign --verify --strict -R='identifier "com.wendagu.MyIce"' "$mount/My Ice.app"
cmp "$app/Contents/MacOS/My Ice" "$mount/My Ice.app/Contents/MacOS/My Ice"
ditto "$mount/My Ice.app" "$work/My Ice.app"
diskutil eject "$mount"
mounted=false
codesign --verify --strict "$work/My Ice.app"

mv "$work/source.tar.gz" "$work/output/$name-source.tar.gz"
(
    cd "$work/output"
    shasum -a 256 "$name.dmg" "$name-source.tar.gz" > SHA256SUMS
    shasum -a 256 -c SHA256SUMS
)
mkdir -p build
mv "$work/output" "$destination"
echo "Verified $destination/$name.dmg"
