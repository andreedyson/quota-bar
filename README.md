<div align="center">

# QuotaBar

**Live AI quota, pace marks, and a thermal-aware Mac awake guard — built for your MacBook notch.**

![macOS 15+](https://img.shields.io/badge/macOS-15%2B-black?style=flat-square&logo=apple)
![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-M1%E2%80%93M4-333333?style=flat-square)
![Swift 6](https://img.shields.io/badge/Swift-6.0%2B-F05138?style=flat-square&logo=swift&logoColor=white)
![License: MIT](https://img.shields.io/badge/License-MIT-blue?style=flat-square)

[![Download QuotaBar v1.0.0 for Apple silicon](https://img.shields.io/badge/Download_v1.0.0-macOS_ARM64_ZIP-167347?style=for-the-badge)](https://github.com/andreedyson/quota-bar/releases/download/v1.0.0/QuotaBar-v1.0.0-macos-arm64.zip)

[Latest release](https://github.com/andreedyson/quota-bar/releases/latest) · [Installation and first launch](#set-it-up)

The screenshots show the notch interface in the source build. The original v1.0.0 release uses the menu bar.

<br />

<img src="docs/notch-closed.png" width="420" alt="QuotaBar collapsed around the MacBook notch showing a live remaining quota ring on the left and reset countdown with awake dot on the right">

<br />

<img src="docs/notch-busy.png" width="560" alt="QuotaBar expanded notch showing a Burn Now recommendation, inline quota bars with pace marks, exact reset hours, countdowns, and live Mac health dock">

*Blends into the MacBook Air / Pro notch (with a centered top-edge fallback on external displays). Sample data shown.*

</div>

---

## What it does

- **Built for the notch.** Sits flush around the MacBook camera notch with live quota `%` on the left wing and reset countdown + awake status on the right. Hover or click to expand smoothly; click outside or press `Esc` to tuck it back.
- **Live quota.** 5-hour and weekly percent left for Claude Code, Codex, and Antigravity, with inline progress bars, the exact reset time, a ticking countdown, and Codex banked resets.
- **One clear recommendation.** Puts expiring banked resets first, then windows about to close with quota left, then the provider with the healthiest budget.
- **Pace at a glance.** The tick mark on each bar shows where an even pace would put you. Past the mark means room to spare; short of it means you're burning too fast.
- **Pace warnings.** When you're on course to run out before a reset, a single line tells you when and what hourly or daily rate will last.
- **Soft Awake.** Keeps your Mac and display awake for `1h`, `3h`, `Until 5h Reset`, or `Indefinite`, with a one-click toggle right in the bottom health dock.
- **Lid-Closed Mode.** Keeps your Mac running with the lid shut (`pmset disablesleep`), with an amber `Won't sleep` badge until you turn it back off.
- **Heat and battery guard.** Live thermal state, chip and battery temperatures, and load. Busiest CPU app, full memory, and low disk space stay hidden until they actually matter.
- **Manual fallback.** Track any extra provider by hand or by pasting its usage text.

## Inside the notch

<table>
  <tr>
    <th align="center">Thermal &amp; Lid-Closed Guard</th>
    <th align="center">Inline Editor &amp; Quick Paste</th>
  </tr>
  <tr>
    <td align="center" valign="top">
      <img src="docs/notch-warning.png" width="380" alt="QuotaBar Guard tab warning state with high chip and battery temperatures, top CPU process, and Lid-Closed Mode active">
      <br />
      <sub>Switch to the <strong>Guard</strong> tab to manage Soft Awake presets, Lid-Closed Mode, and safeguard auto-off. Surfaces heat, battery temp, top CPU hog, and low disk/memory when they matter.</sub>
    </td>
    <td align="center" valign="top">
      <img src="docs/notch-editing.png" width="380" alt="QuotaBar inline provider editor showing quick paste, sliders, pace summary, and banked resets">
      <br />
      <sub>Click any provider to inspect pace details, manage banked resets, or paste usage text when tracking a provider by hand.</sub>
    </td>
  </tr>
</table>

## Set it up

Use an Apple silicon Mac running macOS 15 or later. Choose one installation method.

### Homebrew

With [Homebrew](https://brew.sh) installed, run `brew install --cask andreedyson/tap/quotabar`, then open QuotaBar from Applications. Quit the app before updating with `brew upgrade --cask quotabar`.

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

1. **If macOS blocks opening**, check that you downloaded the official release. QuotaBar is ad-hoc signed and has no Apple notarization. If you trust the build, open **System Settings → Privacy & Security → Open Anyway** after attempting to launch. Leave system-wide protections enabled.
2. **Look at the top of the screen.** There is no Dock icon. Click the menu bar item in v1.0.0. In the notch build, hover over or click the wings at the top center, including on external displays.
3. **Connect a provider.** For automatic updates, install and sign in to at least one supported command-line tool, then check it in Terminal below. You can also enter usage manually. No administrator access is needed to track quota.
4. **Choose optional permissions.** Allow notifications if you want alerts. Only Lid-Closed Mode requests an administrator password to change sleep behavior. Leave it off for normal quota tracking.

| Provider | Check | It works if you see |
|---|---|---|
| Claude Code | `claude -p "/usage"` | `Current session: …% used` |
| Codex | `codex login status` | `Logged in using ChatGPT` |
| Antigravity | `agy usage` | `Weekly Limit Remaining` |

If `agy` is not found, try `~/.gemini/bin/agy usage`.

### Notch controls

Use the gear in the top-right wing to enable **Launch at Login**.

- **A provider you don't use:** click it, then **Options › Hide Provider**.
- **More than one Claude login:** each `~/.claude-*` folder appears under **Options › Usage**. Use the `+` button in the top-right wing to track several.
- **Notifications:** click the bell in the top-right wing and allow notifications for 5h resets, expiring banked resets, and heat/battery alerts.
- **Logos:** QuotaBar shows the icon of the Claude, ChatGPT or Antigravity app if it is installed on your Mac. Otherwise you see a colored dot, as in the screenshots above.

### If a provider says "Not updating"

Click it to see why. QuotaBar looks for the tools in `~/.local/bin`, `~/.gemini/bin`, `/opt/homebrew/bin` and `/usr/local/bin`. If yours is elsewhere, link it into one of them, for example:

```sh
ln -s "$(which codex)" ~/.local/bin/codex
```

## Privacy and safety

- **No credentials.** QuotaBar never reads, stores or asks for tokens. It runs the official tools, which use your existing sign-in.
- **No network code, analytics or accounts.** Only the official tools go online, to their own services.
- **No quota used.** It only asks for usage, every 5 minutes, or every minute while the notch is open.
- **Local data.** Everything it saves is in `~/Library/Application Support/QuotaBar/state.json`.
- **Admin password.** Only Lid-Closed Mode needs it. macOS shows the prompt, and the only command it runs is `pmset -a disablesleep 1` or `0`.

> [!WARNING]
> With Lid-Closed Mode on, your Mac will not sleep in a bag and can overheat. The setting stays on after QuotaBar quits. To undo it from Terminal: `sudo pmset -a disablesleep 0`.

QuotaBar is an unofficial project, not affiliated with or endorsed by Anthropic, OpenAI or Google. It is meant for checking your own accounts. Providers can change their terms or commands at any time, so check their current rules if you are unsure.

## Good to know

- **Percentages mean quota left.** Pasting `39% used` stores 61%. A bare `39%` is read as 39% left. You see what was understood before applying it.
- **Pace is an average** since the window started, so a short burst early on can trigger a warning that fades later.
- **Temperatures use an undocumented Apple interface.** A macOS update could remove them. QuotaBar then hides the numbers and keeps the thermal state.
- **Antigravity** shows the Gemini model group, not the separate Claude and GPT group.
- **Claude Code does not report banked resets,** so add those yourself.
- **Soft Awake does not work with the lid closed.** Use Lid-Closed Mode for that.

## Uninstall

Turn off **Lid-Closed Mode** in Guard first. This setting survives removal. If you already removed QuotaBar while it was on, run `sudo pmset -a disablesleep 0` to restore sleep. Disable **Launch at Login** if enabled, then quit QuotaBar.

- **Homebrew** — run `brew uninstall --cask quotabar`.
- **ZIP or source** — move QuotaBar from Applications to the Trash.

Both methods keep your settings. To permanently forget them, use Finder → Go → Go to Folder and move `~/Library/Application Support/QuotaBar` to the Trash. For Homebrew, use `brew uninstall --cask --zap quotabar` instead of the regular uninstall if you also want to remove preferences and data.

## Development

```sh
swift test                 # parsers, recommendation engine, pace, state changes
scripts/build-app.sh       # build and run build/QuotaBar.app
```

- `Sources/QuotaBarCore`: models, parsers, pace, and the recommendation engine. No UI.
- `Sources/QuotaBar`: MacBook notch window controller, SwiftUI notch views, usage sync, power monitoring, notifications.

Run `build/QuotaBar.app/Contents/MacOS/QuotaBar` with `--render-previews <folder>` to write the notch states as PNGs with sample data (add `--no-logos` for screenshots you publish), or with `--open` to open the notch at launch. Set `QUOTABAR_STATE_DIR` to use a separate data folder.

Use `@ViewState` instead of `@State`. The macOS 27 SDK makes `@State` a macro that needs full Xcode; see `Theme.swift`.

## Releasing

Add the repository Actions secret `HOMEBREW_TAP_TOKEN` with **Contents read and write** scoped to `andreedyson/homebrew-tap`. Set the version in `scripts/build-app.sh`. Run **Test and release** manually on the branch to verify without publishing. After checks pass, push the matching tag (for example, `v1.1.0`) on the reviewed commit.

The workflow tests on Apple silicon, packages the app, checks a Homebrew upgrade from v1.0.0 and a fresh install, then publishes the ZIP and SHA-256 checksum and updates the tap. If the tap push fails after publication, use the published checksum to update the tap without replacing the release. After the first automated release, switch the download badge to `https://github.com/andreedyson/quota-bar/releases/latest/download/QuotaBar-macos-arm64.zip`.

Before announcing a release, use a fresh Mac account to download the ZIP in Safari, open it from Applications, check the security prompt and first-launch instructions, confirm a signed-in provider refreshes, then quit and remove the app. The automated launch check runs the executable directly and does not exercise Finder or Gatekeeper.

## License

[MIT](LICENSE)
