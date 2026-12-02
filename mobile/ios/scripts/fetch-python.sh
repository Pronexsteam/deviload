#!/usr/bin/env bash
# Fetches what the app's link downloader runs on into mobile/ios/Vendor (not kept in git; cached in CI):
#   Python.xcframework     BeeWare's Python-Apple-support build of CPython 3.13 for iOS, with its standard library
#                          (the tests, IDLE, Tkinter and the like removed)
#   python-app/yt_dlp      the pinned yt-dlp release (its pure-Python zipapp, unpacked)
#   python-app/certifi     Mozilla's CA bundle: Python on iOS has no system trust store of its own
# Every download is checked against the SHA-256 written here. scripts/install-python.sh (an Xcode build phase)
# copies all of it into the app. Needs curl, shasum, tar and python3 (any version, for unzipping).
set -euo pipefail

PYTHON_TAG="3.13-b18"
PYTHON_ASSET="Python-3.13-iOS-support.b18.tar.gz"
PYTHON_SHA256="d06acf2a9c7964a8689566353a0e707402eff822037de5e29ba0e16040f7047d"
YTDLP_VERSION="2026.11.23"
YTDLP_SHA256="e8665ed64d6b9172773e812f891fb707a0cb1ee8d9ef4fc1acb00cabee4c5256"
CERTIFI_VERSION="2026.11.20"
CERTIFI_SHA256="7422df25243767b9877031a2248cb14d09ddac9beee846f4cef3d5c9191d488f"
CERTIFI_URL="https://files.pythonhosted.org/packages/6d/39/5eec3296860b94ac20bb8ed807725b88f6adfab3f343df592afd975f5f86/certifi-2026.11.20-py3-none-any.whl"

ios_dir="$(cd "$(dirname "$0")/.." && pwd)"
vendor="$ios_dir/Vendor"
wanted="python $PYTHON_TAG, yt-dlp $YTDLP_VERSION, certifi $CERTIFI_VERSION"
if [ -f "$vendor/VERSIONS" ] && [ "$(cat "$vendor/VERSIONS")" = "$wanted" ] && [ -f "$vendor/Python.xcframework/build/utils.sh" ]; then
  echo "Vendor is up to date: $wanted"
  exit 0
fi

rm -rf "$vendor"
downloads="$vendor/downloads"
mkdir -p "$downloads" "$vendor/python-app"

fetch() {
  local url="$1" out="$2" sum="$3"
  echo "Fetching $url"
  curl -fsSL --retry 3 --retry-delay 5 -o "$out" "$url"
  echo "$sum  $out" | shasum -a 256 -c -
}

fetch "https://github.com/beeware/Python-Apple-support/releases/download/$PYTHON_TAG/$PYTHON_ASSET" "$downloads/python.tar.gz" "$PYTHON_SHA256"
mkdir -p "$downloads/python"
tar -xzf "$downloads/python.tar.gz" -C "$downloads/python"
mv "$downloads/python/Python.xcframework" "$vendor/Python.xcframework"
cat "$downloads/python/VERSIONS" 2>/dev/null || true

# What yt-dlp never needs: tests, IDLE, Tkinter, turtle, ensurepip, the docs data, and the test extension modules.
stdlib="$vendor/Python.xcframework/lib/python3.13"
test -d "$stdlib"
rm -rf "$stdlib/test" "$stdlib/idlelib" "$stdlib/tkinter" "$stdlib/turtledemo" "$stdlib/ensurepip" "$stdlib/pydoc_data" \
  "$stdlib/lib2to3" "$stdlib/turtle.py" "$stdlib/__phello__"
find "$vendor/Python.xcframework" -path '*/lib-dynload/*' \( -name '_test*' -o -name 'xx*' -o -name '_ctypes_test*' -o -name '_xxtestfuzz*' \) -print -delete
find "$vendor/Python.xcframework" -name '__pycache__' -type d -prune -exec rm -rf {} +

# yt-dlp: the release's zipapp, checked here and against the release's own SHA2-256SUMS, unpacked.
fetch "https://github.com/yt-dlp/yt-dlp/releases/download/$YTDLP_VERSION/yt-dlp" "$downloads/yt-dlp" "$YTDLP_SHA256"
curl -fsSL --retry 3 -o "$downloads/SHA2-256SUMS" "https://github.com/yt-dlp/yt-dlp/releases/download/$YTDLP_VERSION/SHA2-256SUMS"
grep -E "^$YTDLP_SHA256 +\*?yt-dlp$" "$downloads/SHA2-256SUMS"
fetch "$CERTIFI_URL" "$downloads/certifi.whl" "$CERTIFI_SHA256"
python3 - "$downloads/yt-dlp" "$downloads/certifi.whl" "$vendor/python-app" <<'PY'
import sys, zipfile
program, wheel, target = sys.argv[1:]
for archive, prefix in ((program, "yt_dlp/"), (wheel, "certifi/")):
    with zipfile.ZipFile(archive) as bundle:
        names = [n for n in bundle.namelist() if n.startswith(prefix) and ".." not in n.split("/")]
        assert names, f"{prefix} missing in {archive}"
        bundle.extractall(target, members=names)
        print(f"{prefix}: {len(names)} files")
PY
ls "$vendor/python-app/yt_dlp/extractor" | grep -c . | xargs echo "yt-dlp extractor files:"
test -f "$vendor/python-app/yt_dlp/extractor/lazy_extractors.py" && echo "yt-dlp has lazy extractors" || echo "yt-dlp has no lazy extractors"

rm -rf "$downloads"
echo "$wanted" > "$vendor/VERSIONS"
echo "Vendor:"
ls "$vendor" "$vendor/Python.xcframework" "$vendor/Python.xcframework/build"
du -sh "$vendor/Python.xcframework" "$vendor/Python.xcframework"/* "$vendor/python-app"
