<div align="center">

# QuotaBar

Track AI quotas and resets from the Mac menu bar or the Windows system tray.

![macOS 15+](https://img.shields.io/badge/macOS-15%2B-black?style=flat-square&logo=apple)
![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-arm64-333333?style=flat-square)
![Windows 10/11 x64](https://img.shields.io/badge/Windows-10%2F11_x64-0078D4?style=flat-square)
![Swift 6](https://img.shields.io/badge/Swift-6.0%2B-F05138?style=flat-square&logo=swift&logoColor=white)
![License: MIT](https://img.shields.io/badge/License-MIT-blue?style=flat-square)

[![Download QuotaBar for Apple silicon](https://img.shields.io/badge/Download-macOS_ARM64_ZIP-167347?style=for-the-badge)](https://github.com/andreedyson/quota-bar/releases/latest/download/QuotaBar-macos-arm64.zip)

[Upcoming v1.3.0](docs/releases/v1.3.0.md) · [Automatic setup](#automatic-setup) · [Windows edition](#windows-edition) · [Install or upgrade](#set-it-up) · [Mac health](#mac-health) · [Insights and alerts](#insights-and-alerts)

<br />

<img src="docs/notch-closed.png" width="420" alt="QuotaBar collapsed around the MacBook notch showing a live remaining quota ring on the left and reset countdown with awake dot on the right">

<br />

<img src="docs/notch-busy.png" width="560" alt="QuotaBar expanded notch showing a Burn Now recommendation, labeled quota bars with pace marks, reset times, and live Mac health dock">

*The screenshots use sample data. On external displays, QuotaBar appears at the top center of the screen.*

</div>

---

The download above is the latest published Mac release. The following guide covers the current source on `main`, including changes planned for v1.3.0.

## Automatic setup

On first launch, QuotaBar looks for Codex, Claude Code and Antigravity (`agy`) and requests usage from their local command-line tools. Each tool needs its own signed-in session with access to quota data. QuotaBar does not read browser cookies, passwords or billing records. A paid subscription in a browser alone does not connect an account.

On Mac, open the panel and select **Check again** after signing in. On Windows, use the refresh arrow or **Perbarui**. Missing services are checked again every five minutes. If you remove a Windows service, add it again with the **+** button. Cursor, GitHub Copilot and Gemini CLI use manual entry.

QuotaBar uses the limits each tool reports. Codex Pro 100, 200 and 500 show only the weekly allowance. Claude Pro and Max show a five-hour session when Claude Code reports one. If a reset time is missing, QuotaBar leaves that countdown blank or marks it unavailable.

## Windows edition

The Indonesian edition for Windows 10/11 x64 runs from a standalone ZIP. Extract it and open **QuotaBar.exe**. Services with readable quotas appear automatically. Click the tray icon to reopen the dashboard. Right-click it and choose **Keluar** to quit. See the [Indonesian guide](Windows/MULAI-DI-SINI.txt).

Use **+** to add a service, the circular arrow to refresh, and the provider row to edit or remove it. If discovery finds nothing, check that the tools run in Windows outside WSL. Restart QuotaBar after changing your Windows PATH.

Windows starts in dark mode. Select the sun or moon icon to change the saved theme. Provider icons are embedded from [Lobe Icons](https://github.com/lobehub/lobe-icons) v2.13.0 with the [license](Windows/Logos/LICENSE.txt).

Windows includes manual percentages, local reset countdowns, low-quota alerts and automatic Windows CLI sync for Codex, Claude Code and Antigravity. Each manual row tracks one period. The notch, Guard, session history, advanced imports and automatic updates described below are Mac features.

To make a distribution ZIP, install the .NET 10 SDK and Python 3.10+ and run `python3 scripts/package-windows.py` (or `py scripts/package-windows.py` on Windows). The ZIP and SHA-256 file go into `build/`. The public Mac release workflow does not publish this edition. The package is unsigned and includes the existing MIT license.

Before distribution, test the extracted executable on Windows, including display scaling, saving and reopening a manual card, background sync with signed-in tools, alerts, and quitting from the tray.

## Read your quota on Mac

By default, the left side of the notch shows how much quota you have left. The right side shows the selected recommendation’s deadline and whether QuotaBar is keeping your Mac awake. The collapsed notch hugs the camera cutout tightly to leave room for your app menus and menu bar icons; choose **Collapsed Notch → Right Side → Off** in the gear menu for even more space. Hover over the notch or click it to see your five-hour and weekly limits. Click outside the panel or press `Esc` to close it. You can also press `⌃⌥Q` in any app to open or close it.

QuotaBar never substitutes another provider’s reset when the selected one has no deadline.

Each bar shows the percentage left and turns red at 10% or less. A dimmed five-hour bar means the week is used up. The tick marks how much you would have left at an even pace. If the bar falls short of the tick, QuotaBar estimates when you'll run out and how much you can use per hour or day until the reset. It averages usage since the window opened, so a warning after an early burst can disappear later.

QuotaBar recommends using expiring banked resets first. Next, it checks for unused quota about to reset. Otherwise, it recommends the provider with the most room to spare.

To follow one provider instead, click the pin on its row. It moves to the top of the list, and the banner and collapsed notch track it even after it runs out. Click the pin again to return to automatic picks.

To change the order, drag a row up or down. The pinned provider stays on top.

### Track usage manually

Click a provider and choose **Enter by Hand** under **Usage from** to enter or paste usage. QuotaBar reads `39% used` as 61% left and `39%` as 39% left. Review the result before you apply it.

Codex reports banked resets. For Claude Code, add them by hand. Antigravity shows only the Gemini group and omits the separate Claude and GPT group. Its row also shows the email `agy` is signed in to, which can differ from the account used in other apps. The email is blurred until you click it. Click again to hide it, or turn off **Blur Account Email** in the gear menu to always show it.

### Import Cursor, GitHub Copilot, or Gemini CLI

Click **+** and choose a manual import preset. Paste one allowance at a time and check the preview before applying. Cursor and Copilot use a monthly window. Gemini CLI uses a daily window. Set the actual reset time in the reset field. Choose **Start New Month** or **Start New Day** to start a fresh allowance from now.

| Preset | Where to look | Example input |
|---|---|---|
| Cursor | [Usage dashboard](https://cursor.com/dashboard?tab=usage) | `$8.50 / $20 used` |
| GitHub Copilot | [AI credit usage](https://docs.github.com/en/copilot/how-tos/manage-and-track-spending/monitor-ai-usage) | `120 of 300 used` |
| Gemini CLI | [Model statistics](https://geminicli.com/docs/cli/commands/) | `72% remaining` for one model |

These presets use the figures you enter. Only Claude Code, Codex and Antigravity refresh automatically.

### Insights and alerts

Click a provider and choose **Insights & Alerts**. Turn on the bell to receive notifications. Each provider can alert at 50%, 20% or 10% left. The last two are selected initially. Only a drop across a selected threshold triggers an alert. **When available again** schedules a reminder when exhausted limits are expected to reset. If both limits are exhausted, the later reset wins. An unknown reset time prevents scheduling.

- **Usage history** groups observed drops by local day or week. Switch between five-hour and weekly limits to read each separately. The first reading sets a baseline. Days without readings also show zero. A drop from 80% to 60% is 20 points. Totals can exceed 100 after refills. The app retains up to 63 days per provider.
- **Start Session** measures changes for the selected provider until **End Session**. Refresh usage before starting and ending a session. All usage on that account counts, including other devices. Manual changes count too. The app cannot reconstruct activity between missed readings.
- Enter a **monthly fee in USD** to divide it by the number of days with observed usage this calendar month. Clear the field to remove the fee. History follows the provider row, so add a separate row for each account.

<img src="docs/notch-insights.png" width="480" alt="Daily usage, session consumption, low quota alerts and cost per active day">

## Mac health

Open **Guard** for CPU usage, memory usage and pressure, used and free space on your home volume, and download and upload rates over Ethernet and Wi-Fi. A dash means the reading is unavailable or waiting for a second sample. The storage warning defaults to 10 GB and can be changed or disabled. Available space includes storage macOS can reclaim.

**Top Processes** groups helpers under their app and sorts by CPU or resident memory. Process CPU is per core and can exceed 100%. Shared memory can count toward more than one process. Battery cycles, estimated maximum capacity relative to design capacity, and time left on battery appear when macOS provides them.

**Scan Developer Storage** checks standard Xcode cache, archive, simulator and Docker VM locations. It also finds `node_modules` under a project folder you choose. It lists estimated allocated sizes, including sparse disk images. Click a row to reveal it in Finder. The scan is read-only, can be cancelled, and keeps results in memory only.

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

The Mac edition requires an Apple silicon Mac with macOS 15 or later.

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

QuotaBar has no Dock icon. Hover over the notch, click it, or press `⌃⌥Q`.

If macOS blocks the app, check that the download came from the official release page. QuotaBar uses an ad hoc signature and lacks Apple notarization. If you trust the download, open System Settings, select **Privacy & Security**, and click **Open Anyway**. Keep system protections enabled.

### Connect a provider

For automatic quota updates, install the provider's command-line tool and sign in. Run the corresponding command in Terminal to check your login. You can also enter usage by hand. Tracking quota requires no administrator access.

| Provider | Check | It works if you see |
|---|---|---|
| Claude Code | `claude -p "/usage"` | `Current session` or `Current week (all models)` with a usage percentage |
| Codex | `codex login status` | `Logged in using ChatGPT` |
| Antigravity | `agy usage` | `Weekly Limit Remaining` |

If `agy` is not found, try `~/.gemini/bin/agy usage`.

### Notch or menu bar

Click the gear and choose **Show QuotaBar In** to use the notch, a menu bar icon, or both. The icon shows the percentage left for the current pick; choose **Menu Bar Indicator → Off** to show only the icon. Clicking it opens the same panel at the top center of that display.

If a crowded menu bar hides the icon, press the keyboard shortcut or open QuotaBar again from Applications.

The gear menu also includes these display controls.

- **Collapsed Notch** lets you choose each side independently. **Menu Bar Indicator** uses the same choices, including quota, reset timer, CPU, RAM, storage, battery, download or upload speed.
- **Compact Mode** puts quota and reset times on one line per provider.
- **Presentation Mode** hides provider details, readings and widgets and pauses quota reminders. Heat and battery safety alerts remain active. Select **Show QuotaBar** to exit.
- **Desktop Widgets** shows movable Quota Left and Mac Health panels while QuotaBar runs. Quota Left shows the lower remaining percentage for each of the first three visible providers. These panels live on the desktop outside the macOS widget gallery.

<img src="docs/notch-compact.png" width="480" alt="Compact Mode with both quota limits and reset times on one line per provider">

### Software updates

Use **Software Update → Check Now**, or opt in to daily checks. QuotaBar reads the public Homebrew cask from GitHub. **Install** runs Homebrew for managed installations. For direct installs in Applications, it downloads the release, checks the archive against the cask’s SHA-256, and verifies the app identifier, version and code signature before replacement. The signature is ad hoc. Quit and reopen to use the new version. Checks are off by default.

### Keyboard shortcut

`⌃⌥Q` opens and closes QuotaBar from any app. Click the gear and choose **Keyboard Shortcut** to switch to `⌃⌥U` or `⌃⌥⌘Q`, or to turn it off. It needs no Accessibility permission. If another app has claimed the shortcut, QuotaBar tells you to pick a different one.

### Notch controls

Click the gear on the right to turn on **Launch at Login** or toggle **Blur Account Email**. Click the bell and allow notifications for five-hour resets, expiring banked resets, heat, and battery alerts.

To hide a provider, click it, open **Options**, and choose **Hide Provider**. To delete it, click the trash icon at the top. To track several Claude accounts, click `+`. Choose **Custom or Connected Provider** and open **Usage from** to see each `~/.claude-*` folder.

QuotaBar uses the icons of installed Claude, ChatGPT, Cursor, and Antigravity apps. A colored dot means QuotaBar couldn't find the app icon.

### If a provider says "Not updating"

Click the provider to see the error. QuotaBar looks for tools in `~/.local/bin`, `~/.gemini/bin`, `/opt/homebrew/bin`, and `/usr/local/bin`. If the tool works in Terminal but lives elsewhere, create a link in one of those folders. For Codex, run:

```sh
mkdir -p ~/.local/bin
ln -s "$(command -v codex)" ~/.local/bin/codex
```

## Privacy and safety

QuotaBar asks the provider tools for usage every five minutes, or every minute while the notch is open. These checks don't spend quota. The tools use your existing login and contact their own services. QuotaBar contacts GitHub only for requested or enabled updates. It collects no analytics and never asks for, reads, or stores your tokens. The Antigravity email comes from the log of that usage check; QuotaBar deletes the log right away and keeps the email only in memory.

On Windows, `%LOCALAPPDATA%\QuotaBar` stores services, readings and removal preferences in `quota.json` and the display theme in `theme.txt`.

On Mac, QuotaBar saves your settings, usage history, latest session and optional monthly fees in `~/Library/Application Support/QuotaBar/state.json`.

Only Lid-Closed Mode asks for administrator access. macOS prompts you for a password to run `pmset -a disablesleep 1` when you enable it and `pmset -a disablesleep 0` when you disable it.

QuotaBar is an independent project. Anthropic, OpenAI, and Google have no affiliation with it and do not endorse it. Use it for your own accounts and check each provider's current terms.

## Uninstall

**Windows** — Right-click the tray icon, choose **Keluar**, then delete the extracted folder. To erase saved data as well, delete `%LOCALAPPDATA%\QuotaBar`.

### Mac

In Guard, turn off **Lid-Closed Mode**. If you already removed QuotaBar with this setting on, run `sudo pmset -a disablesleep 0` to restore sleep.

Disable **Launch at Login** if you enabled it, then quit QuotaBar.

- If you installed with Homebrew, run `brew uninstall --cask quotabar`.
- If you downloaded the ZIP or built from source, move QuotaBar from Applications to the Trash.

Both methods keep your settings. To delete them, choose **Go to Folder** from Finder's **Go** menu and move `~/Library/Application Support/QuotaBar` to the Trash. Homebrew users can remove the app, preferences, and data in one step with `brew uninstall --cask --zap quotabar`.

## Development

### Windows

Run `dotnet run --project Tests/Windows` with .NET 10 to check quota parsing, discovery and state compatibility. The [Windows workflow](.github/workflows/windows.yml) builds the ZIP and launches the extracted application on a Windows runner. Its `windows-previews` artifact contains empty and connected screenshots made with sample data. It does not upload the executable.

### Mac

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

## Publish a Mac release

1. Set the version and build number in `scripts/build-app.sh`. Add release notes in `docs/releases/vX.Y.Z.md`.
2. Push the commit to `main` or run **Test and release** manually on the branch. The workflow runs the tests, builds the Apple silicon ZIP, then checks a fresh Homebrew install and an upgrade from v1.0.0.
3. Once verification passes, tag the same commit with the matching version and push the tag. The workflow verifies the tag again and publishes the ZIP and SHA-256 checksum.
4. For automatic Homebrew updates, configure `HOMEBREW_TAP_TOKEN` with **Contents** read and write access scoped to `andreedyson/homebrew-tap`. Without that secret, or if the tap update fails, download the published ZIP and checksum, verify them, and run `scripts/cask.sh X.Y.Z '' SHA256` with the published digest as the third argument instead of rebuilding the ZIP. Commit the generated cask to `Casks/quotabar.rb` in the tap.

### Check the download before announcing it

The automated test starts the executable directly. To check Finder and Gatekeeper, sign in to a fresh Mac account and download the ZIP in Safari. Follow the first-launch instructions and check the security prompt. Confirm that QuotaBar refreshes usage for a signed-in provider. Then quit and uninstall the app.

## License

[MIT](LICENSE)
