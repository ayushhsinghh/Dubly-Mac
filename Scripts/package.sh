#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash Scripts/deps.sh
swift build -c release
ort=Vendor/onnxruntime-osx-arm64-1.22.0
app=dist/Dubly.app
mkdir -p .build/Dubly.iconset "$app/Contents/"{MacOS,Resources,Frameworks}
swift Scripts/Icon.swift
iconutil -c icns .build/Dubly.iconset -o "$app/Contents/Resources/Dubly.icns"
cp Resources/Info.plist "$app/Contents/"
cp -R Resources/{gtcrn_simple.onnx,licenses} "$app/Contents/Resources/"
cp "$ort"/{LICENSE,ThirdPartyNotices.txt} "$app/Contents/Resources/licenses/"
cp .build/release/Dubly "$app/Contents/MacOS/"
lib="$app/Contents/Frameworks/libonnxruntime.1.22.0.dylib"
cp "$ort/lib/libonnxruntime.1.22.0.dylib" "$lib"
codesign --force --sign "${SIGN_IDENTITY:--}" "$lib"
codesign --force --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --strict --deep "$app"
stage=$(mktemp -d "$PWD/.build/disk.XXXXXX")
trap 'rm -rf -- "$stage"; rm -f -- "$stage.iso" "$stage.iso.dmg"' EXIT
ditto "$app" "$stage/Dubly.app"
ln -s /Applications "$stage/Applications"
ditto -c -k --sequesterRsrc --keepParent "$app" dist/Dubly-Mac.zip
hdiutil makehybrid -hfs -hfs-volume-name Dubly -o "$stage.iso" "$stage"
image="$stage.iso"
if [[ -f "$stage.iso.dmg" ]]; then image="$stage.iso.dmg"; fi
hdiutil convert "$image" -format UDZO -o dist/Dubly-Mac.dmg -ov
hdiutil verify dist/Dubly-Mac.dmg
