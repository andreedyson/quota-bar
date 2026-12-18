<div align="center">

# QuotaBar

**Live AI quota, pace marks, and a thermal-aware Mac awake guard — built for your MacBook notch.**

![macOS 15+](https://img.shields.io/badge/macOS-15%2B-black?style=flat-square&logo=apple)
![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-M1%E2%80%93M4-333333?style=flat-square)
![Swift 6](https://img.shields.io/badge/Swift-6.0%2B-F05138?style=flat-square&logo=swift&logoColor=white)
![License: MIT](https://img.shields.io/badge/License-MIT-blue?style=flat-square)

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

### Install via Homebrew (recommended)

```sh
brew install --cask andreedyson/tap/quotabar
```

> **Unsigned open-source build:** If macOS Gatekeeper blocks launch, run `xattr -dr com.apple.quarantine /Applications/QuotaBar.app` (or install with `brew install --cask --no-quarantine andreedyson/tap/quotabar`).

To update later, run `brew upgrade --cask quotabar`. Your settings are kept.

---

### Or build from source

Build and install locally on your Mac in five quick steps:

### 1. Check your Mac

You need an Apple silicon Mac. QuotaBar is built for macOS 15 or later, and has been tested on macOS 27.

### 2. Install Apple's Command Line Tools

```sh
xcode-select --install
swift --version    # needs 6.0 or later
```

If it says the tools are already installed, carry on. Full Xcode is not needed.

### 3. Sign in to the tools you use

QuotaBar reads your quota through each provider's official command line tool. You need at least one installed and signed in with your own subscription. Run the check for each one you use:

| Provider | Check | It works if you see |
|---|---|---|
| Claude Code | `claude -p "/usage"` | `Current session: …% used` |
| Codex | `codex login status` | `Logged in using ChatGPT` |
| Antigravity | `agy usage` | `Weekly Limit Remaining` |

If `agy` is not found, try `~/.gemini/bin/agy usage`.

### 4. Build and install

```sh
git clone https://github.com/andreedyson/quota-bar.git
cd quota-bar
scripts/build-app.sh --install
```

This copies QuotaBar to `/Applications` and starts it. Leave out `--install` to only build and run `build/QuotaBar.app`.

### 5. Open it

Hover over or click the QuotaBar wings around your MacBook notch. Your numbers appear within a few seconds. To start QuotaBar automatically when you log in, click the gear icon in the top-right notch wing and turn on **Launch at Login**.

To update later, run `git pull` and then `scripts/build-app.sh --install` again. Your settings are kept.

### After the first launch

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

Turn off Lid-Closed Mode, quit QuotaBar, then:

```sh
rm -r /Applications/QuotaBar.app ~/Library/Application\ Support/QuotaBar
```

## Development

```sh
swift test                 # parsers, recommendation engine, pace, state changes
scripts/build-app.sh       # build and run build/QuotaBar.app
```

- `Sources/QuotaBarCore`: models, parsers, pace, and the recommendation engine. No UI.
- `Sources/QuotaBar`: MacBook notch window controller, SwiftUI notch views, usage sync, power monitoring, notifications.

Run `build/QuotaBar.app/Contents/MacOS/QuotaBar` with `--render-previews <folder>` to write the notch states as PNGs with sample data (add `--no-logos` for screenshots you publish), or with `--open` to open the notch at launch. Set `QUOTABAR_STATE_DIR` to use a separate data folder.

Use `@ViewState` instead of `@State`. The macOS 27 SDK makes `@State` a macro that needs full Xcode; see `Theme.swift`.

## License

[MIT](LICENSE)
