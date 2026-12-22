#!/usr/bin/env bash
# desk/pack-win.sh <built DevilMusic.exe> <music-core.exe> <bin folder> <LICENSES> <out folder>
# The folder the installer takes, and the same thing the portable zip holds.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"; out="$5"; mkdir -p "$out/core"
cp "$1" "$out/deviload.exe"; cp "$2" "$out/core/music-core.exe"; cp -R "$3" "$out/bin"; cp -R "$here/voices" "$out/dj"; cp -R "$here/phone" "$out/phone"; cp -R "$4" "$out/LICENSES"
windeployqt --release --no-translations --no-compiler-runtime --no-system-d3d-compiler --qmldir "$here/qml" "$out/deviload.exe"
# The styles of buttons nobody asked for: the player draws its own.
for style in Fusion Imagine Material Universal FluentWinUI3 Windows; do rm -rf "$out/qml/QtQuick/Controls/$style" "$out"/Qt6QuickControls2$style*.dll; done
rm -f "$out/dxcompiler.dll" "$out/dxil.dll" "$out/icuuc.dll"
# The C++ library beside the program: no second installer, no administrator.
crt="$(ls -d "$(cygpath -u "$VCToolsRedistDir")"/x64/Microsoft.VC*.CRT | tail -1)"; for dll in msvcp140 msvcp140_1 msvcp140_2 vcruntime140 vcruntime140_1; do cp "$crt/$dll.dll" "$out/"; done
