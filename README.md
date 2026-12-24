<div align="center">

# QuotaBar

Track your remaining Claude Code, Codex, and Antigravity quota and see when each limit resets.

![macOS 15+](https://img.shields.io/badge/macOS-15%2B-black?style=flat-square&logo=apple)
![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-M1%E2%80%93M4-333333?style=flat-square)
![Swift 6](https://img.shields.io/badge/Swift-6.0%2B-F05138?style=flat-square&logo=swift&logoColor=white)
![License: MIT](https://img.shields.io/badge/License-MIT-blue?style=flat-square)

[![Download QuotaBar v1.0.0 for Apple silicon](https://img.shields.io/badge/Download_v1.0.0-macOS_ARM64_ZIP-167347?style=for-the-badge)](https://github.com/andreedyson/quota-bar/releases/download/v1.0.0/QuotaBar-v1.0.0-macos-arm64.zip)

[Latest release](https://github.com/andreedyson/quota-bar/releases/latest) · [Installation and first launch](#set-it-up)

Version 1.0.0 runs in the menu bar. [Build from source](#build-from-source) for the notch interface shown below.

<br />

<img src="docs/notch-closed.png" width="420" alt="QuotaBar collapsed around the MacBook notch showing a live remaining quota ring on the left and reset countdown with awake dot on the right">

<br />

<img src="docs/notch-busy.png" width="560" alt="QuotaBar expanded notch showing a Burn Now recommendation, labeled quota bars with pace marks, reset times, and live Mac health dock">

*The screenshots use sample data. On external displays, QuotaBar appears at the top center of the screen.*

</div>

---

## Read your quota

The left side of the notch shows how much quota you have left. The right side shows the next reset and whether QuotaBar is keeping your Mac awake. The collapsed notch hugs the camera cutout tightly to leave room for your app menus and menu bar icons; turn off **Show Timer in Notch** in the gear menu for even more space. Hover over the notch or click it to see your five-hour and weekly limits. Click outside the panel or press `Esc` to close it. You can also press `⌃⌥Q` in any app to open or close it.

Each bar shows the percentage left and turns red at 10% or less. A dimmed five-hour bar means the week is used up. The tick marks how much you would have left at an even pace. If the bar falls short of the tick, QuotaBar estimates when you'll run out and how much you can use per hour or day until the reset. It averages usage since the window opened, so a warning after an early burst can disappear later.

QuotaBar recommends using expiring banked resets first. Next, it checks for unused quota about to reset. Otherwise, it recommends the provider with the most room to spare.

To follow one provider instead, click the pin on its row. It moves to the top of the list, and the banner and collapsed notch track it even after it runs out. Click the pin again to return to automatic picks.

To change the order, drag a row up or down. The pinned provider stays on top.

### Track usage manually

Click a provider to enter or paste usage. QuotaBar reads `39% used` as 61% left and `39%` as 39% left. Review the result before you apply it.

Codex reports banked resets. For Claude Code, add them by hand. Antigravity shows only the Gemini group and omits the separate Claude and GPT group. Its row also shows the email `agy` is signed in to, which can differ from the account used in other apps. The email is blurred until you click it. Click again to hide it, or turn off **Blur Account Email** in the gear menu to always show it.

## Keep your Mac awake

Soft Awake keeps the Mac and its display awake while the lid is open. Choose one hour, three hours, the next five-hour reset, or no time limit.

Lid-Closed Mode keeps the Mac running with the lid shut. The amber `Won't sleep` badge stays visible while it's on.

> [!WARNING]
> Turn off Lid-Closed Mode before putting your Mac in a bag. It can overheat. Quitting or uninstalling QuotaBar leaves this setting on. To restore sleep in Terminal, run `sudo pmset -a disablesleep 0`.

Guard shows the thermal state, chip and battery temperatures, and system load. It flags high processor use, memory pressure, and low disk space. QuotaBar reads temperatures through an undocumented Apple interface. If a macOS update removes it, Guard still shows the thermal state.

<table>
  <tr>
    <th align="center">Guard</th>
    <th align="center">Provider settings</th>
  </tr>
  <tr>
    <td align="center" valign="top">
      <img src="docs/notch-warning.png" width="380" alt="QuotaBar Guard tab warning state with high chip and battery temperatures, top CPU process, and Lid-Closed Mode active">
      <br />
      <sub>Open Guard to choose when QuotaBar should turn off Soft Awake.</sub>
    </td>
    <td align="center" valign="top">
      <img src="docs/notch-editing.png" width="380" alt="QuotaBar inline provider editor showing the usage source, quick paste, sliders, pace summary, and banked resets">
      <br />
      <sub>Click a provider to check your pace, edit banked resets, or paste usage.</sub>
    </td>
  </tr>
</table>

## Set it up

QuotaBar requires an Apple silicon Mac with macOS 15 or later.

### Homebrew

If you use [Homebrew](https://brew.sh), run this command in Terminal.

```sh
brew install --cask andreedyson/tap/quotabar
```

Open QuotaBar from Applications. To update, quit QuotaBar and run `brew upgrade --cask quotabar`.

### Direct download

Open the [latest release](https://github.com/andreedyson/quota-bar/releases/latest) and download the macOS arm64 ZIP under **Assets**. Skip the source archives. Unzip it, drag **QuotaBar.app** to Applications, and open it there. To update, quit and replace the app. Your settings stay in your Library.

### Build from source

Install Apple's Command Line Tools with `xcode-select --install` and check that `swift --version` reports Swift 6 or later.

```sh
git clone https://github.com/andreedyson/quota-bar.git
cd quota-bar
scripts/build-app.sh --install
```

This copies QuotaBar to `/Applications` and starts it. Leave out `--install` to only build and run `build/QuotaBar.app`.

To update a source install, run `git pull --ff-only` and repeat `scripts/build-app.sh --install`.

## First launch

QuotaBar has no Dock icon. In v1.0.0, click the menu bar icon. In the source build, hover over the notch, click it, or press `⌃⌥Q`.

If macOS blocks the app, check that the download came from the official release page. QuotaBar uses an ad hoc signature and lacks Apple notarization. If you trust the download, open System Settings, select **Privacy & Security**, and click **Open Anyway**. Keep system protections enabled.

### Connect a provider

For automatic quota updates, install the provider's command-line tool and sign in. Run the corresponding command in Terminal to check your login. You can also enter usage by hand. Tracking quota requires no administrator access.

| Provider | Check | It works if you see |
|---|---|---|
| Claude Code | `claude -p "/usage"` | `Current session: …% used` |
| Codex | `codex login status` | `Logged in using ChatGPT` |
| Antigravity | `agy usage` | `Weekly Limit Remaining` |

If `agy` is not found, try `~/.gemini/bin/agy usage`.

### Notch or menu bar

Click the gear and choose **Show QuotaBar In** to use the notch, a menu bar icon, or both. The icon shows the percentage left for the current pick; turn off **Show Percentage in Menu Bar** to show only the icon. Clicking it opens the same panel at the top center of that display.

If a crowded menu bar hides the icon, press the keyboard shortcut or open QuotaBar again from Applications.

### Keyboard shortcut

`⌃⌥Q` opens and closes QuotaBar from any app. Click the gear and choose **Keyboard Shortcut** to switch to `⌃⌥U` or `⌃⌥⌘Q`, or to turn it off. It needs no Accessibility permission. If another app has claimed the shortcut, QuotaBar tells you to pick a different one.

### Notch controls

Click the gear on the right to turn on **Launch at Login**, toggle **Show Timer in Notch** for a narrower collapsed notch, or toggle **Blur Account Email**. Click the bell and allow notifications for five-hour resets, expiring banked resets, heat, and battery alerts.

To hide a provider, click it, open **Options**, and choose **Hide Provider**. To delete it, click the trash icon at the top. To track several Claude accounts, click `+`. Click it and open **Usage from** to see each `~/.claude-*` folder.

QuotaBar uses the icons of installed Claude, ChatGPT, and Antigravity apps. A colored dot means QuotaBar couldn't find the app icon.

### If a provider says "Not updating"

Click the provider to see the error. QuotaBar looks for tools in `~/.local/bin`, `~/.gemini/bin`, `/opt/homebrew/bin`, and `/usr/local/bin`. If the tool works in Terminal but lives elsewhere, create a link in one of those folders. For Codex, run:

```sh
mkdir -p ~/.local/bin
ln -s "$(command -v codex)" ~/.local/bin/codex
```

## Privacy and safety

QuotaBar asks the provider tools for usage every five minutes, or every minute while the notch is open. These checks don't spend quota. The tools use your existing login and contact their own services. QuotaBar makes no network requests, collects no analytics, and never asks for, reads, or stores your tokens. The Antigravity email comes from the log of that usage check; QuotaBar deletes the log right away and keeps the email only in memory.

QuotaBar saves your settings and usage in `~/Library/Application Support/QuotaBar/state.json`.

Only Lid-Closed Mode asks for administrator access. macOS prompts you for a password to run `pmset -a disablesleep 1` when you enable it and `pmset -a disablesleep 0` when you disable it.

QuotaBar is an independent project. Anthropic, OpenAI, and Google have no affiliation with it and do not endorse it. Use it for your own accounts and check each provider's current terms.

## Uninstall

In Guard, turn off **Lid-Closed Mode**. If you already removed QuotaBar with this setting on, run `sudo pmset -a disablesleep 0` to restore sleep.

Disable **Launch at Login** if you enabled it, then quit QuotaBar.

- If you installed with Homebrew, run `brew uninstall --cask quotabar`.
- If you downloaded the ZIP or built from source, move QuotaBar from Applications to the Trash.

Both methods keep your settings. To delete them, choose **Go to Folder** from Finder's **Go** menu and move `~/Library/Application Support/QuotaBar` to the Trash. Homebrew users can remove the app, preferences, and data in one step with `brew uninstall --cask --zap quotabar`.

## Development

```sh
swift test                 # parsers, recommendation engine, pace, state changes
scripts/build-app.sh       # build and run build/QuotaBar.app
```

The models, parsers, pace calculations, and recommendations live in `Sources/QuotaBarCore`. The SwiftUI views, notch window, usage updates, power monitoring, and notifications live in `Sources/QuotaBar`.

To save sample screenshots without provider logos, run:

```sh
build/QuotaBar.app/Contents/MacOS/QuotaBar --render-previews build/previews --no-logos
```

Omit `--no-logos` to include icons. Use `--open` on a normal launch to expand the notch. Set `QUOTABAR_STATE_DIR` to keep test data in a separate folder.

Use `@ViewState` for compatibility with Apple's Command Line Tools. The macOS 27 SDK implements `@State` as a macro that requires full Xcode. See `Theme.swift`.

## Publish a release

1. Add `HOMEBREW_TAP_TOKEN` to the repository's GitHub Actions secrets. Grant the token read and write access to **Contents** only for `andreedyson/homebrew-tap`.
2. Set the version in `scripts/build-app.sh`.
3. Run **Test and release** manually on the branch. This tests the app on Apple silicon, builds the ZIP, and checks both a fresh Homebrew install and an upgrade from v1.0.0.
4. Once the checks pass, tag the reviewed commit with the matching version, such as `v1.1.0`. Push the tag to publish the ZIP and SHA-256 checksum and update the Homebrew tap.

If the tap update fails after publication, update the tap with the published checksum. Keep the original release files.

After the first automated release, point the download badge at `https://github.com/andreedyson/quota-bar/releases/latest/download/QuotaBar-macos-arm64.zip` and remove the version number from the badge.

### Check the download before announcing it

The automated test starts the executable directly. To check Finder and Gatekeeper, sign in to a fresh Mac account and download the ZIP in Safari. Follow the first-launch instructions and check the security prompt. Confirm that QuotaBar refreshes usage for a signed-in provider. Then quit and uninstall the app.

## License

[MIT](LICENSE)
