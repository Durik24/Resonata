import Foundation

/// Which limit a warning is about.
enum LimitTool: Equatable, Sendable {
    /// Claude Code's five-hour session window.
    case claudeSession
    /// Claude Code's week.
    case claudeWeek
    /// Mistral Vibe's month.
    case vibe
}

/// Says when a limit is running out, and when it is back.
///
/// Fed every reading of Claude Code's session and week and of Vibe's month.
/// Crossing 80 % says so once, crossing 90 % once more; a reading that jumps
/// past both says only 90. A limit that has warned and then drops right back
/// — its window rolled over — says it is back. The first reading after
/// starting only sets where things are: launching Resonata at 85 % doesn't
/// tell you what you already knew the last time.
struct LimitWatch {
    /// The levels that are said, lowest first.
    static let levels = [80, 90]

    private var last: [LimitTool: Int] = [:]
    /// The highest level said for each limit in its current window.
    private var warned: [LimitTool: Int] = [:]

    /// The message a new reading calls for, if any.
    mutating func update(_ tool: LimitTool, percent: Int?, resets: Date?) -> NotchActivity? {
        guard let percent else { return nil }
        defer { last[tool] = percent }
        guard let before = last[tool] else {
            // Starting up: what is already past counts as said.
            warned[tool] = Self.levels.last { percent >= $0 }
            return nil
        }
        // Back: a big drop, or nearly empty again, after a warning.
        if percent < before - 20 || (percent < 10 && before >= 50) {
            let hadWarned = warned[tool] != nil
            warned[tool] = nil
            return hadWarned ? .limitReset(tool: tool, percent: percent) : nil
        }
        guard let level = Self.levels.last(where: { percent >= $0 }), level > (warned[tool] ?? 0) else {
            return nil
        }
        warned[tool] = level
        return .limitWarning(tool: tool, percent: percent, resets: resets)
    }

    /// The limit is switched off: start over when it comes back.
    mutating func forget(_ tool: LimitTool) {
        last[tool] = nil
        warned[tool] = nil
    }
}
