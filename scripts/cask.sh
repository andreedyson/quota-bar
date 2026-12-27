#!/bin/bash
set -euo pipefail
version=${1:?version required}
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 1
sha=${3:-$(cut -d ' ' -f1 build/QuotaBar-macos-arm64.zip.sha256)}
url="https://github.com/andreedyson/quota-bar/releases/download/v#{version}/QuotaBar-macos-arm64.zip"
url=${2:-$url}
cat <<RUBY
cask "quotabar" do
  version "$version"
  sha256 "$sha"

  url "$url"
  name "QuotaBar"
  desc "AI quota tracker with reset alerts and system monitoring"
  homepage "https://github.com/andreedyson/quota-bar"

  depends_on arch: :arm64
  depends_on macos: ">= :sequoia"

  app "QuotaBar.app"

  zap trash: [
    "~/Library/Application Support/QuotaBar",
    "~/Library/Preferences/local.quotabar.app.plist",
  ]

  caveats <<~EOS
    QuotaBar is not notarized. See the README for first-launch instructions.
    Before uninstalling, turn off Lid-Closed Mode in Guard and quit QuotaBar.
  EOS
end
RUBY
