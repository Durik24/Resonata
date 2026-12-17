import AppKit
import SwiftUI

/// Opens the settings window from the right-click menu.
///
/// An ordinary window rather than SwiftUI's `Settings` scene: that scene is
/// opened from an app's menu bar, and Resonata has none.
@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()

    private var window: NSWindow?

    func show() {
        if window == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            window.title = L.t("Resonata – Settings", "Resonata – Nastavení")
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        // An accessory app has to step forward for its window to take keys.
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    @AppStorage(Preferences.Key.idleTimeout) private var idleTimeout = 10.0
    @AppStorage(Preferences.Key.animationSpeed) private var speed = AnimationSpeed.normal.rawValue
    @AppStorage(Preferences.Key.waveColour) private var waveColour = WaveColour.album.rawValue
    @AppStorage(Preferences.Key.customWaveColour) private var customHex = "#FFFFFF"
    @AppStorage(Preferences.Key.showLyrics) private var showLyrics = true
    @AppStorage(Preferences.Key.hotKey) private var hotKey = HotKeyChoice.shiftCommandSpace.rawValue
    @AppStorage(Preferences.Key.showSongPeek) private var showSongPeek = true
    @AppStorage(Preferences.Key.showCalendar) private var showCalendar = true
    @AppStorage(Preferences.Key.showChargingPeek) private var showChargingPeek = true
    @AppStorage(Preferences.Key.showHeadphonesPeek) private var showHeadphonesPeek = true
    @AppStorage(Preferences.Key.meetingReminder) private var meetingReminder = true
    @AppStorage(Preferences.Key.showClaude) private var showClaude = false
    @AppStorage(Preferences.Key.showVibe) private var showVibe = false
    @AppStorage(Preferences.Key.pomodoroWork) private var pomodoroWork = 25
    @AppStorage(Preferences.Key.pomodoroRest) private var pomodoroRest = 5
    @AppStorage(Preferences.Key.pomodoroLongRest) private var pomodoroLongRest = 15
    @AppStorage(Preferences.Key.pomodoroRounds) private var pomodoroRounds = 4
    @AppStorage(Preferences.Key.openMode) private var openMode = OpenMode.nook.rawValue
    @AppStorage(Preferences.Key.pageSwipe) private var pageSwipe = PageSwipe.withFingers.rawValue
    @AppStorage(Preferences.Key.quickApps) private var quickApps = ""
    @AppStorage(Preferences.Key.checkForUpdates) private var checkForUpdates = true
    @AppStorage(Preferences.Key.language) private var language = AppLanguage.system.rawValue
    @AppStorage(Preferences.Key.skipDeclined) private var skipDeclined = true
    @AppStorage(Preferences.Key.showDownloadPeek) private var showDownloadPeek = false
    @AppStorage(Preferences.Key.showScreenshotPeek) private var showScreenshotPeek = false
    @AppStorage(Preferences.Key.showFocusPeek) private var showFocusPeek = false
    @AppStorage(Preferences.Key.showGitHub) private var showGitHub = false
    @AppStorage(Preferences.Key.gitHubRepos) private var gitHubRepos = ""
    @AppStorage(Preferences.Key.showClipboard) private var showClipboard = false
    @AppStorage(Preferences.Key.showLimitWarnings) private var showLimitWarnings = true
    @AppStorage(Preferences.Key.allowPosts) private var allowPosts = true
    @AppStorage(Preferences.Key.notchTap) private var notchTap = false
    @AppStorage(Preferences.Key.tapSensitivity) private var tapSensitivity = TapSensitivity.gentle.rawValue
    @AppStorage(Preferences.Key.tapByDay) private var tapByDay = true
    @AppStorage(Preferences.Key.tapFrom) private var tapFrom = 6 * 60
    @AppStorage(Preferences.Key.tapUntil) private var tapUntil = 19 * 60
    @ObservedObject private var tap = NotchTap.shared
    @ObservedObject private var updater = Updater.shared
    @ObservedObject private var calendar = CalendarStore.shared

    @State private var openAtLogin = LoginItem.isEnabled
    @State private var hotKeyTaken = false
    /// The calendars switched off, kept here so a toggle redraws at once.
    @State private var calendarsOff = Preferences.calendarsOff

    var body: some View {
        Form {
            Section(L.t("General", "Obecné")) {
                Toggle(L.t("Open at login", "Spouštět po přihlášení"), isOn: $openAtLogin)
                    .onChange(of: openAtLogin) { _, on in
                        LoginItem.set(on)
                        openAtLogin = LoginItem.isEnabled
                    }
                // Each string is picked once, at launch — see `L` — so a new
                // language shows from the next start, and the label says so.
                Picker(L.t("Language (after a restart)", "Jazyk (po restartu)"), selection: $language) {
                    ForEach(AppLanguage.allCases) { Text($0.title).tag($0.rawValue) }
                }
                Picker(L.t("Keyboard shortcut", "Klávesová zkratka"), selection: $hotKey) {
                    ForEach(HotKeyChoice.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .onChange(of: hotKey) { _, value in
                    hotKeyTaken = !HotKey.shared.apply(HotKeyChoice(rawValue: value) ?? .off)
                }
                if hotKeyTaken {
                    Text(L.t("Another app already uses this shortcut. Pick a different one.",
                             "Tuhle zkratku už používá jiná aplikace. Vyber jinou."))
                        .font(.caption)
                        .foregroundStyle(.red)
                } else {
                    Text(L.t("Opened with the shortcut, the panel takes the keyboard: Esc closes it, Space plays and pauses.",
                             "Po otevření zkratkou si panel vezme klávesnici: Esc ho zavře, mezerník pustí a zastaví hudbu."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section(L.t("Updates", "Aktualizace")) {
                Toggle(L.t("Check for new versions automatically", "Hledat nové verze automaticky"),
                       isOn: $checkForUpdates)
                LabeledContent(L.t("Version \(Updater.currentVersion)", "Verze \(Updater.currentVersion)")) {
                    updateStatus
                }
            }

            Section {
                Picker(L.t("Open the notch", "Otevírat notch"), selection: $openMode) {
                    ForEach(OpenMode.allCases) { Text($0.title).tag($0.rawValue) }
                }
                Toggle(L.t("Tap the screen beside the camera", "Ťuknutí na displej vedle kamery"), isOn: $notchTap)
                if notchTap {
                    Picker(L.t("Tap", "Ťuknutí"), selection: $tapSensitivity) {
                        ForEach(TapSensitivity.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    Toggle(L.t("Only by day", "Jen přes den"), isOn: $tapByDay)
                    if tapByDay {
                        Picker(L.t("Listens from", "Zapne se v"), selection: $tapFrom) {
                            ForEach(Self.tapHourChoices(tapFrom), id: \.self) { Text(Self.clock($0)).tag($0) }
                        }
                        Picker(L.t("Rests from", "Vypne se v"), selection: $tapUntil) {
                            ForEach(Self.tapHourChoices(tapUntil), id: \.self) { Text(Self.clock($0)).tag($0) }
                        }
                    }
                    LabeledContent(L.t("Right now", "Právě teď")) {
                        switch tap.state {
                        case .ready: Text(L.t("Ready", "Připraveno")).foregroundStyle(.green)
                        case .dark: Text(L.t("Dark — tap twice", "Tma — ťukni dvakrát")).foregroundStyle(.orange)
                        case .resting:
                            Text(L.t("Off until \(Self.clock(tapFrom))", "Vypnuto do \(Self.clock(tapFrom))"))
                                .foregroundStyle(.secondary)
                        case .off: Text(L.t("Starting…", "Spouští se…")).foregroundStyle(.secondary)
                        }
                    }
                }
                Picker(L.t("Animation", "Animace"), selection: $speed) {
                    ForEach(AnimationSpeed.allCases) { Text($0.title).tag($0.rawValue) }
                }
                Picker(L.t("Shrink the notch after a pause of", "Zmenšit notch po pauze za"),
                       selection: $idleTimeout) {
                    ForEach(Preferences.idleChoices, id: \.self) { Text("\(Int($0)) s").tag($0) }
                }
            } header: {
                Text(L.t("Opening", "Otevírání"))
            } footer: {
                if notchTap {
                    Text(L.t("Tap the frame just left of the camera to open or close the panel. A MacBook's screen doesn't feel touch, so Resonata reads its light sensor, which goes dark under your finger, and the gyroscope, which feels the screen pushed back: one without the other doesn't count. In the dark, tap twice. It does nothing while you type or the lid moves.",
                             "Ťukni na rámeček kousek vlevo od kamery a panel se otevře nebo zavře. Displej MacBooku dotyk necítí, takže Resonata čte senzor světla, který pod prstem ztmavne, a gyroskop, který cítí zatlačení displeje: jedno bez druhého se nepočítá. Ve tmě ťukni dvakrát. Nedělá nic, když píšeš nebo se hýbe víkem."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if tapByDay {
                        Text(L.t("At night it rests: in a dim room a hand passing over the screen darkens the sensor almost as much as a finger, and the panel would open on its own.",
                                 "V noci odpočívá: v šeru ztmaví senzor i ruka, která jen přejede nad displejem, skoro stejně jako prst, a panel by se otevíral sám."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                Picker(L.t("Swipe between pages", "Swipe mezi stránkami"), selection: $pageSwipe) {
                    ForEach(PageSwipe.allCases) { Text($0.title).tag($0.rawValue) }
                }
                Toggle(L.t("Lyrics", "Texty písní"), isOn: $showLyrics)
                Toggle(L.t("Calendar beside the player", "Kalendář vedle přehrávače"), isOn: $showCalendar)
                Toggle(L.t("Clipboard history page", "Stránka s historií schránky"), isOn: $showClipboard)
                Picker(L.t("Wave colour", "Barva vlny"), selection: $waveColour) {
                    ForEach(WaveColour.allCases) { Text($0.title).tag($0.rawValue) }
                }
                if waveColour == WaveColour.custom.rawValue {
                    ColorPicker(L.t("Custom colour", "Vlastní barva"), selection: customColour,
                                supportsOpacity: false)
                }
            } header: {
                Text(L.t("Open panel", "Otevřený panel"))
            } footer: {
                Text(L.t("Lyrics come from LRCLIB, which is sent the song's title and artist. Switched off, nothing is sent. Click the lyric line in the panel for more of the song. The clipboard page keeps the last 20 things you copy, in memory only: quitting Resonata forgets them, and what a password manager marks as secret is never kept.",
                         "Texty jsou z LRCLIB, kam se posílá název a interpret skladby. Když jsou vypnuté, neposílá se nic. Kliknutím na řádek textu v panelu uvidíš víc písně. Stránka schránky drží posledních 20 zkopírovaných věcí jen v paměti: po ukončení Resonaty je zapomene a to, co správce hesel označí jako tajné, neukládá nikdy."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            // Which calendars count, once the calendar is connected.
            if calendar.access == .granted, !calendar.calendars.isEmpty {
                Section {
                    ForEach(calendar.calendars) { item in
                        Toggle(isOn: calendarOn(item.id)) {
                            HStack(spacing: 6) {
                                Text(item.title)
                                Text(item.account)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    Toggle(L.t("Leave out events I declined", "Vynechat události, které jsem odmítl"),
                           isOn: $skipDeclined)
                        .onChange(of: skipDeclined) { _, _ in CalendarStore.shared.reload() }
                } header: {
                    Text(L.t("Calendars", "Kalendáře"))
                } footer: {
                    Text(L.t("Only these show beside the player and get the reminder five minutes ahead.",
                             "Jen tyhle se ukazují vedle přehrávače a jen na ně přijde připomínka pět minut předem."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Toggle(L.t("New song", "Nová skladba"), isOn: $showSongPeek)
                Toggle(L.t("Battery — charging and low battery", "Baterie — nabíjení a slabá baterie"),
                       isOn: $showChargingPeek)
                Toggle(L.t("Headphones connected", "Připojená sluchátka"), isOn: $showHeadphonesPeek)
                Toggle(L.t("Calendar event, 5 minutes before", "Událost z kalendáře 5 min předem"),
                       isOn: $meetingReminder)
                Toggle(L.t("Download finished", "Dokončené stahování"), isOn: $showDownloadPeek)
                Toggle(L.t("Screenshot taken", "Pořízený snímek obrazovky"), isOn: $showScreenshotPeek)
                Toggle(L.t("Focus on and off", "Zapnutí a vypnutí soustředění"), isOn: $showFocusPeek)
                Toggle(L.t("Claude Code or Vibe limit running out", "Docházející limit Claude Code nebo Vibe"),
                       isOn: $showLimitWarnings)
                Toggle(L.t("From scripts (resonata:// links)", "Ze skriptů (odkazy resonata://)"), isOn: $allowPosts)
            } header: {
                Text(L.t("Messages in the notch", "Zprávy v notchi"))
            } footer: {
                Text(L.t("They slide out of the closed notch for a moment. While the panel is open, a reminder, low battery or the end of the timer wait until you close it. A download or a screenshot drops down under the notch: click it to see it in Finder, or drag it out. For those two macOS asks once whether Resonata may read the folder, and for Focus whether it may know that one is on. The limit message comes when Claude Code's session or week, or Vibe's month, passes 80 % and again at 90 %, and once more when it is back. Scripts can send their own message: open -g \"resonata://show?title=Build%20done&color=green\", or the resonata-post command in Tools.",
                         "Na chvíli se vysunou ze zavřeného notche. Když je panel zrovna otevřený, připomínka, slabá baterie a konec časovače počkají, až ho zavřeš. Stažený soubor a snímek obrazovky sjedou pod notch: klik ho ukáže ve Finderu, nebo ho odtáhni. U těch dvou se macOS jednou zeptá, jestli Resonata smí číst složku, a u soustředění, jestli smí vědět, že je zapnuté. Zpráva o limitu přijde, když relace nebo týden Claude Code či měsíc Vibe přesáhne 80 % a znovu 90 %, a ještě jednou, až se limit obnoví. Skripty můžou poslat vlastní zprávu: open -g \"resonata://show?title=Hotovo&color=green\", nebo příkaz resonata-post ve složce Tools."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle(L.t("GitHub in the notch", "GitHub v notchi"), isOn: $showGitHub)
                if showGitHub {
                    TextField(L.t("Repositories", "Repozitáře"), text: $gitHubRepos,
                              prompt: Text(verbatim: "owner/name, owner/name"))
                        .autocorrectionDisabled()
                }
            } header: {
                Text("GitHub")
            } footer: {
                Text(L.t("A message slides out to the left when somebody else pushes to one of these repositories, when its checks fail, or when it has a new release; a click opens it on GitHub. Up to four. Asked every two minutes through the gh command when it is installed and signed in — Resonata never sees the sign-in — and otherwise without signing in, which sees public repositories only and asks less often.",
                         "Zpráva se vysune doleva, když do některého z těch repozitářů pushne někdo jiný, když selžou testy nebo když vyjde nový release; klik to otevře na GitHubu. Nejvýš čtyři. Ptá se každé dvě minuty přes příkaz gh, když je nainstalovaný a přihlášený — Resonata přihlášení nikdy nevidí — a jinak bez přihlášení, což vidí jen veřejné repozitáře a ptá se méně často."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle(L.t("Claude Code in the notch", "Claude Code v notchi"), isOn: $showClaude)
            } header: {
                Text("Claude Code")
            } footer: {
                Text(L.t("A ring showing how much of the session limit is used. It sits beside the notch while a session is working or waiting for you, and in the open panel; a session that stops to ask something, or finishes, slides out a message. Read from Claude Code on this Mac: its session files and its own /usage.",
                         "Kroužek ukazuje, kolik z limitu relace je využito. Je vedle notche, dokud nějaká relace pracuje nebo na tebe čeká, a v otevřeném panelu; když se relace na něco zeptá nebo skončí, vysune se zpráva. Čte se z Claude Code na tomhle Macu: ze souborů relací a z jeho vlastního /usage."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle(L.t("Mistral Vibe in the notch", "Mistral Vibe v notchi"), isOn: $showVibe)
            } header: {
                Text("Mistral Vibe")
            } footer: {
                Text(L.t("The same for Vibe: a ring showing how much of the month's Vibe allowance is used, and a message when a session asks for an approval or finishes. Read from Vibe on this Mac: its session files, and the allowance from Mistral through Vibe's own code and sign-in — Resonata never sees the key.",
                         "Totéž pro Vibe: kroužek ukazuje, kolik z měsíčního limitu Vibe je využito, a když relace požádá o schválení nebo skončí, vysune se zpráva. Čte se z Vibe na tomhle Macu: ze souborů relací, a limit od Mistralu přes vlastní kód a přihlášení Vibe — Resonata klíč nikdy nevidí."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                NumberRow(title: L.t("Work", "Práce"), unit: "min", value: $pomodoroWork, range: 1...240)
                NumberRow(title: L.t("Break", "Pauza"), unit: "min", value: $pomodoroRest, range: 1...240)
                NumberRow(title: L.t("Long break", "Dlouhá pauza"), unit: "min",
                          value: $pomodoroLongRest, range: 1...240)
                NumberRow(title: L.t("Long break after", "Dlouhá pauza po"),
                          unit: pomodoroRounds == 1 ? L.t("round", "kole") : L.t("rounds", "kolech"),
                          value: $pomodoroRounds, range: 1...12)
                HStack {
                    Spacer()
                    Button(L.t("Default (25 + 5)", "Výchozí (25 + 5)")) {
                        let plan = PomodoroPlan.standard
                        pomodoroWork = plan.work
                        pomodoroRest = plan.rest
                        pomodoroLongRest = plan.longRest
                        pomodoroRounds = plan.rounds
                    }
                }
            } header: {
                Text("Pomodoro")
            } footer: {
                Text(L.t("Work and breaks take turns until you cancel the timer. A change counts from the next phase.",
                         "Práce a pauzy se střídají, dokud časovač nezrušíš. Změna platí od další fáze."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(L.t("Apps in the notch", "Aplikace v notchi")) {
                let apps = QuickApps.urls(from: quickApps)
                ForEach(Array(apps.enumerated()), id: \.element) { index, url in
                    HStack(spacing: 8) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                            .resizable()
                            .frame(width: 18, height: 18)
                        Text(QuickApps.name(of: url))
                        Spacer()
                        Button { move(index, by: -1) } label: { Image(systemName: "chevron.up") }
                            .buttonStyle(.borderless)
                            .disabled(index == 0)
                            .accessibilityLabel(L.t("Move up", "Posunout výš"))
                        Button { move(index, by: 1) } label: { Image(systemName: "chevron.down") }
                            .buttonStyle(.borderless)
                            .disabled(index == apps.count - 1)
                            .accessibilityLabel(L.t("Move down", "Posunout níž"))
                        Button { QuickApps.remove(url) } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                            .help(L.t("Remove", "Odebrat"))
                            .accessibilityLabel(L.t("Remove", "Odebrat"))
                    }
                }
                HStack {
                    Button(L.t("Add an app…", "Přidat aplikaci…")) { QuickApps.chooseAndAdd() }
                        .disabled(apps.count >= QuickApps.limit)
                    Spacer()
                    Button(L.t("Defaults", "Výchozí")) {
                        QuickApps.save(QuickApps.defaultPaths().map { URL(fileURLWithPath: $0) })
                    }
                }
            }

        }
        .formStyle(.grouped)
        // A fixed height that scrolls, rather than a window that grows past
        // the bottom of the screen as settings are added.
        .frame(width: 440, height: 640)
        // The list of calendars is read with the events; nothing has asked
        // for those yet if the panel hasn't been opened since launch.
        .onAppear { CalendarStore.shared.reload() }
    }

    /// What the updater is up to, and the one button that fits it.
    @ViewBuilder private var updateStatus: some View {
        switch updater.state {
        case .idle:
            Button(L.t("Check now", "Zkontrolovat")) { updater.check() }
        case .checking:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(L.t("Checking…", "Hledám…")).foregroundStyle(.secondary)
            }
        case .upToDate:
            HStack(spacing: 8) {
                Text(L.t("Up to date", "Nejnovější")).foregroundStyle(.secondary)
                Button(L.t("Check now", "Zkontrolovat")) { updater.check() }
            }
        case .available(let release):
            HStack(spacing: 8) {
                Link(L.t("What's new", "Co je nového"), destination: release.page)
                Button(updater.canInstall ? L.t("Install \(release.version)", "Nainstalovat \(release.version)")
                                          : L.t("Download \(release.version)", "Stáhnout \(release.version)")) {
                    updater.install()
                }
                .buttonStyle(.borderedProminent)
            }
        case .installing:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(L.t("Installing…", "Instaluju…")).foregroundStyle(.secondary)
            }
        case .failed(let message):
            HStack(spacing: 8) {
                Text(message).font(.caption).foregroundStyle(.red)
                Button(L.t("Try again", "Zkusit znovu")) { updater.check() }
            }
        }
    }

    /// One calendar's switch: on unless it's in the list of those turned off.
    private func calendarOn(_ id: String) -> Binding<Bool> {
        Binding(get: { !calendarsOff.contains(id) },
                set: { on in
                    if on { calendarsOff.remove(id) } else { calendarsOff.insert(id) }
                    Preferences.calendarsOff = calendarsOff
                    CalendarStore.shared.reload()
                })
    }

    private func move(_ index: Int, by offset: Int) {
        var apps = QuickApps.urls(from: quickApps)
        let target = index + offset
        guard apps.indices.contains(index), apps.indices.contains(target) else { return }
        apps.swapAt(index, target)
        QuickApps.save(apps)
    }

    private var customColour: Binding<Color> {
        Binding(get: { Color(hex: customHex) ?? .white },
                set: { customHex = $0.hex })
    }

    /// Whole hours, plus the stored time when it isn't one (set by hand),
    /// so the picker never shows blank.
    static func tapHourChoices(_ current: Int) -> [Int] {
        let hours = Array(stride(from: 0, to: 1440, by: 60))
        return hours.contains(current) ? hours : (hours + [current]).sorted()
    }

    /// Minutes after midnight as the Mac writes a time: 19:00, or 7:00 PM.
    static func clock(_ minutes: Int) -> String {
        var parts = DateComponents()
        parts.hour = minutes / 60
        parts.minute = minutes % 60
        let date = Calendar.current.date(from: parts) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }
}

/// A number the user can type or step: "Práce   [ 25 ] min  ⌃⌄".
/// Typed values are kept within `range`.
private struct NumberRow: View {
    var title: String
    var unit: String
    @Binding var value: Int
    var range: ClosedRange<Int>

    var body: some View {
        // LabeledContent, not an HStack with a Text in it: a form lays out a
        // bare text field as a row of its own, and while one was being typed
        // in, a three-digit value pushed it onto a second line and the row
        // grew — the button below moved out from under the pointer.
        LabeledContent(title) {
            HStack(spacing: 6) {
                TextField(title, value: $value, format: .number)
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 56)
                    .onChange(of: value) { _, new in
                        let kept = min(max(new, range.lowerBound), range.upperBound)
                        if kept != new { value = kept }
                    }
                Text(unit)
                    .foregroundStyle(.secondary)
                    .frame(width: 42, alignment: .leading)
                Stepper(title, value: $value, in: range)
                    .labelsHidden()
            }
        }
    }
}
