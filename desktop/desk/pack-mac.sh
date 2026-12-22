#!/usr/bin/env bash
# desk/pack-mac.sh <built Deviload.app> <music-core> <bin folder> <LICENSES> <icon.icns> <out folder>
# The finished app: Qt inside, the helper, the engines, the DJ's voice and the phone's page in Resources.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"; app="$1"; out="$6"; mkdir -p "$out"
macdeployqt "$app" -qmldir="$here/qml" -verbose=1
res="$app/Contents/Resources"; mkdir -p "$res/core"
cp "$2" "$res/core/music-core"; cp -R "$3" "$res/bin"; cp -R "$here/voices" "$res/dj"; cp -R "$here/phone" "$res/phone"; cp -R "$4" "$res/LICENSES"; cp "$5" "$res/icon.icns"
chmod +x "$res/core/music-core" "$res/bin/"*
# Signed for this computer only ("-"): Apple's own certificate is not there, but an app with no signature at all does not start on Apple processors.
find "$res/core" "$res/bin" -type f -perm +111 -exec codesign --force --sign - {} \;
codesign --force --deep --sign - "$app"
codesign --verify --deep "$app"
version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")"
ditto -c -k --keepParent "$app" "$out/Deviload-$version-macos.zip"
tar -C "$(dirname "$app")" -czf "$out/Deviload-$version-macos.app.tar.gz" "$(basename "$app")"
