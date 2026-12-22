#!/usr/bin/env bash
# desk/pack-linux.sh <built deviload> <music-core> <bin folder> <LICENSES> <icon.png> <version> <out folder>
# An AppImage that renews itself, and a Debian package with the same files in /opt/deviload.
# LINUXDEPLOY and APPIMAGE_PLUGIN name the tools; linuxdeploy-plugin-qt stands in PATH.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"; out="$(mkdir -p "$7" && cd "$7" && pwd)"; version="$6"; work="$(mktemp -d)"; dir="$work/AppDir"; mine="$dir/usr/lib/deviload"
cp "$5" "$work/deviload.png"
export NO_STRIP=1 ARCH=x86_64
# The player and its Qt. Nothing else is in there yet: linuxdeploy rewrites every program it finds, and yt-dlp does not survive that.
mkdir -p "$dir/usr/bin"; cp "$1" "$dir/usr/bin/deviload"; chmod +x "$dir/usr/bin/deviload"
QML_SOURCES_PATHS="$here/qml" EXTRA_PLATFORM_PLUGINS="libqwayland.so" EXTRA_QT_MODULES="waylandcompositor;svg" \
  "$LINUXDEPLOY" --appdir "$dir" --executable "$dir/usr/bin/deviload" --desktop-file "$here/desk/deviload.desktop" --icon-file "$work/deviload.png" --plugin qt
mkdir -p "$mine/core"
cp "$2" "$mine/core/music-core"; cp -R "$3" "$mine/bin"; cp -R "$here/voices" "$mine/dj"; cp -R "$here/phone" "$mine/phone"; cp -R "$4" "$mine/LICENSES"
chmod +x "$mine/core/music-core" "$mine/bin/"*

# The Debian package asks the system for WebKitGTK, so the helper takes everything from there.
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
Depends: libc6 (>= 2.35), libgl1, libegl1, libopengl0, libfontconfig1, libdbus-1-3, libxcb-cursor0, libpulse0, libwebkit2gtk-4.1-0
Description: Music, cinema, downloads and editing in one place
C
dpkg-deb --root-owner-group --build "$deb" "$out/Deviload-$version-amd64.deb"

# The AppImage cannot ask for anything. What a system may lack lies in "spare" and is used only when it is missing there:
# the helper is linked with WebKitGTK for the sign-in windows and would not start at all without it.
spare="$mine/spare"; mkdir -p "$spare/web" "$spare/gl" "$work/helper"
"$LINUXDEPLOY" --appdir "$work/helper" --executable "$2" || echo "linuxdeploy ended with $?"
cp -a "$work/helper/usr/lib/." "$spare/web/"; ls "$spare/web/"libwebkit2gtk-4.1.so.0* > /dev/null
cp -L /usr/lib/x86_64-linux-gnu/libOpenGL.so.0 "$spare/gl/"
cat > "$spare/has" <<'H'
# has <library>: whether this system brings it.
has() {
  for one in /sbin/ldconfig /usr/sbin/ldconfig ldconfig; do "$one" -p 2>/dev/null | grep -qF "$1" && return 0; done
  for one in /usr/lib/x86_64-linux-gnu /usr/lib64 /lib64 /usr/lib; do [ -e "$one/$1" ] && return 0; done
  return 1
}
H
mv "$mine/core/music-core" "$mine/core/music-core-linux"
cat > "$mine/core/music-core" <<'H'
#!/bin/sh
here="$(dirname "$(readlink -f "$0")")"; . "$here/../spare/has"
has libwebkit2gtk-4.1.so.0 || export LD_LIBRARY_PATH="$here/../spare/web${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
exec "$here/music-core-linux" "$@"
H
rm -f "$dir/AppRun"
cat > "$dir/AppRun" <<'H'
#!/bin/sh
here="$(dirname "$(readlink -f "$0")")/usr"; . "$here/lib/deviload/spare/has"
has libOpenGL.so.0 || export LD_LIBRARY_PATH="$here/lib/deviload/spare/gl${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
exec "$here/bin/deviload" "$@"
H
chmod +x "$dir/AppRun" "$mine/core/music-core"
LDAI_OUTPUT="$out/Deviload-$version-x86_64.AppImage" LINUXDEPLOY_OUTPUT_VERSION="$version" "$APPIMAGE_PLUGIN" --appdir "$dir"
test -s "$out/Deviload-$version-x86_64.AppImage"
rm -rf "$work"
