#!/usr/bin/env bash
# desk/pack-linux.sh <built deviload> <music-core> <bin folder> <LICENSES> <icon.png> <version> <out folder>
# An AppImage that renews itself, and a Debian package with the same files in /opt/deviload.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"; out="$(mkdir -p "$7" && cd "$7" && pwd)"; version="$6"; work="$(mktemp -d)"; dir="$work/AppDir"
mkdir -p "$dir/usr/bin" "$dir/usr/lib/deviload/core"
cp "$1" "$dir/usr/bin/deviload"; mine="$dir/usr/lib/deviload"
cp "$2" "$mine/core/music-core"; cp -R "$3" "$mine/bin"; cp -R "$here/voices" "$mine/dj"; cp -R "$here/phone" "$mine/phone"; cp -R "$4" "$mine/LICENSES"
chmod +x "$dir/usr/bin/deviload" "$mine/core/music-core" "$mine/bin/"*
cp "$5" "$work/deviload.png"
export QML_SOURCES_PATHS="$here/qml" EXTRA_PLATFORM_PLUGINS="libqwayland.so" EXTRA_QT_MODULES="waylandcompositor;svg" NO_STRIP=1 LINUXDEPLOY_OUTPUT_VERSION="$version"
"$LINUXDEPLOY" --appdir "$dir" --executable "$dir/usr/bin/deviload" --desktop-file "$here/desk/deviload.desktop" --icon-file "$work/deviload.png" --plugin qt
LDAI_OUTPUT="$out/Deviload-$version-x86_64.AppImage" "$LINUXDEPLOY" --appdir "$dir" --output appimage
deb="$work/deb"; mkdir -p "$deb/DEBIAN" "$deb/opt/deviload" "$deb/usr/bin" "$deb/usr/share/applications" "$deb/usr/share/icons/hicolor/256x256/apps"
cp -a "$dir/usr/." "$deb/opt/deviload/"; ln -s /opt/deviload/bin/deviload "$deb/usr/bin/deviload"
cp "$here/desk/deviload.desktop" "$deb/usr/share/applications/deviload.desktop"; cp "$work/deviload.png" "$deb/usr/share/icons/hicolor/256x256/apps/deviload.png"
cat > "$deb/DEBIAN/control" <<C
Package: deviload
Version: $version
Section: sound
Priority: optional
Architecture: amd64
Maintainer: Pronexsteam
Installed-Size: $(du -sk "$deb/opt" | cut -f1)
Depends: libc6 (>= 2.35), libgl1, libegl1, libfontconfig1, libdbus-1-3, libxcb-cursor0, libpulse0
Recommends: libwebkit2gtk-4.1-0
Description: Music, cinema, downloads and editing in one place
C
dpkg-deb --root-owner-group --build "$deb" "$out/Deviload-$version-amd64.deb"
rm -rf "$work"
