# Resonata for Windows

The Windows version of [Resonata](<../Resonata - macOS/README.md>): now playing,
synced lyrics, an album-coloured wave, notes, app shortcuts, a timer and a file
shelf. Windows has no notch and its windows use the top of the screen, so here
Resonata lives on the **right edge, a fifth of the way down**, as a slim stripe
in the song's colour, nearly out of sight, with an orange dot while Claude Code
or Vibe works. The pointer on it grows it into a little player along the edge:
the cover, how far the song has got, the song and artist read downwards, back,
play or pause and next, and the Claude Code and Vibe rings side by side. In
Hover mode, staying there opens the whole panel, a tall little window of its own
standing off the edge, with the cover flying out of the little player into it;
moving away closes it. In Click mode a click opens it and another closes it. The
shortcut (Ctrl + Shift + Space, or Alt + Shift + N) or the tray icon opens the
panel at once. The pages are stacked: the wheel, or two fingers up and down,
turns them. For a new song or when the timer ends the tab widens for a moment
into a strip that says more.

With nothing playing, no timer running and nothing else going on, the tab
slides away completely after ten seconds. It comes back when something
happens, or for the pointer on the very edge of the screen.

**Claude Code and Mistral Vibe** are optional (Settings, off by default). Each
adds a ring to the tab, which grows longer for it: how much of the limit is
used, turning while a session works, amber while one waits for you. A session
that stops to ask, or finishes a long piece of work, slides out a message; a
click on it goes to the app the session runs in. The panel gets a Limits page;
the music page keeps saying "Nothing playing" rather than showing the limits,
and the panel opens where it was left, not on the limits.

The interface is in English by default, with Czech in Settings.

It doesn't listen to the computer's sound. It reads what Windows' own media
flyout shows, so it works with Spotify, browser tabs and most other players.

See [`NAVOD.md`](NAVOD.md) for the Czech step-by-step.

## Building

Needs the .NET 10 SDK and Inno Setup 6.

```
.\build.ps1
```

runs the tests, publishes a self-contained build for each processor and writes
two Setups: `out\Resonata-Setup-<version>.exe` for x64 and
`out\Resonata-ARM64-Setup-<version>.exe` for ARM64 PCs (Snapdragon X and the
like). `-Arch x64` or `-Arch arm64` builds just one. The version is `<Version>`
in `src\Resonata.csproj`.

An x64 PC can't run the ARM64 build, so CI tries it on GitHub's
`windows-11-arm`: the logic tests natively and as the x64 build emulated, the
x64 Setup and then the ARM64 Setup over it, and the installed copy taking its
snapshots, which it keeps as the run's `arm64-snapshots`.

For everyday work:

```
dotnet run --project src
dotnet run --project tests
```

`RESONATA_DEMO=1` shows a made-up song instead of what's playing.
`RESONATA_SNAP=<folder>` drives every state, photographs it and quits; among
them `opening-1`, `opening-2` and `closing`, the cover in flight.

`tests\pointer-test.ps1 -Exe <Resonata.exe>` drives the real pointer and wheel:
resting on the edge, staying, touchpad swipes on the panel and on the pill, the
wheel. A touchpad's swipe and a Mac streaming Windows both arrive as sideways
wheel steps, which is what it sends. It reads back what happened from the log
(`RESONATA_TRACE=1`). It takes over the pointer, so CI runs it on both x64 and
ARM64.

## Install, update, uninstall

Setup installs into `C:\Program Files\Resonata`, which needs an administrator's
confirmation. **An update is just the next Setup run over the top**: the same
`AppId` finds the installed copy and replaces it. Notes and settings live in
`%APPDATA%\Resonata`, so they aren't touched.

Resonata checks this repository's GitHub Releases once a day and offers to fetch
and run the new Setup. It takes the newest release with an asset named
`Resonata-Setup*.exe`, or on Windows on ARM64 `Resonata-ARM64-Setup*.exe` when
the release has one. It asks Windows itself (`IsWow64Process2`), so a copy of
the x64 build running emulated on ARM64 moves over to the native build at its
next update. The ARM64 Setup's name doesn't start with `Resonata-Setup`, so the
updater of 1.1.0 and older, which takes the first asset with that name, never
fetches it. An ARM64 PC takes the x64 Setup from a release that has no ARM64
one (1.4.0 to 1.4.6 are x64 only). Tag Windows releases `win-v1.2.3` and publish them with
"Set as latest" off (`gh release create --latest=false`): the Mac app reads the
repository's latest release, so that has to stay the Mac's.

`.\build.ps1 -TestInstall` also builds a variant that installs into the user's
own folder without admin rights, for trying upgrade and uninstall. Never publish
that one.

Setup isn't code-signed (that needs a paid certificate), so SmartScreen can warn
about it, and an update is trusted on HTTPS plus a check that the download is a
newer Resonata Setup, not on a signature as on the Mac.

## What each part does

| Path | Job |
|---|---|
| `src/Logic/Core.cs` | Everything with no UI: playhead, LRC, motion, Pomodoro, accent colour, spring, rules. Tested |
| `src/Logic/Ai.cs` | Claude Code's and Vibe's sessions and limits, read from their text. Tested |
| `src/Services/AiMonitors.cs` | Watches the session files of both and asks each for its limits |
| `src/Logic/Feeds.cs` | The rules of what came with the Mac's 1.0.15: files arriving, GitHub's news, what was copied, the fade at a timer's end. Tested |
| `src/Services/Feeds.cs` | The folders watched, GitHub asked through `gh`, the clipboard looked at, Spotify faded |
| `src/Model/` | The panel's state and the settings file |
| `src/Services/MediaService.cs` | Now playing and transport, via Windows' media sessions |
| `src/Services/Stores.cs` | Lyrics, notes, shelf, app shortcuts, login item |
| `src/Services/System.cs` | Battery, headphones, Spotify's volume, hot key, calendar, updater, icons |
| `src/UI/NotchWindow.xaml.cs` | The window: the shape's spring, pointer watching, clicks outside, pages |
| `src/UI/` | The pages, the settings window, the tray icon, demo mode |
| `installer/Resonata.iss` | The installer and uninstaller |
| `tests/` | The logic tests, in the plain style of the Mac's |

## Lyrics

Looked up on LRCLIB only with *Lyrics* switched on in Settings, and only for
songs: something with an artist that runs 30 s – 15 min, so not a podcast, a
film or a live stream. When the exact match misses, the search result nearest
the song's length is used, and none if the nearest is more than 10 s out.
Click the lyric line for five lines of the song at once, as on the Mac since
1.0.16: the sung line big and white, the one above faded, three dim below;
click a line to jump there. A stream with no length shows **LIVE** instead of a bar stuck at 0:00.

## Differences from the Mac

- Retracts fully into the right edge instead of sitting in a notch, so nothing
  covers the screen. While hidden the pointer is watched by position, with no
  window there to get in the way. Only the last column of pixels, as tall as the
  panel around the line it opens on, reacts to a click; that click opens the
  panel and goes no further.
- The open panel is a little window standing off the edge, every corner round,
  instead of a notch grown down from the top.
- The timer's countdown shows in the pill when it's out and in the tray tooltip,
  not permanently.
- From the Mac's 1.0.15, each off until switched on: a message for a finished
  download or a screenshot (a new file in Downloads or Pictures\Screenshots; a
  click shows it in Explorer), GitHub's news of up to four repositories, a
  clipboard page kept in memory only, and a timer that fades the music out at
  its end. Not here: Focus going on or off (Windows has no interface a desktop
  app may ask), dragging a file out of the message, and the messages' three
  directions — on the tab they all come out the same way. Written after the
  Mac's and tested as logic; none of it has been seen running on Windows yet.
- Claude Code's limits come from `claude /usage`, so the `claude` command has to
  be installed and signed in; the Claude desktop app alone gives the sessions'
  states and messages, but no limits. Vibe's allowance is asked for by Vibe's
  own Python with Vibe's own sign-in. Resonata touches no key or token of
  either. Written after the Mac's; Vibe's part has not been run on Windows yet.
- The calendar reads private `.ics` links. Windows has nothing a desktop app can
  simply ask for your events.
- No Apple Music heart: nothing on Windows to talk to.
- Spotify's volume moves the slider in Spotify's own window, as AppleScript's
  `sound volume` does on the Mac, through UI Automation (Windows' interface for
  screen readers; Spotify has no other way in). It works with the window
  minimised and for a device Spotify plays on through Connect. Spotify's slider
  takes tenths, so the level moves in steps of 10. A minimised window reports a
  change only when next asked something, so the last level is sent once more
  when a drag stops. With no Spotify window, the Windows mixer's level for
  Spotify instead, which is this PC's alone.

## Cost

Measured on this development PC: about 0.4 % of one core while hidden and 3.9 %
open with the wave moving. The bars and wave stop when nothing plays or nothing
is on screen.

## License

MIT — see `LICENSE` in the repository root. Uses
[Ical.Net](https://github.com/ical-org/ical.net) and
[NAudio](https://github.com/naudio/NAudio), under their own MIT licenses.
