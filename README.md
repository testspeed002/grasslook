# Grasslook

Grasslook is a macOS menu bar app for scheduled eye breaks, movement reminders, and intentional delays on distracting apps and websites. On launch, it opens with **Sign in with publik** and sends session usage counts to [publik](https://publikhq.com/grasslook), while keeping all break timers, browser checks, rules, and statistics locally on your Mac.

## Contents

Use these links to jump directly to a section.

- [Features](#features)
- [Requirements](#requirements)
- [Install and run](#install-and-run)
- [Grant macOS permissions](#grant-macos-permissions)
- [Accessibility and keyboard support](#accessibility-and-keyboard-support)
- [Development and testing](#development-and-testing)
- [Publik sign-in, privacy, and local storage](#publik-sign-in-privacy-and-local-storage)
- [License](#license)

## Features

- **Sign in with publik.** Opens an in-app **Sign in with publik** sheet backed by a non-persistent `WKWebView` before timers, onboarding, and browser monitoring start.
- **Scheduled rest breaks.** Micro-breaks run for `20` seconds every `20` minutes (`20-20-20` rule). Movement breaks run for `5` minutes every `60` minutes.
- **Timed focus sessions.** Offers `25`, `45`, and `60` minute focus sessions from the menu bar that lock blocked websites until the session ends.
- **Automatic smart pause.** Timers pause when your Mac is idle for more than `3` minutes, during active presentations or calls, and across system sleep.
- **Pre-break notifications.** Alerts appear `30` seconds before a break starts with **Snooze 5m** and **Start Now** actions.
- **App and browser delays.** Breathing overlays pause switches to blocked apps. Active browser tabs are checked every `1.25` seconds while a browser is frontmost.
- **Seven-engine browser discovery.** Grasslook detects installed browsers across `WebKit`, `Chromium`, `Electron`, `Dual CEF / WebKit`, `CEF Native`, `Gecko`, and `Ladybird` engines while excluding media players such as `VLC`.
- **Non-destructive tab shield.** Scriptable browsers (`Safari`, `Google Chrome`, `Arc`, `Dia`, `Helium`, `yab`, `Brave`, `Microsoft Edge`, `Vivaldi`, `Opera`, and `Orion`) redirect blocked tabs in-place to the [local shield page](Resources/shield.html). That page uses an offline blurred background with zero runtime CSS blur filters.
- **Non-scriptable browser fallback.** Browsers without AppleScript tab control (`Firefox`, `Zen`, and `Electron` browsers) hide the window by default. You can opt in to **Send Cmd+W to close tab in non-scriptable browsers** in **Focus & Delays**.
- **Bedtime wind-down.** When enabled in onboarding or **Focus & Delays**, a configurable evening wind-down (`11:00 PM` to `11:30 PM` default) enforces at least a `20` second breathing delay.
- **Strict curfew.** Opt-in bedtime curfew (`11:30 PM` to `6:00 AM` default) hides skip controls on overlays, asks for break-glass confirmation before manual quit without blocking macOS shutdown, and shows a clock after `10:00 PM`.
- **Nightly Break-Glass pass.** You get `1` emergency pass per rolling night, resetting at `6:00 AM`. Each pass requires a `30` second wait and a typed note of at least `4` characters.
- **Native macOS settings.** Three consolidated panes (**Breaks & Sound**, **Focus & Delays**, and **Stats & System**) live in a native preferences window with **Launch at Login**, release-on-close window teardown, and deadline-driven timers that allow App Nap at idle.

## Requirements

Verify that your Mac meets these requirements before building or installing Grasslook.

- **Operating system.** macOS `14.0` or later.
- **Build tools (from source).** Xcode with Swift `6.0` and XcodeGen (`project.yml`).
- **Node.js (optional).** Required only when running the `npm` scripts or the [Grasslook CLI wrapper](npm/bin/grasslook.js).

## Install and run

Download the signed release from [publik](https://publikhq.com/grasslook), build from source, or use the CLI wrapper for terminal startup.

### Install from publik

1. Open [Grasslook on publik](https://publikhq.com/grasslook) and download the macOS release.
2. Move `Grasslook.app` to `Applications` and open it.
3. Click **Sign in with publik** and sign in inside the app window.

### Build and run from source

Run these commands from the repository root to generate the Xcode project, compile a Release build, and launch Grasslook.

```bash
xcodegen generate
make build
open ".derivedData/Build/Products/Release/Grasslook.app"
```

Pass `--open-settings` and an optional `--settings-tab` flag (`breaks`, `delays`, `friction`, `stats`, or `system`; legacy aliases `sound` and `permissions` remain supported) when launching from Terminal to open a specific preferences tab immediately.

```bash
".derivedData/Build/Products/Release/Grasslook.app/Contents/MacOS/Grasslook" --open-settings --settings-tab=system
```

### Run with the CLI wrapper

Use the scripts in the [npm package manifest](package.json) and the [Grasslook CLI wrapper](npm/bin/grasslook.js) to launch, check, or stop Grasslook from Terminal.

```bash
npm install
npm start
node ./npm/bin/grasslook.js status
node ./npm/bin/grasslook.js stop
```

### Create release packages

Run the [release packaging script](build_and_package.sh) to build Release, run unit tests, and output `dist/Grasslook.dmg` and `npm/app/Grasslook.app.tar.gz`.

```bash
./build_and_package.sh
```

## Grant macOS permissions

macOS blocks browser URL checks and cross-app Automation events until you approve permissions for Grasslook. Complete these steps on first launch.

1. Complete **Sign in with publik** and the setup assistant, or open **Grasslook** from the menu bar, choose **Settings**, and select **Stats & System**.
2. Select **Grant Accessibility** (or **Open System Settings**) and enable **Grasslook** under **System Settings > Privacy & Security > Accessibility**.
3. Select **Re-check** so Grasslook refreshes live Accessibility, browser Automation, and notification readiness.
4. Check detected scriptable browsers, select **Open Automation** if a scriptable browser shows **Denied**, and allow **Grasslook** to control that browser.
5. Open **Breaks & Sound** for `30` second pre-break warnings, or use **Stats & System** for **Launch at Login** and **Run Setup Again**.

## Accessibility and keyboard support

Grasslook uses native macOS AppKit and SwiftUI controls so assistive technologies work cleanly without custom overlays blocking navigation. The table below lists supported assistive features and where each applies.

| Feature | Supported behavior | Scope |
| --- | --- | --- |
| VoiceOver labels | Exposes native control titles, hides decorative icons, and labels icon-only rule delete buttons | Settings window and overlays |
| Voice Control | Matches visible button labels and registers alternate **Delete** and **Remove** names on rule actions | Settings **Focus & Delays** pane |
| Dynamic Type | Uses semantic `.body` and `.caption` text styles without hardcoded font pixel sizes | Settings panes |
| Full keyboard access | Supports `Command + ,` to open Settings, `Escape` to skip non-curfew breaks, `P` to postpone non-curfew breaks, `Command + Q` confirmation during strict curfew, and keyable overlay focus for Break-Glass notes | Settings and full-screen overlays |
| Reduce Motion | Disables overlay fade, ring, breathing bubble scaling, and tab-switch window resize animations while keeping countdown timers accurate | Overlays and Settings window |
| Differentiate Without Color | Pairs icons with text labels (`Granted`, `Denied`, `Prompt`, `AX Only`, `Unknown`) on every status indicator | Settings **Stats & System** pane |

## Development and testing

Never edit `Grasslook.xcodeproj` by hand. Update the [XcodeGen project manifest](project.yml), regenerate the Xcode project, and run the build and `XCTest` targets through the [project Makefile](Makefile). The manifest bundles [publik-app-token.txt](Resources/publik-app-token.txt) automatically, and `PUBLIK_APP_TOKEN` in the environment overrides it.

```bash
xcodegen generate
make build
make test
```

Verify the Publik launch gate on the built Release binary:

```bash
PUBLIK_SELF_TEST=1 ".derivedData/Build/Products/Release/Grasslook.app/Contents/MacOS/Grasslook"
```

Expect `publik self-test: ok grasslook 1.0` on standard output.

## Publik sign-in, privacy, and local storage

- **Sign in with publik.** On launch, [Publik.swift](Sources/Core/Publik/Publik.swift) registers the install with `POST /api/v1/installs` and checks sign-in status with `GET /api/v1/wallet` on `https://publikhq.com`. The in-app sign-in sheet uses a non-persistent `WKWebView` data store, and per-install credentials are saved with `0600` permissions at `~/Library/Application Support/publik/apps/grasslook.json`. Grasslook makes no AI API calls (`usesAI = false`).
- **Usage counting.** After sign-in, the app sends `app_opened` and then `active_session` every `30` minutes to `https://publikhq.com/api/v1/telemetry` using an anonymous random UUID stored at `~/Library/Application Support/publik/telemetry.json` (`0600`). Set `DO_NOT_TRACK=1` or `PUBLIK_TELEMETRY=0` in your environment, or set `"usage": false` in `~/Library/Application Support/publik/consent.json`, to opt out.
- **Local Grasslook data.** Settings, rules, bedtime schedule, Break-Glass history, and active cooldowns save atomically to `~/Library/Application Support/Grasslook/config.json`. Break and avoidance counters save locally in `UserDefaults`. Grasslook never uploads your browsing history, block rules, or break statistics.

## License

Grasslook is open-source software released under the MIT License. See the [Grasslook repository on GitHub](https://github.com/testspeed002/Grasslook) for project details.
