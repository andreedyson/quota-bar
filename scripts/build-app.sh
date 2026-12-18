#!/bin/bash
# Builds build/QuotaBar.app, signs it locally and checks that it launches.
#   --install     also copy it to /Applications and launch it from there
#   --no-launch   skip the launch check
set -euo pipefail
cd "$(dirname "$0")/.."

INSTALL=false
LAUNCH=true
for arg in "$@"; do
  case "$arg" in
    --install) INSTALL=true ;;
    --no-launch) LAUNCH=false ;;
    *) echo "Unknown option: $arg" >&2; exit 2 ;;
  esac
done

VERSION="1.1.0"
APP="build/QuotaBar.app"

echo "Building release..."
swift build -c release --product QuotaBar
BIN="$(swift build -c release --show-bin-path)/QuotaBar"

echo "Packaging $APP..."
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/QuotaBar"
if [[ ! -f build/QuotaBar.icns || scripts/make-icon.swift -nt build/QuotaBar.icns ]]; then
  swift scripts/make-icon.swift build/QuotaBar.iconset
  iconutil -c icns build/QuotaBar.iconset -o build/QuotaBar.icns
fi
cp build/QuotaBar.icns "$APP/Contents/Resources/QuotaBar.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>local.quotabar.app</string>
  <key>CFBundleName</key><string>QuotaBar</string>
  <key>CFBundleDisplayName</key><string>QuotaBar</string>
  <key>CFBundleExecutable</key><string>QuotaBar</string>
  <key>CFBundleIconFile</key><string>QuotaBar</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
plutil -lint -s "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"

stop_running() {
  pkill -x QuotaBar 2>/dev/null || return 0
  for _ in {1..20}; do pgrep -x QuotaBar >/dev/null || return 0; sleep 0.1; done
  echo "QuotaBar is still running; quit it and try again." >&2
  exit 1
}

TARGET="$PWD/$APP"
if $INSTALL; then
  stop_running
  TARGET="/Applications/QuotaBar.app"
  rm -rf "$TARGET"
  ditto "$APP" "$TARGET"
  echo "Installed $TARGET"
fi

if $LAUNCH; then
  stop_running
  open "$TARGET"
  sleep 4
  if PID="$(pgrep -x QuotaBar)"; then
    echo "QuotaBar is running (pid $PID): $TARGET"
  else
    echo "QuotaBar did not stay running. See ~/Library/Logs/DiagnosticReports." >&2
    exit 1
  fi
else
  echo "Done: $TARGET"
fi
