#!/bin/bash
# The Kotlin side of the core (made from the built library) and the library itself, stripped, into the app.
# usage: bash tools/bindings.sh <core.bat> <target folder>
set -e
here=$(cd "$(dirname "$0")/.." && pwd); core="$1"; target="$2"
so="$target/aarch64-linux-android/release/libdevil_music_core.so"
out="$target/kotlin"; rm -rf "$out"; mkdir -p "$out" "$here/app/src/main/jniLibs/arm64-v8a"
cmd.exe //c "$(cygpath -w "$core")" run --features bindgen --bin uniffi-bindgen -- generate --library "$(cygpath -m "$so")" --language kotlin --no-format --out-dir "$(cygpath -m "$out")"
cp "$out/com/pronexsteam/devilmusic/core/devil_music_core.kt" "$here/app/src/main/java/com/pronexsteam/devilmusic/core/"
/i/Android/ndk/28.2.13676358/toolchains/llvm/prebuilt/windows-x86_64/bin/llvm-strip.exe --strip-unneeded -o "$here/app/src/main/jniLibs/arm64-v8a/libdevil_music_core.so" "$so"
ls -la "$here/app/src/main/jniLibs/arm64-v8a"
