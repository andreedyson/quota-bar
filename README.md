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
- **Soft Awake.** Keeps the Mac and display awake for 1h, 3h, until the next 5h reset, or until you stop it.
- **Lid-Closed Mode.** Keeps the Mac running with the lid shut, with a visible warning until you turn it off.
- **Heat and battery guard.** Shows thermal state, battery and load, and warns you if the Mac is hot or low on battery while being kept awake.
- **Manual entry.** Any other provider can be tracked by hand or by pasting its usage text.

## Set it up

You need:

- An Apple silicon Mac. It is built for macOS 15 or later, but has only been tested on macOS 27.
- Apple's Command Line Tools with Swift 6 or later. Full Xcode is not needed. If `swift --version` fails, run `xcode-select --install`.
- For live numbers, at least one of these installed and signed in with your own subscription:

| Provider | Check that this works in Terminal |
|---|---|
| Claude Code | `claude -p "/usage"` |
| Codex | `codex login status` |
| Antigravity | `agy usage` |

Then build and install:

```sh
git clone https://github.com/andreedyson/quota-bar.git
cd quota-bar
scripts/build-app.sh --install
```

This builds the app on your Mac, copies it to `/Applications` and starts it. Click the gauge icon in the menu bar. Leave out `--install` to only build and run `build/QuotaBar.app`.

To start it at login, add it in **System Settings › General › Login Items**.

### After the first launch

- **A provider you don't use:** click it, then **Options › Hide Provider**.
- **More than one Claude login:** each `~/.claude-*` folder appears under **Options › Usage**. Use **Add Provider** to track several.
- **Reminders:** click the bell and allow notifications. This also turns on the heat and battery alerts.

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

Run `build/QuotaBar.app/Contents/MacOS/QuotaBar` with `--render-previews <folder>` to write the popover as PNGs with sample data, or with `--open` to open the popover at launch. Set `QUOTABAR_STATE_DIR` to use a separate data folder.

Use `@ViewState` instead of `@State`. The macOS 27 SDK makes `@State` a macro that needs full Xcode; see `Theme.swift`.

## License

[MIT](LICENSE)
