#!/bin/bash
# Run only on a disposable GitHub-hosted Mac.
set -euo pipefail
[[ "${GITHUB_ACTIONS:-}" == true && "${RUNNER_ENVIRONMENT:-}" == github-hosted ]]
app=/Applications/QuotaBar.app
state="$HOME/Library/Application Support/QuotaBar"
[[ ! -e "$app" && ! -e "$state" ]]
export HOMEBREW_NO_AUTO_UPDATE=1
brew tap-new --no-git local/quotabar-test
tap=$(brew --repository local/quotabar-test)
mkdir -p "$tap/Casks"
cask="$tap/Casks/quotabar.rb"
name=local/quotabar-test/quotabar
launch() {
  codesign --verify --strict "$app"
  "$app/Contents/MacOS/QuotaBar" &
  pid=$!
  sleep 6
  kill -0 "$pid"
  kill "$pid"
  wait "$pid" || [[ $? == 143 ]]
}
# Exercise an upgrade from the original public release.
scripts/cask.sh 1.0.0 https://github.com/andreedyson/quota-bar/releases/download/v1.0.0/QuotaBar-v1.0.0-macos-arm64.zip \
  4c58bbb97294d7df28202a4b2b4898e5b86725fa57b50fbfb1d55f052ed4fd52 > "$cask"
brew install --cask "$name"
mkdir -p "$state"
touch "$state/keep"
version=$(plutil -extract CFBundleShortVersionString raw build/QuotaBar.app/Contents/Info.plist)
scripts/cask.sh "$version" "file://$PWD/build/QuotaBar-macos-arm64.zip" > "$cask"
brew upgrade --cask "$name"
test "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" = "$version"
test -f "$state/keep"
launch
brew uninstall --cask quotabar
[[ ! -e "$app" && -f "$state/keep" ]]
rm -rf "$state"
brew install --cask "$name"
launch
brew uninstall --cask quotabar
test ! -e "$app"
