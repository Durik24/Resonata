import AppKit
import Combine
import IOKit
import IOKit.hid

/// A tap on the screen frame just left of the camera opens and closes the panel.
///
/// MacBook screens don't feel touch, so this reads sensors that sit there
/// anyway: the ambient light sensor beside the camera goes dark under the
/// finger, the accelerometer feels the small knock, and the gyroscope feels
/// the screen pushed back — a rock about the hinge that only a finger on the
/// screen gives, always the same way; the desk and the palm rest rock it
/// either way, with a hard knock down.
///
/// - In a lit room a shadow and a knock (or that twist) within a fifth of a
///   second count — a hand passing over the screen darkens the sensor without
///   a knock, and typing or a tap on the desk knocks without darkening it.
/// - In a dim room a hand takes most of what little light there is, so the
///   shadow needs the twist; any knock won't do.
/// - In the dark there is no shadow: two twists in a row are a tap.
///
/// Keys, clicks and scrolls just before don't count, and the lid angle
/// guards the rest: while the lid is moving, and for two seconds after,
/// nothing counts, since tilting the screen does it all. The hours in
/// `TapHours` can still rest it at night.
///
/// The sensors are read through IOKit's HID interface, the way macOS's own
/// sensor drivers publish them. That isn't a documented API for apps: a
/// future macOS can change the reports, and then the tap stops working —
/// the rest of Resonata doesn't depend on it.
@MainActor
final class NotchTap: ObservableObject {
    static let shared = NotchTap()

    /// `resting`: outside the hours it listens, until they come round again.
    /// `dark`: no shadow to see, so a double tap instead.
    enum State { case off, dark, ready, resting }
    /// Whether a tap would work right now — for the line in Settings.
    @Published private(set) var state = State.off

    var onTap: (() -> Void)?
    /// The finger stayed on after a tap — see `TapDetector.holdTime`.
    var onHold: (() -> Void)?
    /// A hold has begun — when the finger arrived — or ended, nil, whether
    /// it got to `holdTime` or the finger lifted first. For the ring that
    /// shows how long is left.
    var onHoldChange: ((Date?) -> Void)?
    /// How long a hold takes.
    var holdTime: Double { detector.holdTime }
    /// The hold last reported, in the detector's clock.
    private var reportedHold: Double?

    /// `RESONATA_DEBUG_TAP=1` logs every tap and every near miss.
    nonisolated static let debug = ProcessInfo.processInfo.environment["RESONATA_DEBUG_TAP"] == "1"

    private var detector = TapDetector()
    private var manager: IOHIDManager?
    private var lidDevice: IOHIDDevice?
    private var lidTimer: Timer?
    private var statusTimer: Timer?
    private var counts: [Int: Int] = [:]
    private var savedLightInterval: Int?
    private var buffers: [UnsafeMutablePointer<UInt8>] = []
    private var running = false
    private var enabled = false
    private var asleep = false
    /// Nil: all day.
    private var hours: TapHours?
    private var hoursTimer: Timer?
    private var observers: [NSObjectProtocol] = []

    private init() {
        // Nothing to do while the screen is off or the Mac is locked.
        let centre = NSWorkspace.shared.notificationCenter
        let pause: [NSNotification.Name] = [NSWorkspace.screensDidSleepNotification,
                                            NSWorkspace.willSleepNotification,
                                            NSWorkspace.sessionDidResignActiveNotification]
        let resume: [NSNotification.Name] = [NSWorkspace.screensDidWakeNotification,
                                             NSWorkspace.didWakeNotification,
                                             NSWorkspace.sessionDidBecomeActiveNotification]
        for name in pause {
            observers.append(centre.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { NotchTap.shared.asleep = true; NotchTap.shared.update() }
            })
        }
        // Quitting puts the light sensor's own rate back too.
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { if NotchTap.shared.running { NotchTap.shared.stop() } }
        })
        for name in resume {
            observers.append(centre.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { NotchTap.shared.asleep = false; NotchTap.shared.update() }
            })
        }
        // The clock set by hand, or a new time zone, moves the hours.
        for name in [Notification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { NotchTap.shared.update() }
            })
        }
    }

    func setEnabled(_ on: Bool, sensitivity: TapSensitivity = Preferences.tapSensitivity,
                    hours: TapHours? = Preferences.tapHours) {
        detector.sensitivity = sensitivity
        guard on != enabled || hours != self.hours else { return }
        enabled = on
        self.hours = hours
        update()
    }

    private func update() {
        hoursTimer?.invalidate(); hoursTimer = nil
        let now = Date()
        let inHours = hours?.isOn(at: now) ?? true
        let want = enabled && !asleep && inHours
        if want, !running { start() } else if !want, running { stop() }
        guard enabled, let hours else { return }
        if !inHours { state = .resting }
        // Wake at the next start or end. A timer doesn't count the time the
        // Mac sleeps, so waking up runs `update` again and sets a new one.
        if let next = hours.nextChange(after: now) {
            let timer = Timer(fire: next.addingTimeInterval(1), interval: 0, repeats: false) { _ in
                MainActor.assumeIsolated { NotchTap.shared.update() }
            }
            RunLoop.main.add(timer, forMode: .common)
            hoursTimer = timer
        }
        if Self.debug {
            NSLog("tap: hours \(hours.from / 60):\(String(format: "%02d", hours.from % 60))–\(hours.until / 60):\(String(format: "%02d", hours.until % 60)), \(inHours ? "listening" : "resting"), next change \(hours.nextChange(after: now).map { "\($0)" } ?? "never")")
        }
    }

    // MARK: Sensors

    private func start() {
        running = true
        state = .off
        detector.reset()
        wakeSensors()

        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatchingMultiple(manager, [
            [kIOHIDPrimaryUsagePageKey: 0xFF00, kIOHIDPrimaryUsageKey: 3, kIOHIDTransportKey: "SPU"],  // accel
            [kIOHIDPrimaryUsagePageKey: 0xFF00, kIOHIDPrimaryUsageKey: 4, kIOHIDTransportKey: "SPU"],  // light
            [kIOHIDPrimaryUsagePageKey: 0xFF00, kIOHIDPrimaryUsageKey: 9, kIOHIDTransportKey: "SPU"],  // gyro
            [kIOHIDPrimaryUsagePageKey: 0x20, kIOHIDPrimaryUsageKey: 0x8A],                           // lid
        ] as CFArray)
        IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        self.manager = manager

        let devices = (IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>) ?? []
        for device in devices {
            let page = IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsagePageKey as CFString) as? Int ?? 0
            let usage = IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsageKey as CFString) as? Int ?? 0
            if page == 0x20 { lidDevice = device; continue }
            let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 256)
            buffers.append(buffer)
            let context = UnsafeMutableRawPointer(bitPattern: usage)
            IOHIDDeviceRegisterInputReportCallback(device, buffer, 256, NotchTap.report, context)
            IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        }
        if Self.debug {
            NSLog("tap: started, \(devices.count) sensors\(lidDevice == nil ? ", no lid sensor" : "")")
        }

        // The lid angle has no stream of its own; ten looks a second is plenty.
        let timer = Timer(timeInterval: 0.1, repeats: true) { _ in
            MainActor.assumeIsolated { NotchTap.shared.readLid() }
        }
        RunLoop.main.add(timer, forMode: .common)
        lidTimer = timer
        if Self.debug {
            let status = Timer(timeInterval: 5, repeats: true) { _ in
                MainActor.assumeIsolated {
                    let tap = NotchTap.shared
                    NSLog("tap: status — \(tap.detector.statusLine), reports: light \(tap.counts[4, default: 0]), motion \(tap.counts[3, default: 0]), gyro \(tap.counts[9, default: 0])")
                    tap.counts = [:]
                }
            }
            RunLoop.main.add(status, forMode: .common)
            statusTimer = status
        }
    }

    private func stop() {
        running = false
        reportHold(nil, at: CACurrentMediaTime())
        state = .off
        lidTimer?.invalidate(); lidTimer = nil
        statusTimer?.invalidate(); statusTimer = nil
        if let manager {
            for device in (IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>) ?? [] {
                IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            }
            IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        manager = nil; lidDevice = nil
        restoreLightSensor()
        buffers.forEach { $0.deallocate() }
        buffers = []
        if Self.debug { NSLog("tap: stopped") }
    }

    /// The accelerometer only streams while asked to. The light sensor
    /// always answers, but in daylight macOS has it answer five times a
    /// second; asked, it answers ten (its fastest), which halves the wait for
    /// the shadow. Its own rate is put back when the tap stops.
    private func wakeSensors() {
        forEachSensorDriver { service, name in
            if name == "accel" || name == "gyro" {
                // The knock is tuned at a hundred readings a second (faster,
                // the accelerometer's own noise reaches 0.03 g). A twist is
                // over in a few hundredths: the gyroscope reads four hundred.
                IORegistryEntrySetCFProperty(service, "SensorPropertyReportingState" as CFString, 1 as NSNumber)
                IORegistryEntrySetCFProperty(service, "SensorPropertyPowerState" as CFString, 1 as NSNumber)
                IORegistryEntrySetCFProperty(service, "ReportInterval" as CFString,
                                             (name == "gyro" ? 2_500 : 10_000) as NSNumber)
            } else if name == "als" {
                let current = IORegistryEntryCreateCFProperty(service, "ReportInterval" as CFString,
                                                              kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int
                if let current, current > 0, savedLightInterval == nil { savedLightInterval = current }
                IORegistryEntrySetCFProperty(service, "ReportInterval" as CFString, 20_000 as NSNumber)
            }
        }
    }

    private func restoreLightSensor() {
        guard let saved = savedLightInterval else { return }
        savedLightInterval = nil
        forEachSensorDriver { service, name in
            if name == "als" {
                IORegistryEntrySetCFProperty(service, "ReportInterval" as CFString, saved as NSNumber)
            }
        }
    }

    private func forEachSensorDriver(_ body: (io_service_t, String?) -> Void) {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleSPUHIDDriver"),
                                           &iterator) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(iterator) }
        var service = IOIteratorNext(iterator)
        while service != 0 {
            let name = IORegistryEntryCreateCFProperty(service, "Product" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String
            body(service, name)
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
    }

    private static let report: IOHIDReportCallback = { context, _, _, _, _, bytes, length in
        let usage = Int(bitPattern: context)
        let raw = UnsafeRawPointer(bytes)
        func int32(_ offset: Int) -> Double { Double(raw.loadUnaligned(fromByteOffset: offset, as: Int32.self)) }
        let now = CACurrentMediaTime()
        MainActor.assumeIsolated {
            let tap = NotchTap.shared
            guard tap.running else { return }
            if NotchTap.debug { tap.counts[usage, default: 0] += 1 }
            switch usage {
            case 3 where length >= 18:
                // Three axes in 1/65536 g.
                tap.noteInput(at: now)
                tap.handle(tap.detector.accel(x: int32(6) / 65536, y: int32(10) / 65536,
                                              z: int32(14) / 65536, at: now), at: now)
            case 9 where length >= 18:
                // Three axes in 1/65536 °/s, laid out like the accelerometer's.
                tap.handle(tap.detector.gyro(x: int32(6) / 65536, y: int32(10) / 65536,
                                             z: int32(14) / 65536, at: now), at: now)
            case 4 where length >= 36:
                // Four colour channels; their sum is how much light there is.
                tap.handle(tap.detector.light(int32(20) + int32(24) + int32(28) + int32(32), at: now), at: now)
                tap.updateState()
            default: break
            }
        }
    }

    /// When a key, click or scroll last came, for the detector, which
    /// ignores taps while the hands are busy. Mouse movement doesn't count:
    /// one hand can steer while the other taps.
    private func noteInput(at now: Double) {
        let kinds: [CGEventType] = [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]
        let ago = kinds.map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min() ?? .infinity
        detector.lastInput = now - ago
    }

    /// Too dark below 15, light enough again from 25, so a room right at
    /// the edge doesn't flicker between the two.
    private func updateState() {
        guard let base = detector.baseline else { return }
        let next: State = base < 15 ? .dark : base >= 25 ? .ready : (state == .off ? .dark : state)
        if next != state { state = next }
    }

    private func readLid() {
        guard let lidDevice else { return }
        var buffer = [UInt8](repeating: 0, count: 16)
        var length = CFIndex(buffer.count)
        guard IOHIDDeviceGetReport(lidDevice, kIOHIDReportTypeFeature, 1, &buffer, &length) == kIOReturnSuccess,
              length >= 3 else { return }
        detector.lid(Double(UInt16(buffer[1]) | UInt16(buffer[2]) << 8), at: CACurrentMediaTime())
    }

    private func handle(_ verdict: TapDetector.Verdict, at time: Double) {
        if Self.debug { for miss in detector.takeMisses() { NSLog("tap: \(miss)") } }
        switch verdict {
        case .none: break
        case .tap:
            if Self.debug { NSLog("tap: TAP (\(detector.debugLine))") }
            onTap?()
        case .hold:
            if Self.debug { NSLog("tap: HOLD (\(detector.debugLine))") }
            onHold?()
        case .rejected(let reason):
            if Self.debug { NSLog("tap: ignored, \(reason) (\(detector.debugLine))") }
        }
        reportHold(detector.holdStart, at: time)
    }

    private func reportHold(_ start: Double?, at time: Double) {
        guard start != reportedHold else { return }
        reportedHold = start
        if Self.debug { NSLog("tap: hold \(start == nil ? "ended" : "began \(String(format: "%.2f", time - start!)) s ago")") }
        onHoldChange?(start.map { Date().addingTimeInterval($0 - time) })
    }
}

/// The part of the day the tap listens, in minutes after midnight on the
/// Mac's clock: from `from` until `until`. `from` after `until` runs over
/// midnight; the two the same is all day.
struct TapHours: Equatable {
    var from: Int
    var until: Int

    init(from: Int, until: Int) {
        self.from = ((from % 1440) + 1440) % 1440
        self.until = ((until % 1440) + 1440) % 1440
    }

    func isOn(at date: Date, calendar: Calendar = .current) -> Bool {
        guard from != until else { return true }
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        return from < until ? (minute >= from && minute < until) : (minute >= from || minute < until)
    }

    /// The next moment `isOn` changes after `date`; nil when it never does.
    /// On the night the clocks go forward an hour that doesn't exist becomes
    /// the next one that does.
    func nextChange(after date: Date, calendar: Calendar = .current) -> Date? {
        guard from != until else { return nil }
        let target = isOn(at: date, calendar: calendar) ? until : from
        return calendar.nextDate(after: date,
                                 matching: DateComponents(hour: target / 60, minute: target % 60, second: 0),
                                 matchingPolicy: .nextTime)
    }
}

/// How hard a tap has to be, chosen in Settings.
enum TapSensitivity: String, CaseIterable, Identifiable {
    case gentle, standard, firm
    var id: String { rawValue }

    var title: String {
        switch self {
        case .gentle: L.t("Gentle", "Jemné")
        case .standard: L.t("Standard", "Běžné")
        case .firm: L.t("Firm", "Pevné")
        }
    }

    /// The smallest twist of the gyroscope, in °/s, that counts as a finger
    /// pushing the screen back. At rest it wanders up to 0.7 °/s; taps
    /// beside the camera measured 2.4–5.5 °/s (MacBook Air M4).
    var twist: Double {
        switch self {
        case .gentle: 1.2
        case .standard: 1.8
        case .firm: 2.8
        }
    }

    /// The smallest knock, in g, that counts.
    var bump: Double {
        switch self {
        // Gentle taps measured 0.002–0.006 g; at rest the sensor wanders
        // up to 0.002 g.
        case .gentle: 0.003
        case .standard: 0.0045
        case .firm: 0.007
        }
    }
}

/// The decision, kept apart from the sensors so it can be tested with numbers.
///
/// Measured on a MacBook Air M4: a fingertip on the frame left of the camera
/// takes the light sensor to a tenth of the room or less and knocks
/// 0.006–0.3 g; a hand over the screen dims it by 25–65% with no knock; a tap
/// on the desk or typing knocks without the shadow. A firm tap also wobbles
/// the lid by a degree or two, so only a bigger change counts as the lid
/// moving. The light sensor answers five to ten times a second, depending on
/// how bright the room is, so one shadow spans several readings.
struct TapDetector {
    enum Verdict: Equatable { case none, tap, hold, rejected(String) }

    var sensitivity: TapSensitivity = .standard
    /// How much of the light the finger has to take away.
    var shadowDepth = 0.7
    /// The knock may come this long before or after the shadow, in seconds.
    var window = 0.3
    /// Below this the room is too dark to see a shadow.
    var minimumLight = 15.0
    /// The lid has moved when it turns this many degrees.
    var lidTurn = 4.0
    /// Nothing counts this long after the lid moves.
    var lidSettle = 2.0
    /// A tap can wait this long, so a hand that grabbed the lid to tilt it
    /// doesn't open the panel on the way. Off: waiting felt slow, and the lid
    /// guard after a tilt remains.
    var confirmDelay = 0.0
    /// Two taps closer than this are one.
    var debounce = 0.5
    /// A finger left on the sensor this long after its tap is a hold. Only
    /// a shadow that began with a real tap counts, so a hand resting near
    /// the camera never does.
    var holdTime = 1.5
    /// Below this the room is dim: a hand passing over the screen takes most
    /// of the light, so a shadow then needs the gyroscope's screen twist, not
    /// just any knock.
    var dimLight = 400.0
    /// A down knock this hard, in g, is the desk or the palm rest, not the
    /// screen: those measured 0.08–0.56 g down, a finger on the screen at
    /// most 0.03 g, and up.
    var deskKnock = 0.04
    /// In the dark: two screen twists this far apart, in seconds, are a tap.
    var doubleTapGap = 0.15...0.7
    /// Keys, clicks or scrolls this recent, in seconds, mean the hands are
    /// busy elsewhere: nothing counts.
    var inputQuiet = 0.3
    /// When a key, click or scroll last came, in the detector's clock. Set
    /// from outside, since reading it needs the window server.
    var lastInput = -Double.infinity

    private(set) var baseline: Double?
    private var gravity: (Double, Double, Double)?
    private var inShadow = false
    private var shadowStart = -Double.infinity
    private var shadowEnd = -Double.infinity
    private var shadowUsed = true
    private var lastBump = -Double.infinity
    private var lastTap = -Double.infinity
    /// When the shadow of the tap just made began; nil when there is none.
    private var holdFrom: Double?
    /// When the finger of a hold under way arrived; nil when none is.
    var holdStart: Double? { holdFrom }
    private var pendingAt: Double?
    private var lidAngle: Double?
    private var lidCandidate: Double?
    private var lidReference: Double?
    private var lidMovedAt = -Double.infinity
    private var lastLight = 0.0, lastJolt = 0.0
    private var dimSince: Double?
    // The gyroscope: its slow drift, the twist under way and what came of it.
    private var spin: (Double, Double, Double)?
    private var twistStart: Double?
    private var twistPeak = (0.0, 0.0, 0.0)
    private var twistEnd = -Double.infinity
    /// A screen twist waiting to see whether the desk knocked with it.
    private var pendingTwist: Double?
    private var lastDownKnock = -Double.infinity
    /// When the finger last pushed the screen back, as the gyroscope saw it.
    private var lastScreenTwist = -Double.infinity
    private var previousScreenTwist = -Double.infinity
    private var lastTwistPeak = 0.0
    private var doubleTapUsed = true
    // For the debug log: each shadow that didn't become a tap, how dark it
    // got and the biggest knock around it.
    private var recentJolts: [(Double, Double)] = []
    private var episodeDarkest = 1.0
    private var episodeEndedAt: Double?
    private(set) var misses: [String] = []
    mutating func takeMisses() -> [String] { defer { misses = [] }; return misses }

    mutating func reset() { self = TapDetector(sensitivity: sensitivity) }

    init(sensitivity: TapSensitivity = .standard) { self.sensitivity = sensitivity }

    var statusLine: String {
        let base = baseline ?? -1
        let dark = base < minimumLight ? " — TOO DARK, taps off" : ""
        return String(format: "room light %.0f%@, lid %.0f°", base, dark, lidAngle ?? -1)
    }

    var debugLine: String {
        String(format: "light %.0f of %.0f, knock %.4f g, twist %.2f °/s", lastLight, baseline ?? -1, lastJolt, lastTwistPeak)
    }

    mutating func light(_ level: Double, at time: Double) -> Verdict {
        lastLight = level
        guard let base = baseline else { baseline = level; return .none }
        let shadow = base > 0 ? 1 - level / base : 0
        if shadow >= shadowDepth, base >= minimumLight {
            if !inShadow {                       // the finger arrives
                inShadow = true
                shadowStart = time
                shadowUsed = false
                episodeDarkest = 1
            }
            shadowEnd = time
            episodeDarkest = min(episodeDarkest, level / base)
        } else if shadow < shadowDepth * 0.6 {
            if inShadow { episodeEndedAt = time }
            inShadow = false                     // and has gone
            holdFrom = nil
        }
        if level > base {
            baseline = base + (level - base) * 0.5          // brighter: catch up quickly
            dimSince = nil
        } else if shadow < 0.25 {
            baseline = base + (level - base) * 0.1          // follow the room, never the finger
            dimSince = nil
        } else if let since = dimSince {
            // Darker for this long is the room, not a finger: a lamp went off.
            // Unless a finger tapped and stayed: that's a hold.
            if time - since > 3, holdFrom == nil { baseline = level; dimSince = nil; inShadow = false }
        } else {
            dimSince = time
        }
        if let from = holdFrom, inShadow, time - from >= holdTime {
            holdFrom = nil
            return .hold
        }
        return decide(at: time)
    }

    mutating func accel(x: Double, y: Double, z: Double, at time: Double) -> Verdict {
        guard let g = gravity else { gravity = (x, y, z); return .none }
        let k = 0.05
        let next = (g.0 + (x - g.0) * k, g.1 + (y - g.1) * k, g.2 + (z - g.2) * k)
        gravity = next
        let dx = x - next.0, dy = y - next.1, dz = z - next.2
        let jolt = (dx * dx + dy * dy + dz * dz).squareRoot()
        lastJolt = jolt
        if jolt >= sensitivity.bump { lastBump = time }
        if dz <= -deskKnock { lastDownKnock = time }
        settleTwist(at: time)
        recentJolts.append((time, jolt))
        if recentJolts.count > 150 { recentJolts.removeFirst(recentJolts.count - 150) }
        if let ended = episodeEndedAt, time - ended > window {
            episodeEndedAt = nil
            if !shadowUsed {
                shadowUsed = true
                let knock = recentJolts.filter { $0.0 >= shadowStart - window && $0.0 <= shadowEnd + window }
                    .map(\.1).max() ?? 0
                misses.append(String(format: "missed a shadow: darkest %.0f%% of the room, biggest knock %.4f g (needs %.3f)",
                                     episodeDarkest * 100, knock, sensitivity.bump))
            }
        }
        return decide(at: time)
    }

    /// The gyroscope, in °/s. A finger beside the camera pushes the screen
    /// back: the Mac rocks about the hinge, always the same way (−x), with
    /// little turn about the other axes. A tap on the desk or the palm rest
    /// rocks it too, but either way and with a hard knock down, which
    /// `settleTwist` looks for.
    mutating func gyro(x: Double, y: Double, z: Double, at time: Double) -> Verdict {
        guard let s = spin else { spin = (x, y, z); return .none }
        let k = 0.01
        let next = (s.0 + (x - s.0) * k, s.1 + (y - s.1) * k, s.2 + (z - s.2) * k)
        spin = next
        let d = (x - next.0, y - next.1, z - next.2)
        let size = (d.0 * d.0 + d.1 * d.1 + d.2 * d.2).squareRoot()
        if let start = twistStart {
            let peak = twistPeak
            if size > (peak.0 * peak.0 + peak.1 * peak.1 + peak.2 * peak.2).squareRoot() { twistPeak = d }
            if time - start >= 0.06 {                // the twist is over: whose was it?
                twistStart = nil
                twistEnd = time
                let p = twistPeak, across = abs(p.0)
                lastTwistPeak = (p.0 * p.0 + p.1 * p.1 + p.2 * p.2).squareRoot()
                if p.0 < 0, abs(p.1) <= across * 0.5, abs(p.2) <= across * 0.5 {
                    pendingTwist = start
                } else {
                    misses.append(String(format: "a twist, not the screen's: %+.2f %+.2f %+.2f °/s", p.0, p.1, p.2))
                }
            }
        } else if size >= sensitivity.twist, time - twistEnd > 0.15 {
            twistStart = time
            twistPeak = d
        }
        settleTwist(at: time)
        return decide(at: time)
    }

    /// A screen twist counts once it is clear the desk didn't knock with it.
    private mutating func settleTwist(at time: Double) {
        guard let twist = pendingTwist, time - twist >= 0.12 else { return }
        pendingTwist = nil
        if abs(lastDownKnock - twist) <= 0.15 {
            misses.append("a twist with a knock down: the desk or the palm rest")
            return
        }
        previousScreenTwist = lastScreenTwist
        lastScreenTwist = twist
        doubleTapUsed = false
    }

    mutating func lid(_ angle: Double, at time: Double) {
        // One reading on its own can be nonsense (a jump of 100°); two in a
        // row that agree are the lid. A quick tilt turns it 2–6° a reading.
        defer { lidCandidate = angle }
        guard let candidate = lidCandidate, abs(angle - candidate) <= 10 else { return }
        lidAngle = angle
        guard let reference = lidReference else { lidReference = angle; return }
        if abs(angle - reference) >= lidTurn {
            lidMovedAt = time
            lidReference = angle
        }
    }

    private mutating func decide(at time: Double) -> Verdict {
        // A tap found a moment ago: let it through unless the lid started moving.
        if let pending = pendingAt, time - pending >= confirmDelay {
            pendingAt = nil
            if lidMovedAt >= pending - 0.15 { return .rejected("the lid started moving") }
            lastTap = pending
            // The hold counts from the tap, not from the shadow: a finger
            // can rest on the sensor a second before it knocks, and then
            // the hold went off a moment after the tap, before its ring
            // could be seen.
            if inShadow { holdFrom = pending }
            return .tap
        }
        guard pendingAt == nil else { return .none }
        // In the dark there is no shadow: two screen twists in a row instead,
        // so a single bump never opens the panel unseen.
        if isDark, !doubleTapUsed, doubleTapGap.contains(lastScreenTwist - previousScreenTwist) {
            doubleTapUsed = true
            if let reason = rejection(at: time) { return .rejected(reason) }
            pendingAt = time
            return .none
        }
        func near(_ t: Double) -> Bool { t >= shadowStart - window && t <= shadowEnd + window }
        // In a dim room a hand over the screen darkens it like a finger, and
        // typing knocks: only the screen's own twist will do then.
        let dim = (baseline ?? 0) < dimLight
        guard !shadowUsed, near(lastScreenTwist) || (!dim && near(lastBump)) else { return .none }
        shadowUsed = true
        if let reason = rejection(at: time) { return .rejected(reason) }
        pendingAt = time
        return .none
    }

    /// Too dark for a shadow; nil light means no light sensor at all.
    var isDark: Bool { (baseline ?? 0) < minimumLight }

    private func rejection(at time: Double) -> String? {
        if time - lidMovedAt < lidSettle { return "the lid moved" }
        if let angle = lidAngle, angle < 30 { return "the lid is nearly closed" }
        if time - lastTap < debounce { return "too soon after the last tap" }
        if time - lastInput < inputQuiet { return "typing or clicking" }
        return nil
    }
}
