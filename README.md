# QuotaBar

A macOS menu bar app that shows how much Claude Code, Codex and Antigravity quota you have left, when it resets, and which one to use right now. It can also keep your Mac awake while an agent is working, and warns you when the Mac gets hot.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/popover-dark.png">
  <img src="docs/popover-light.png" width="372" alt="QuotaBar popover with a recommendation, quota bars for three providers, and the Mac awake controls">
</picture>

*Sample data.*

## What it does

- **Live quota.** 5-hour and weekly percent left, with ticking reset countdowns. Codex banked resets are included.
- **One recommendation.** It puts expiring resets first, then windows about to close with quota left, then the provider with the healthiest budget.
- **Pace at a glance.** The mark on each bar is where an even pace would put you. A bar past the mark has room to spare; a bar short of it is being used too fast.
- **Pace warning.** If you are on course to run out before the reset, it says when, and how much an hour or a day would last.
- **Soft Awake.** Keeps the Mac and display awake for 1h, 3h, until the next 5h reset, or until you stop it.
- **Lid-Closed Mode.** Keeps the Mac running with the lid shut, with a visible warning until you turn it off. Asks for your Mac password.
- **Heat and battery guard.** Shows thermal state, chip and battery temperature, and load. It warns you if the Mac is hot or low on battery while being kept awake.
- **Quiet by default.** The busiest app, full memory and low disk space only appear when the Mac is warm or running out.
- **Manual entry.** Any other provider can be tracked by hand or by pasting its usage text.

## Set it up

There is no ready-made download. You build the app on your own Mac with these five steps.

### 1. Check your Mac

You need an Apple silicon Mac. QuotaBar is built for macOS 15 or later, but has only been tested on macOS 27.

### 2. Install Apple's Command Line Tools

```sh
xcode-select --install
swift --version    # needs 6.0 or later
```

If it says the tools are already installed, carry on. Full Xcode is not needed.

### 3. Sign in to the tools you use

QuotaBar reads your quota through each provider's official command line tool. You need at least one, installed and signed in with your own subscription. Run the check for each one you use:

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

Click the gauge icon in the menu bar. Your numbers appear within a few seconds. To start QuotaBar at login, add it in **System Settings › General › Login Items**.

To update later, run `git pull` and then `scripts/build-app.sh --install` again. Your settings are kept.

### After the first launch

- **A provider you don't use:** click it, then **Options › Hide Provider**.
- **More than one Claude login:** each `~/.claude-*` folder appears under **Options › Usage**. Use **Add Provider** to track several.
- **Reminders:** click the bell and allow notifications. This also turns on the heat and battery alerts.
- **Logos:** QuotaBar shows the icon of the Claude, ChatGPT or Antigravity app if it is installed on your Mac. Otherwise you see a colored dot, as in the screenshot above.

### If a provider says "Not updating"

Click it to see why. QuotaBar looks for the tools in `~/.local/bin`, `~/.gemini/bin`, `/opt/homebrew/bin` and `/usr/local/bin`. If yours is elsewhere, link it into one of them, for example:

```sh
ln -s "$(which codex)" ~/.local/bin/codex
```

## Privacy and safety

- **No credentials.** QuotaBar never reads, stores or asks for tokens. It runs the official tools, which use your existing sign-in.
- **No network code, analytics or accounts.** Only the official tools go online, to their own services.
- **No quota used.** It only asks for usage, every 5 minutes, or every minute while the popover is open.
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
swift test                 # parsers, recommendation engine, state changes
scripts/build-app.sh       # build and run build/QuotaBar.app
```

- `Sources/QuotaBarCore`: models, parsers and the recommendation engine. No UI.
- `Sources/QuotaBar`: menu bar item, popover, usage sync, power monitoring, notifications.

Run `build/QuotaBar.app/Contents/MacOS/QuotaBar` with `--render-previews <folder>` to write the popover as PNGs with sample data (add `--no-logos` for screenshots you publish), or with `--open` to open the popover at launch. Set `QUOTABAR_STATE_DIR` to use a separate data folder.

Use `@ViewState` instead of `@State`. The macOS 27 SDK makes `@State` a macro that needs full Xcode; see `Theme.swift`.

## License

[MIT](LICENSE)
