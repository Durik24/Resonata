import SwiftUI

/// A finger held on the notch: a ring in Claude's colour that fills until
/// Claude Code opens, so you can tell how long is left — and that it's
/// coming at all. In the open panel it hangs under the cutout with a word
/// beside it; closed, it stands in the pill's cover slot.
struct HoldRing: View {
    /// When the finger arrived.
    let start: Date
    /// How long the whole hold takes — `TapDetector.holdTime`.
    let duration: Double
    var lineWidth: CGFloat = 2.4

    /// It shows only once the finger has stayed this long, so an ordinary
    /// tap — gone in a fifth of a second — never flashes it.
    static let delay = 0.35

    /// How far along the hold is at `now`, 0 to 1.
    nonisolated static func progress(start: Date, duration: Double, now: Date) -> Double {
        guard duration > 0 else { return 1 }
        return min(max(now.timeIntervalSince(start) / duration, 0), 1)
    }

    var body: some View {
        TimelineView(.animation) { context in
            let progress = Self.progress(start: start, duration: duration, now: context.date)
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.16), lineWidth: lineWidth)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(ClaudeUsagePage.orange,
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: "apple.terminal")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(ClaudeUsagePage.orange)
            }
        }
        .accessibilityLabel(L.t("Keep holding to open Claude Code", "Drž dál a otevře se Claude Code"))
    }
}

/// The open panel's version: the ring and what it's for, in a black
/// capsule just under the cutout.
struct HoldHint: View {
    let start: Date
    let duration: Double

    var body: some View {
        HStack(spacing: 7) {
            HoldRing(start: start, duration: duration)
                .frame(width: 18, height: 18)
            Text(L.t("Keep holding for Claude Code", "Drž dál — otevře se Claude Code"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.leading, 6)
        .padding(.trailing, 11)
        .padding(.vertical, 5)
        .background(Capsule().fill(NotchView.panelBlack))
        .overlay(Capsule().strokeBorder(ClaudeUsagePage.orange.opacity(0.45), lineWidth: 1))
    }
}
