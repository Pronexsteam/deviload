#!/bin/bash
# What the downloader of other sites runs on, into the app (not kept in git):
#   jniLibs/…/libpython3.13.so and its OpenSSL   CPython for Android as Chaquopy builds it (Maven Central, PSF licence)
#   jniLibs/…/libdeviload_python.so              python/bridge.c, built here
#   assets/python.zip                            lib/python3.13 (standard library) and app (yt-dlp, certifi, the bridge)
# yt-dlp and certifi are the releases pinned for the iPhone. Every file is checked against the SHA-256 written here.
# usage: bash tools/python.sh <folder for the downloaded files> <python 3>
set -e
here=$(cd "$(dirname "$0")/.." && pwd); got="$1"; python="${2:-python}"
TARGET=3.13.16-0; YTDLP=2026.11.23
maven="https://repo.maven.apache.org/maven2/com/chaquo/python/target/$TARGET/target-$TARGET"
mkdir -p "$got"
take() {
  [ -f "$got/$1" ] || curl -fsSL --retry 3 -o "$got/$1" "$2"
  echo "$3 *$got/$1" | sha256sum -c -
}
take arm64-v8a.zip "$maven-arm64-v8a.zip" fae8cfd4d3910b6f978b22279fe820c0c6ba49d0ea20f7b106aa6130f1c8f355
take stdlib-pyc.zip "$maven-stdlib-pyc.zip" 170942687a810350589202a65b4ee3b4b4c6344c5ddd750cdef35ab6cb727066
take yt-dlp "https://github.com/yt-dlp/yt-dlp/releases/download/$YTDLP/yt-dlp" e8665ed64d6b9172773e812f891fb707a0cb1ee8d9ef4fc1acb00cabee4c5256
take certifi.whl "https://files.pythonhosted.org/packages/6d/39/5eec3296860b94ac20bb8ed807725b88f6adfab3f343df592afd975f5f86/certifi-2026.11.20-py3-none-any.whl" 7422df25243767b9877031a2248cb14d09ddac9beee846f4cef3d5c9191d488f

work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
"$python" -I "$here/tools/python-pack.py" "$got" "$here" "$work"
libs="$here/app/src/main/jniLibs/arm64-v8a"; bin="${NDK:-/i/Android/ndk/28.2.13676358}/toolchains/llvm/prebuilt/windows-x86_64/bin"
"$bin/clang.exe" --target=aarch64-linux-android26 -shared -fPIC -O2 -Wall -Wextra -Wl,-z,defs -Wl,-z,max-page-size=16384 -s \
  -I "$(cygpath -m "$work/include/python3.13")" -o "$(cygpath -m "$libs/libdeviload_python.so")" "$(cygpath -m "$here/python/bridge.c")" -L "$(cygpath -m "$libs")" -lpython3.13
ls -la "$libs" "$here/app/src/main/assets/python.zip"
