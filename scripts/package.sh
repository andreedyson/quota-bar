#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/build-app.sh --no-launch
app=build/QuotaBar.app
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
[[ "${1:-v$version}" == "v$version" ]] || { echo "Expected tag v$version" >&2; exit 1; }
lipo -verify_arch arm64 "$app/Contents/MacOS/QuotaBar"
zip=build/QuotaBar-macos-arm64.zip
rm -f "$zip"
ditto -c -k --keepParent "$app" "$zip"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
ditto -x -k "$zip" "$work"
installed="$work/QuotaBar.app"
codesign --verify --strict "$installed"
"$installed/Contents/MacOS/QuotaBar" --render-previews "$work/previews" --no-logos
test -s "$work/previews/notch-closed.png"
(cd build && shasum -a 256 QuotaBar-macos-arm64.zip > QuotaBar-macos-arm64.zip.sha256)
