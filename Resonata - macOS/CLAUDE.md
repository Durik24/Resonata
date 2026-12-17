# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Resonata is a menu-bar-less (`LSUIElement`) macOS 14+ app that draws a music player and other "activities" over the MacBook notch. It is Swift 6, AppKit + SwiftUI, and has no package manager. The git root is one level up (`../`) and holds a separate Windows version in `../Resonata - win11/`. Commit subjects say which one they touch: `Mac: …`, `Windows version 1.4.x: …`, `Version 1.0.x: …`.

## Commands

```
./build.sh          # swiftc every *.swift in this folder + clang the vendored adapter → ./Resonata.app, signed
./build.sh run      # build, then replace /Applications/Resonata.app and launch it (pkill -x Resonata first)
./test.sh           # build Tests/main.swift against all sources except ResonataApp.swift, then run it
./setup-signing.sh  # once per machine: creates the "Resonata Dev" identity so permissions survive rebuilds
swift Icon/make-icon.swift   # regenerate Icon/AppIcon.icns after changing the icon code
```

- **No Xcode needed.** `build.sh` compiles every `.swift` file in the project root, so a new source file is picked up automatically. Tests live in `Tests/`. `Resonata.xcodeproj` and `Xcode/` exist only for opening the project in Xcode. `Xcode/bundle-resources.sh` must stay in step with `build.sh`.
- **Tests** are a single script, `Tests/main.swift`, with no XCTest. Each assertion is a `check(cond, "name")`. Failures print `FAIL  name` and the run exits non-zero; success ends with a passed count. You can't run one test on its own. To focus on one area, temporarily comment out the other `// MARK:` sections, or read the output for the names you care about. `L.isCzech = true` is set at the top, so string checks expect Czech text.
- **Launching for real:** always run the installed copy with `open /Applications/Resonata.app`. A copy started directly from the binary in a terminal binds its panel to the current Space only, so it vanishes on other desktops. Debug output goes to stdout or NSLog; `log show` doesn't surface it reliably.
- **Debug env vars:** `RESONATA_DEMO=1` (made-up song and calendar, for screenshots), `RESONATA_DEBUG_FORCE_LIVE`, `RESONATA_DEBUG_TAP`, `RESONATA_DEBUG_CLICK`, `RESONATA_DEBUG_FRAMES`, `RESONATA_DEBUG_FILM`, `RESONATA_DEBUG_DIR`, `RESONATA_UPDATE_FEED` (point the updater at another feed).

## Releases

The version lives only in `build.sh`'s Info.plist heredoc: `CFBundleShortVersionString` (1.0.x) and `CFBundleVersion` (an integer that is bumped by one each release). The release flow:

1. Bump both values.
2. `./build.sh && ./test.sh`.
3. Commit `Version 1.0.x: …`.
4. Push.
5. `gh release create v1.0.x` with `Resonata-1.0.x-macOS-AppleSilicon.zip` (a `ditto -c -k --keepParent` of Resonata.app).

`Updater.swift` installs releases by itself. It picks the release asset whose name ends in `.zip` and contains `AppleSilicon`, and it accepts only a copy signed by the same certificate. Don't change the asset name pattern. Remote: `Durik24/Resonata`.

## Architecture

- **Window and visibility:** `NotchPanel.swift` (the largest file) holds `NotchPanelController`. It is a borderless, fixed-size `NSPanel` at main menu level + 3, with collection behavior `.canJoinAllSpaces, .stationary`. The SwiftUI notch shape animates inside the panel; the window is never resized per state. `updateVisibility` polls four times a second. It hides the panel over full-screen or Split View Spaces (`ManagedSpaces` in ScreenGeometry.swift, which uses private CGS Space lists, with a window-list test as fallback) and during Mission Control (Dock/WindowManager windows at layer 18/19). It also handles the hover, click, swipe, and scroll routing (`takesScroll`, `pageSwipeAxis`, `turnPage`).
- **Geometry:** `ScreenGeometry.swift` finds the real notch size (`safeAreaInsets`, `auxiliaryTopLeftArea`). `NotchFrame.swift` animates size, shape and sideways shift as a single unit pinned to the top edge.
- **State:** `NotchModel.swift` is the single observable model the views read: track, open state, page, lyrics, and the peek/activity flags. Song peek (`songPeeking`) and activities (`activityShown`) deliberately keep separate flags.
- **Views:** `NotchView.swift` draws the collapsed pill, the colour wash and open/close. `NotchView+Expanded.swift` draws the open panel (top page strip, player column, calendar column). Each page has its own `*View.swift`.
- **Now playing:** `MediaRemote.swift` streams system-wide now-playing data through the vendored `Vendor/mediaremote-adapter`. That's an Obj-C framework loaded by `/usr/bin/perl`, because MediaRemote reads are entitlement-gated since macOS 15.4. If the adapter fails, the app falls back to AppleScript against Spotify/Music (`NowPlaying.swift`, driven by `DistributedNotificationCenter` change events). The `NowPlayingSource` protocol is the seam between the two. Between syncs the playhead is interpolated (`Track.position(at:)`).
- **Activities:** `Activity.swift` holds the moments that slide out of the closed notch: charging, headphones, meetings, timer, Claude Code, Vibe, GitHub, files, and `posted` messages from scripts. Each one maps to an `ActivityLook` plus a `PeekSide` (right, left, or drop-down). The sources live in small single-purpose files (`Battery.swift`, `Headphones.swift`, `Claude.swift`, `Vibe.swift`, `GitHub.swift`, `FileWatch.swift`, `Focus.swift`, …). Most are off by default and switched on in `SettingsWindow.swift`, which is backed by `Preferences.swift` (UserDefaults keys and defaults).
- **Script posts:** `Post.swift` parses `resonata://show?title=…&detail=&symbol=&color=&url=&seconds=&side=`. `ResonataApp.application(_:open:)` handles the URL, and the scheme is registered in `build.sh`'s plist. `Tools/resonata-post` is the CLI wrapper, using `open -g`. The setting that allows posts is `Preferences.allowPosts`.
- **Notch tap:** `NotchTap.swift` reads Apple Silicon SPU sensors through IOKit HID (`AppleSPUHIDDriver`, vendor page 0xFF00: accel 3, gyro 9, ALS 4; lid angle on page 0x20). `TapDetector` is pure logic and is unit-tested. It combines a shadow from the light sensor, a screen twist from the gyro (−x, about 400 Hz), and an accel knock, and gates on recent keyboard and mouse input. In the dark it requires a double twist.
- **Language:** every user-facing string is written inline as `L.t("English", "Czech")` (`Language.swift`). Keep both languages whenever you add text. `NAVOD.txt` is the Czech user guide.
- **Entry point:** `ResonataApp.swift` (`@main`). It wires everything together, sets the `.accessory` policy, handles the login item, and contains the only code that tests can't link.

## Constraints that are on purpose

- **No audio or screen capture.** The bars and wave are made-up motion (`Motion.swift`). Don't add ScreenCaptureKit, process taps, AVFoundation capture, or an audio usage string.
- **No camera and no Accessibility permission.** Hot keys use Carbon. The only permissions the app asks for are Automation (Spotify/Music), Calendar (on demand) and Focus (on demand).
- **CPU budget matters.** The bars are `CALayer`s on a display link that stops when playback pauses. Redraws are paced (`progressInterval` in NotchView+Expanded.swift, `LyricsView.lineStarts`). Don't poll players every second; listen for their notifications instead.
- **Panel focus:** the panel uses `becomesKeyOnlyIfNeeded`, and the hosting view sets `needsPanelToBecomeKey = false`. `releaseKeyboard` hands focus back when the panel closes. Changing either breaks typing in the user's other apps.
- **Hit-testing:** `.contentShape(NotchShape())` lets clicks on the transparent area pass through to the menu bar.
