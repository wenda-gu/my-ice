#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
xcrun swiftc -warnings-as-errors Ice/NativeMenuBar/*.swift \
    -D NATIVE_ONLY Ice/MenuBar/ControlItem/ControlItemImage{,Set}.swift Ice/UI/IceUI/IceGroupBox.swift \
    Tests/NativeMenuBar/main.swift -o "$tmp/check"
"$tmp/check"
