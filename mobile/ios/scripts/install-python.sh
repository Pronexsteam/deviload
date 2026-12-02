#!/usr/bin/env bash
# Xcode build phase of the app (project.yml, postBuildScripts): puts the embedded Python into the app bundle as
# CPython's iOS guide asks, with the utils.sh that ships in Python.xcframework:
#   python/lib/python3.13          the standard library
#   Frameworks/<module>.framework  each compiled module as a framework (iOS loads code only from frameworks), with
#                                  a .fwork file where the .so was
#   python/app                     yt-dlp, certifi and deviload_bridge.py
# Run scripts/fetch-python.sh first. When the build signs nothing (CI), the frameworks are signed ad hoc; the
# sideloading tool signs them again with the listener's certificate.
set -eo pipefail

vendor="$PROJECT_DIR/Vendor"
if [ ! -f "$vendor/Python.xcframework/build/utils.sh" ]; then
  echo "error: Python.xcframework is missing; run mobile/ios/scripts/fetch-python.sh first" >&2
  exit 1
fi
if [ -z "${EXPANDED_CODE_SIGN_IDENTITY:-}" ]; then
  export EXPANDED_CODE_SIGN_IDENTITY="-"
  export EXPANDED_CODE_SIGN_IDENTITY_NAME="ad hoc"
fi
export PLATFORM_FAMILY_NAME="${PLATFORM_FAMILY_NAME:-iOS}"

# shellcheck source=/dev/null
source "$vendor/Python.xcframework/build/utils.sh"
install_python Vendor/Python.xcframework

mkdir -p "$CODESIGNING_FOLDER_PATH/python/app"
rsync -a --delete "$vendor/python-app/" "$CODESIGNING_FOLDER_PATH/python/app/"
cp "$PROJECT_DIR/Python/deviload_bridge.py" "$CODESIGNING_FOLDER_PATH/python/app/"
echo "Python in the app: $(du -sh "$CODESIGNING_FOLDER_PATH/python" | cut -f1), $(ls -d "$CODESIGNING_FOLDER_PATH/Frameworks/"*.framework | wc -l | tr -d ' ') frameworks"
