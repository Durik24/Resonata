import AppKit
import SwiftUI

/// A message a script, a build or a shortcut sends to the notch, through a
/// `resonata://` link:
///
///     open -g "resonata://show?title=Build%20done&detail=Resonata%201.0.20&symbol=hammer.fill&color=green"
///
/// or the `resonata-post` command in Tools/, which builds the link. It slides
/// out like Resonata's own messages; a click opens its `url`, if it has one.
///
/// - `title`: required, the first line.
/// - `detail`: the second line.
/// - `symbol`: an SF Symbol name; one macOS doesn't know becomes a bell.
/// - `color`: green, red, blue, orange, amber, violet, sky, coral, or #RRGGBB.
/// - `url`: a web page (http or https only) a click on the message opens.
/// - `seconds`: how long it stays out, 2–30; 6 when left out.
/// - `side`: `left` to slide out the other way, as messages from other
///   people do.
///
/// A web page can open a `resonata://` link too (the browser asks first), so
/// nothing in a message can do more than show text and open a web page —
/// and Settings can turn the links off altogether.
struct PostedMessage: Equatable, Sendable {
    var title: String
    var detail: String = ""
    var symbol: String = PostedMessage.defaultSymbol
    var color: PostColor = .blue
    var url: URL?
    var seconds: TimeInterval = 6
    var side: PeekSide = .right

    nonisolated static let defaultSymbol = "bell.fill"
    /// Longer is cut, with an ellipsis: the pill shows one line of each.
    nonisolated static let titleLimit = 80
    nonisolated static let detailLimit = 120

    /// The message a link asks for; nil when it isn't one (another scheme,
    /// another command, or no title).
    nonisolated static func parse(_ link: URL, knowsSymbol: (String) -> Bool = PostedMessage.systemKnows) -> PostedMessage? {
        guard link.scheme?.lowercased() == "resonata",
              let parts = URLComponents(url: link, resolvingAgainstBaseURL: false) else { return nil }
        // resonata://show?… and resonata:show?… both name the command.
        let command = (parts.host ?? parts.path).lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard command == "show" else { return nil }
        var values: [String: String] = [:]
        for item in parts.queryItems ?? [] where values[item.name.lowercased()] == nil {
            values[item.name.lowercased()] = item.value ?? ""
        }
        let title = clean(values["title"] ?? "", limit: titleLimit)
        guard !title.isEmpty else { return nil }
        var message = PostedMessage(title: title)
        message.detail = clean(values["detail"] ?? "", limit: detailLimit)
        if let symbol = values["symbol"]?.trimmingCharacters(in: .whitespaces), !symbol.isEmpty, knowsSymbol(symbol) {
            message.symbol = symbol
        }
        if let color = values["color"].flatMap(PostColor.init(text:)) { message.color = color }
        if let address = values["url"], let url = URL(string: address),
           ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host?.isEmpty == false {
            message.url = url
        }
        if let text = values["seconds"], let seconds = Double(text), seconds.isFinite {
            message.seconds = min(max(seconds, 2), 30)
        }
        if values["side"]?.lowercased() == "left" { message.side = .left }
        return message
    }

    nonisolated static func systemKnows(_ symbol: String) -> Bool {
        NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil
    }

    /// One line, no control characters, at most `limit` characters.
    nonisolated static func clean(_ text: String, limit: Int) -> String {
        let flat = text.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) ? " " : String($0) }.joined()
        let trimmed = flat.trimmingCharacters(in: .whitespaces)
        guard trimmed.count > limit else { return trimmed }
        return String(trimmed.prefix(limit - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }
}

/// A message's colour: one of Resonata's own, or any the script names.
enum PostColor: Equatable, Sendable {
    case green, red, blue, orange, amber, violet, sky, coral
    case custom(red: Double, green: Double, blue: Double)

    nonisolated init?(text: String) {
        let word = text.trimmingCharacters(in: .whitespaces).lowercased()
        switch word {
        case "green": self = .green
        case "red": self = .red
        case "blue": self = .blue
        case "orange": self = .orange
        case "amber", "yellow": self = .amber
        case "violet", "purple": self = .violet
        case "sky": self = .sky
        case "coral", "pink": self = .coral
        default:
            let hex = word.hasPrefix("#") ? String(word.dropFirst()) : word
            guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
            self = .custom(red: Double(value >> 16 & 0xFF) / 255,
                           green: Double(value >> 8 & 0xFF) / 255,
                           blue: Double(value & 0xFF) / 255)
        }
    }

    var color: Color {
        switch self {
        case .green: ActivityLook.green
        case .red: ActivityLook.red
        case .blue: ActivityLook.blue
        case .orange: ActivityLook.orange
        case .amber: ActivityLook.amber
        case .violet: ActivityLook.violet
        case .sky: ActivityLook.sky
        case .coral: ActivityLook.coral
        case .custom(let r, let g, let b): Color(red: r, green: g, blue: b)
        }
    }
}
