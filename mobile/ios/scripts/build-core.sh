#!/usr/bin/env bash
# Builds the Rust core (mobile/core) for iPhone and the Simulator (Apple silicon and Intel) and writes what the Xcode project
# links into mobile/ios/Generated:
#   lib/ios/libdevil_music_core.a            aarch64-apple-ios
#   lib/ios-simulator/libdevil_music_core.a  aarch64-apple-ios-sim and x86_64-apple-ios in one
#   include/DevilMusicCoreFFI.h, include/module.modulemap   the C module the bindings import
#   DevilMusicCore.swift                     the UniFFI Swift bindings, compiled into the app
# Needs a Mac with Xcode and rustup targets aarch64-apple-ios, aarch64-apple-ios-sim and x86_64-apple-ios.
# CORE_TARGETS="aarch64-apple-ios" builds one platform only.
set -euo pipefail

ios_dir="$(cd "$(dirname "$0")/.." && pwd)"
core_dir="$(cd "$ios_dir/../core" && pwd)"
out="$ios_dir/Generated"
targets="${CORE_TARGETS:-aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios}"
export IPHONEOS_DEPLOYMENT_TARGET="${IPHONEOS_DEPLOYMENT_TARGET:-16.0}"

cd "$core_dir"
for target in $targets; do
  echo "Building the core for $target"
  cargo build --release --lib --target "$target"
done

rm -rf "$out"
mkdir -p "$out/include" "$out/lib"
first=""
for target in $targets; do
  case "$target" in
    aarch64-apple-ios) folder=ios ;;
    aarch64-apple-ios-sim | x86_64-apple-ios) folder=ios-simulator ;;
    *) echo "Unknown target $target" >&2; exit 1 ;;
  esac
  mkdir -p "$out/lib/$folder"
  built="target/$target/release/libdevil_music_core.a"
  library="$out/lib/$folder/libdevil_music_core.a"
  if [ -f "$library" ]; then lipo -create "$library" "$built" -output "$library.both" && mv "$library.both" "$library"; else cp "$built" "$library"; fi
  first="${first:-$target}"
done

# The generator reads the API from a build of the library itself (UniFFI library mode). The API is the same on
# every platform, so a quick build for this Mac serves (the same way the bindings are checked on Windows).
bindings="$(mktemp -d)"
cargo build --lib --features bindgen
cargo run --features bindgen --bin uniffi-bindgen-swift -- \
  "target/debug/libdevil_music_core.a" "$bindings" \
  --swift-sources --headers --modulemap \
  --module-name DevilMusicCoreFFI --modulemap-filename module.modulemap
cp "$bindings/DevilMusicCore.swift" "$out/"
cp "$bindings/DevilMusicCoreFFI.h" "$bindings/module.modulemap" "$out/include/"
rm -rf "$bindings"

echo "Generated:"
find "$out" -type f -exec ls -l {} \;
