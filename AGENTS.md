# AGENTS.md — Grasslook

> Simple LookAway/one sec clone for macOS. For more information about both platforms, visit https://lookaway.com/ and https://one-sec.app/.

## Project overview

- **What this is:** **Grasslook** — A native macOS app combining scheduled eye and posture break timers with intentional delays on distracting apps and URLs.
- **Goal:** Reduce eye strain and posture fatigue with regular breaks, and help users avoid unintentional browsing loops.
- **Audience:** Anyone who works at a Mac and wants scheduled rest timers and intentional friction on distracting sites.

## Stack
- **Language:** Swift 6+, SwiftUI, AppKit
- **Project Generation:** XcodeGen (`project.yml` generates `Grasslook.xcodeproj`)
- **Platform Target:** macOS 14.0+
- **Persistence:** Local JSON config (`~/Library/Application Support/Grasslook/config.json` via `GrasslookConfigStore`), local `UserDefaults` statistics counters, and Publik sign-in/usage telemetry (`Sources/Core/Publik/`, see `## publik API`).
- **System APIs:**
  - `NSWorkspace.notificationCenter` for app activation lifecycle observation.
  - `Accessibility API` (`AXUIElement`) universal address bar inspection & AppleScript bridge.
  - `CGEventSource` for idle state detection to pause break timers.
  - `NSSound` for audio cues.

## How the repo works
- `Sources/GrasslookApp/`: Application entry point (`@main`), `MenuBarExtra` lifecycle, `GrasslookStatus` / `GrasslookStatusStore`, `PermissionHealthMonitor`, `GrasslookMenuView`, `GrasslookCoordinator`, and App Delegate.
- `Sources/Core/Breaks/`: `BreakScheduler`, deadline-driven timer state machine (Micro breaks: 20s/20m; Long breaks: 5m/60m), `FocusSchedule` wind-down and curfew rules.
- `Sources/Core/Friction/`: `AppInterceptionEngine`, `BrowserMonitor` (universal AX + AppleScript URL extractor), `CooldownManager`, `InterceptionPolicy`, `InstalledAppsProvider`, target app/domain matchers.
- `Sources/Core/Persistence/`, `Core/Publik/`, `Core/Sensors/`, `Core/System/`, `Core/Analytics/`: `GrasslookConfigStore`, `Publik` gate/telemetry, idle/presentation sensors, CLI and Login Item helpers, and local metrics.
- `Sources/UI/Overlays/`: `OverlayWindowController`, `OverlaySession`, `BreakOverlayView`, `BreathingBubbleView`, `BreakGlassSection`, active-display `.floating` friction card, and opaque secondary break scrims.
- `Sources/UI/Settings/`, `UI/Onboarding/`, `UI/Publik/`, `UI/Sensory/`, `UI/Theme/`: Consolidated 3-pane preferences (`Breaks & Sound`, `Focus & Delays`, `Stats & System`), first-run `OnboardingView`, `PublikGateWindowController`, audio/notification cues, `ForestTheme`, and `GlassSurface`.
- `Tests/`: Unit, integration, and architecture/UX fitness tests (`GrasslookTests`, `UIFitnessTests`, timing, interception, browser discovery, and config persistence suites).

## Working rules

- Before building anything multistep, include a verification plan.  
- Bias towards smaller, compartmentalized changes. Tight scope, clear checkpoint, review, adjust, repeat.  
- When a task is vague, ask questions until the goal is clear before writing code.  
- Match existing patterns; don't introduce new dependencies without asking (deps are declared in `project.yml`).  
- **Never edit the generated `.xcodeproj` directly** — change `project.yml` and regenerate.  

## Build / test / run

\# Generate the Xcode project after editing project.yml

`xcodegen generate`

\# Build (open in Xcode or use xcodebuild)

`xcodebuild -project "Grasslook.xcodeproj" -scheme Grasslook build`

\# Test

`xcodebuild -project "Grasslook.xcodeproj" -scheme Grasslook test`

\# Package / sign / notarize

`./build_and_package.sh`

- Run tests (including snapshot tests) before declaring a task complete.  
- If snapshot tests fail, inspect the diff before re-recording — don't blindly re-record baselines.  
- Fix root causes; never disable a failing test or bypass a check to make it pass.

## Verification

1. **Unit Testing:** Validate state transitions in `BreakScheduler`, regex matching and domain parsing in `BrowserMonitor`, and cooldown tracking in `CooldownManager`.
2. **Build Verification:** Run `xcodegen generate` and `xcodebuild -project "Grasslook.xcodeproj" -scheme Grasslook build` after every architectural step.
3. **Interactive / Manual Verification:** 
   - Test multi-monitor overlay window positioning and level (`.floating` / `.screenSaver`).
   - Test accessibility permissions prompt and live browser tab URL interception across major and niche browsers (Safari, Chrome, Helium, Dia, Blanc, etc.).
   - Verify idle detection pauses timers when inactive.



## Guardrails

### Always do (autopilot)

- Read files, run tests, run lint/typecheck  
- Regenerate the project with XcodeGen after `project.yml` edits  
- Format Swift to match existing style

### Ask first (consequences)

- Adding, removing, or version-bumping dependencies in `project.yml`  
- Changing entitlements, code-signing, or notarization config  
- Re-recording snapshot baselines

### Never do (hard lines — enforce with a PreToolUse hook, not just this file)

- Run anything `git` commands. The project is NOT a git project. Common example commands includes:  
  - Force-push, `git reset --hard`, or delete branches  
  - Showing the working tree status / `git status`  
  - Showing commit logs / `git log`  
  - Printing lines that match a pattern / `git grep`  
- Commit secrets, signing certs, provisioning profiles, API keys, or notarization credentials  
- Alter or strip entitlements outside the sanctioned `build_and_package.sh` flow  
- Edit generated `.xcodeproj` files by hand (always edit `project.yml` and run `xcodegen generate`)  

## Audited System Gaps & Pre-Tool-Use Hook Policies

Currently none. Add gaps that you may find when prompted by the user here.

>   
> Never-do rules belong in a pre-tool-use hook, not just this file. A line here is a request the agent can ignore; a hook is a wall it can't. Highest-priority hooks for this repo: block writes outside the repo/user-library, block git commands, and block committing signing/notarization credentials.  


## publik API
- Base URL: https://publikhq.com/api/v1 (OpenAI Chat Completions, Responses, Anthropic Messages)
- Models: publik-fast, publik-balanced, publik-smart or a vendor/model name from GET /models; never a bare model name
- Sign in with publik: the publik module's gate runs at start-up, before the first screen; it also sends usage telemetry. The sign-in runs inside the app (embed_url), never in a browser
- Key: per-install `pk_` from POST /installs, stored at the publik credential path; env PUBLIK_API_KEY / PUBLIK_API_BASE_URL override
- App token: publik-app-token.txt (public by design, committed) or PUBLIK_APP_TOKEN
- 402: show error.message; Get a plan shows error.plan_embed_url (else error.embed_url) inside the app; error.top_up_url only for a command-line app or when neither is there
- Show use: GET /wallet used_percent or prepaid_remaining_percent, never money
- Never print or log a key
- Docs: https://publikhq.com/llms.txt, https://publikhq.com/developers, https://publikhq.com/skills/api.md
