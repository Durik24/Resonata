import AppKit
import SwiftUI

/// Everything the settings window can change, in one place, stored in
/// `UserDefaults`. Views read the same keys through `@AppStorage`, so a
/// change in the settings window shows in the notch at once.
enum Preferences {

    enum Key {
        static let idleTimeout = "idleTimeout"
        static let animationSpeed = "animationSpeed"
        static let waveColour = "waveColour"
        static let customWaveColour = "customWaveColour"
        static let showLyrics = "showLyrics"
        static let hotKey = "hotKey"
        static let showSongPeek = "showSongPeek"
        static let quickApps = "quickApps"
        static let showCalendar = "showCalendar"
        static let openMode = "openMode"
        static let showChargingPeek = "showChargingPeek"
        static let showHeadphonesPeek = "showHeadphonesPeek"
        static let meetingReminder = "meetingReminder"
        static let pomodoroWork = "pomodoroWork"
        static let pomodoroRest = "pomodoroRest"
        static let pomodoroLongRest = "pomodoroLongRest"
        static let pomodoroRounds = "pomodoroRounds"
        static let pageSwipe = "pageSwipe"
        static let showClaude = "showClaude"
        static let showVibe = "showVibe"
        static let checkForUpdates = "checkForUpdates"
        static let language = "language"
        static let pinnedScreen = "pinnedScreen"
        static let calendarsOff = "calendarsOff"
        static let skipDeclined = "skipDeclinedEvents"
        static let showDownloadPeek = "showDownloadPeek"
        static let showScreenshotPeek = "showScreenshotPeek"
        static let showFocusPeek = "showFocusPeek"
        static let showGitHub = "showGitHub"
        static let gitHubRepos = "gitHubRepos"
        static let showClipboard = "showClipboard"
        static let timerStopsMusic = "timerStopsMusic"
        static let showLimitWarnings = "showLimitWarnings"
        static let allowPosts = "allowPosts"
        static let notchTap = "notchTap"
        static let tapSensitivity = "tapSensitivity"
        static let tapByDay = "tapByDay"
        static let tapFrom = "tapFrom"
        static let tapUntil = "tapUntil"
    }

    /// Call before anything reads a preference.
    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            Key.idleTimeout: 10.0,
            Key.animationSpeed: AnimationSpeed.normal.rawValue,
            Key.waveColour: WaveColour.album.rawValue,
            Key.customWaveColour: "#FFFFFF",
            Key.showLyrics: true,
            Key.hotKey: HotKeyChoice.shiftCommandSpace.rawValue,
            Key.showSongPeek: true,
            Key.showCalendar: true,
            Key.showChargingPeek: true,
            Key.showHeadphonesPeek: true,
            Key.meetingReminder: true,
            Key.pomodoroWork: 25,
            Key.pomodoroRest: 5,
            Key.pomodoroLongRest: 15,
            Key.pomodoroRounds: 4,
            Key.pageSwipe: PageSwipe.withFingers.rawValue,
            // Off until asked for: it reads another app's files and runs it.
            Key.showClaude: false,
            Key.showVibe: false,
            Key.checkForUpdates: true,
            Key.language: AppLanguage.system.rawValue,
            Key.skipDeclined: true,
            Key.openMode: OpenMode.nook.rawValue,
            // Off until asked for, each for its own reason: the first two
            // read a folder macOS asks about, Focus is asked about too,
            // GitHub needs a repository named, and a clipboard history is
            // not something to start keeping unasked.
            Key.showDownloadPeek: false,
            Key.showScreenshotPeek: false,
            Key.showFocusPeek: false,
            Key.showGitHub: false,
            Key.gitHubRepos: "",
            Key.showClipboard: false,
            Key.timerStopsMusic: false,
            Key.showLimitWarnings: true,
            Key.allowPosts: true,
            Key.notchTap: false,
            Key.tapSensitivity: TapSensitivity.gentle.rawValue,
            Key.tapByDay: true,
            Key.tapFrom: 6 * 60,
            Key.tapUntil: 19 * 60,
            Key.quickApps: QuickApps.defaultPaths().joined(separator: "\n"),
        ])
    }

    static var pageSwipe: PageSwipe {
        PageSwipe(rawValue: UserDefaults.standard.string(forKey: Key.pageSwipe) ?? "") ?? .withFingers
    }

    /// Seconds after a pause before the pill goes idle.
    static var idleTimeout: TimeInterval {
        let value = UserDefaults.standard.double(forKey: Key.idleTimeout)
        return value > 0 ? value : 10
    }

    /// Whether to look for a new version on GitHub once a day.
    static var checkForUpdates: Bool { UserDefaults.standard.bool(forKey: Key.checkForUpdates) }

    /// Calendars switched off in Settings, by identifier. Kept as the ones
    /// *off*, so a calendar added later counts without anyone having to
    /// notice it and switch it on.
    static var calendarsOff: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: Key.calendarsOff) ?? []) }
        set { UserDefaults.standard.set(newValue.sorted(), forKey: Key.calendarsOff) }
    }

    /// Events you said no to stay out of the panel and get no reminder.
    static var skipDeclined: Bool { UserDefaults.standard.bool(forKey: Key.skipDeclined) }

    static var language: AppLanguage {
        AppLanguage(rawValue: UserDefaults.standard.string(forKey: Key.language) ?? "") ?? .system
    }

    static var showLyrics: Bool { UserDefaults.standard.bool(forKey: Key.showLyrics) }

    static var showSongPeek: Bool { UserDefaults.standard.bool(forKey: Key.showSongPeek) }

    static var showCalendar: Bool { UserDefaults.standard.bool(forKey: Key.showCalendar) }

    static var showChargingPeek: Bool { UserDefaults.standard.bool(forKey: Key.showChargingPeek) }

    static var showHeadphonesPeek: Bool { UserDefaults.standard.bool(forKey: Key.showHeadphonesPeek) }

    static var meetingReminder: Bool { UserDefaults.standard.bool(forKey: Key.meetingReminder) }

    /// Claude Code's ring and messages in the notch — see `ClaudeMonitor`.
    static var showClaude: Bool { UserDefaults.standard.bool(forKey: Key.showClaude) }

    /// Mistral Vibe's ring and messages in the notch — see `VibeMonitor`.
    static var showVibe: Bool { UserDefaults.standard.bool(forKey: Key.showVibe) }

    /// A finished download, and a screenshot, drop out of the notch — see `FileWatcher`.
    static var showDownloadPeek: Bool { UserDefaults.standard.bool(forKey: Key.showDownloadPeek) }
    static var showScreenshotPeek: Bool { UserDefaults.standard.bool(forKey: Key.showScreenshotPeek) }

    /// A Focus going on or off gets a word in the notch — see `FocusWatcher`.
    static var showFocusPeek: Bool { UserDefaults.standard.bool(forKey: Key.showFocusPeek) }

    /// Pushes, failed checks and releases of the repositories named — see `GitHubWatcher`.
    static var showGitHub: Bool { UserDefaults.standard.bool(forKey: Key.showGitHub) }
    static var gitHubRepos: String { UserDefaults.standard.string(forKey: Key.gitHubRepos) ?? "" }

    /// The clipboard's page in the open panel — see `ClipboardStore`.
    static var showClipboard: Bool { UserDefaults.standard.bool(forKey: Key.showClipboard) }

    /// Claude Code's and Vibe's limits say when they pass 80 and 90 %, and
    /// when they are back — see `LimitWatch`.
    static var showLimitWarnings: Bool { UserDefaults.standard.bool(forKey: Key.showLimitWarnings) }

    /// Scripts may show messages through `resonata://` links — see `PostedMessage`.
    static var allowPosts: Bool { UserDefaults.standard.bool(forKey: Key.allowPosts) }

    /// The timer running out fades the music and pauses it — see `MusicSleep`.
    static var timerStopsMusic: Bool { UserDefaults.standard.bool(forKey: Key.timerStopsMusic) }

    /// A tap beside the camera opens and closes the panel — see `NotchTap`.
    static var notchTap: Bool { UserDefaults.standard.bool(forKey: Key.notchTap) }

    static var tapSensitivity: TapSensitivity {
        TapSensitivity(rawValue: UserDefaults.standard.string(forKey: Key.tapSensitivity) ?? "") ?? .gentle
    }

    /// When the tap listens; nil is all day. In minutes after midnight —
    /// Settings offers whole hours. See `TapHours`.
    static var tapHours: TapHours? {
        let d = UserDefaults.standard
        guard d.bool(forKey: Key.tapByDay) else { return nil }
        return TapHours(from: d.integer(forKey: Key.tapFrom), until: d.integer(forKey: Key.tapUntil))
    }

    /// The Pomodoro lengths the user has set — see `PomodoroPlan`.
    static var pomodoroPlan: PomodoroPlan {
        let d = UserDefaults.standard
        return PomodoroPlan(work: d.integer(forKey: Key.pomodoroWork),
                            rest: d.integer(forKey: Key.pomodoroRest),
                            longRest: d.integer(forKey: Key.pomodoroLongRest),
                            rounds: d.integer(forKey: Key.pomodoroRounds)).clamped
    }

    static var openMode: OpenMode {
        OpenMode(rawValue: UserDefaults.standard.string(forKey: Key.openMode) ?? "") ?? .click
    }

    static var animationSpeed: AnimationSpeed {
        AnimationSpeed(rawValue: UserDefaults.standard.string(forKey: Key.animationSpeed) ?? "")
            ?? .normal
    }

    static var hotKey: HotKeyChoice {
        HotKeyChoice(rawValue: UserDefaults.standard.string(forKey: Key.hotKey) ?? "") ?? .off
    }

    static let idleChoices: [TimeInterval] = [5, 10, 20, 30, 60]
}

/// Two fingers sideways on the open panel.
enum PageSwipe: String, CaseIterable, Identifiable {
    /// The way the fingers go along the strip: right to the next page.
    case withFingers
    /// The other way round, as on a phone: left to the next page.
    case reversed
    case off

    var id: String { rawValue }

    var title: String {
        switch self {
        case .withFingers: L.t("Right = next", "Doprava = další")
        case .reversed: L.t("Left = next (like a phone)", "Doleva = další (jako telefon)")
        case .off: L.t("Off", "Vypnuto")
        }
    }
}

/// How the closed notch opens. A click always works.
/// - hover: the boring.notch way — rest the pointer on it to open, leave
///   to close.
/// - nook: the NotchNook way — hovering only previews the song; swipes on
///   the notch open, close and skip.
enum OpenMode: String, CaseIterable, Identifiable {
    case click, hover, nook

    var id: String { rawValue }

    var title: String {
        switch self {
        case .click: L.t("Click", "Kliknutím")
        case .hover: L.t("Hover (like boring.notch)", "Najetím myší (jako boring.notch)")
        case .nook: L.t("Click and gestures (like NotchNook)", "Kliknutím a gesty (jako NotchNook)")
        }
    }
}

enum AnimationSpeed: String, CaseIterable, Identifiable {
    case fast, normal, slow

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fast: L.t("Fast", "Rychlé")
        case .normal: L.t("Normal", "Normální")
        case .slow: L.t("Slow", "Pomalé")
        }
    }

    /// The spring for everything that changes size.
    var spring: Animation {
        switch self {
        case .fast: .spring(response: 0.25, dampingFraction: 0.86)
        // boring.notch's spring: quicker than ours was, with a hint of
        // overshoot, so the panel lands rather than just stops.
        case .normal: .spring(response: 0.38, dampingFraction: 0.8)
        case .slow: .spring(response: 0.7, dampingFraction: 0.8)
        }
    }

    /// The spring for the panel opening: `spring`, already moving.
    ///
    /// A spring starts from rest — 3% of the way after one frame, 11% after
    /// two — and the panel's content takes a few hundredths of a second to
    /// build before the first frame at all. Together that was a click, a
    /// pause, and then the panel: the open felt stuck. The same spring with
    /// a push behind it is 11% out on its first frame and lands exactly as
    /// before, overshoot included.
    var openSpring: Animation {
        func pushed(response: Double, damping: Double, velocity: Double) -> Animation {
            let stiffness = pow(2 * Double.pi / response, 2)
            return .interpolatingSpring(mass: 1, stiffness: stiffness,
                                        damping: 2 * damping * stiffness.squareRoot(),
                                        initialVelocity: velocity)
        }
        let spring: Animation = switch self {
        case .fast: pushed(response: 0.25, damping: 0.86, velocity: 8)
        case .normal: pushed(response: 0.38, damping: 0.8, velocity: 6)
        case .slow: pushed(response: 0.7, damping: 0.8, velocity: 3)
        }
        return Animation(StartsOnFirstFrame(base: spring))
    }

    /// The spring for the open panel going back into the notch: no bounce.
    ///
    /// The opening spring's little overshoot, played backwards, is the pill
    /// dipping *under* its own size before settling — measured at 1.9 pt
    /// short and 3.8 pt narrow, a third of a second in. The pill is the
    /// hardware cutout's height, so for those frames the real notch stuck
    /// out below it. Critically damped, it arrives and stops; a touch
    /// quicker than the opening, because leaving shouldn't be watched.
    var closeSpring: Animation {
        switch self {
        case .fast: .spring(response: 0.22, dampingFraction: 1)
        case .normal: .spring(response: 0.32, dampingFraction: 1)
        case .slow: .spring(response: 0.6, dampingFraction: 1)
        }
    }

    /// How long that spring takes to land, near enough. The window is cut
    /// down to the new shape only after this (`NotchPanelController.apply`),
    /// and whatever waits for a slide to finish waits this long. It was one
    /// fixed 0.55 s, right for the first two; the slow spring was still a few
    /// points out by then, and the window clipped them off.
    var settleTime: TimeInterval {
        switch self {
        case .fast, .normal: 0.55
        case .slow: 1.0
        }
    }

    /// The fade for content swapping in place.
    var fade: Animation {
        switch self {
        case .fast: .easeInOut(duration: 0.2)
        case .normal: .easeInOut(duration: 0.4)
        case .slow: .easeInOut(duration: 0.65)
        }
    }
}

/// An animation whose clock starts at the first frame it draws.
///
/// SwiftUI times an animation from the state change, not from its first
/// frame. Building the open panel takes 25 to 55 ms of the main thread, and
/// when nothing else is animating that costs nothing: the clock only starts
/// with the display link. But opened by hover, the pill's swell is still in
/// flight, the clock is already running, and the build comes off the spring
/// — measured with the pointer really on the notch, the first frame of the
/// open was 33% of the way out, and 51% on a cold start, against 11% from a
/// click. The pill swelled and then lurched: "opening twice, and jerkily".
///
/// So whatever the first frame's time is, it is treated as one frame in,
/// and the rest follow from there: the same curve, begun when it is seen.
struct StartsOnFirstFrame: CustomAnimation {
    let base: Animation

    /// Where an animation's first frame falls when nothing held it up.
    static let frame: TimeInterval = 1.0 / 60

    /// How much of the clock to drop, given the time of the first frame.
    static func lateness(firstFrameAt time: TimeInterval) -> TimeInterval {
        max(0, time - frame)
    }

    private struct Late<V: VectorArithmetic>: AnimationStateKey {
        static var defaultValue: TimeInterval? { nil }
    }

    func animate<V: VectorArithmetic>(value: V, time: TimeInterval,
                                      context: inout AnimationContext<V>) -> V? {
        if context.state[Late<V>.self] == nil, time > 0 {
            context.state[Late<V>.self] = Self.lateness(firstFrameAt: time)
        }
        let late = context.state[Late<V>.self] ?? 0
        return base.animate(value: value, time: max(0, time - late), context: &context)
    }

    func velocity<V: VectorArithmetic>(value: V, time: TimeInterval,
                                       context: AnimationContext<V>) -> V? {
        let late = context.state[Late<V>.self] ?? 0
        return base.velocity(value: value, time: max(0, time - late), context: context)
    }
}

/// What colour the wave in the open panel is.
enum WaveColour: String, CaseIterable, Identifiable {
    case album, white, custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .album: L.t("From the album cover", "Podle obalu alba")
        case .white: L.t("White", "Bílá")
        case .custom: L.t("Custom", "Vlastní")
        }
    }
}

extension Color {
    /// `#RRGGBB`; nil for anything else.
    init?(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        self.init(.sRGB,
                  red: Double((value >> 16) & 0xFF) / 255,
                  green: Double((value >> 8) & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255,
                  opacity: 1)
    }

    /// `#RRGGBB` in sRGB.
    var hex: String {
        let color = NSColor(self).usingColorSpace(.sRGB) ?? .white
        func byte(_ component: CGFloat) -> Int { Int((min(max(component, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X",
                      byte(color.redComponent), byte(color.greenComponent), byte(color.blueComponent))
    }
}
