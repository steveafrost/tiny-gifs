import Foundation

/// Pure decision logic kept separate from UIKit so the privacy boundary is testable.
enum KeyboardReactionAction: Equatable {
    case copyLocalGIF(Reaction)
    case explainFullAccess

    static func selecting(_ reaction: Reaction, hasFullAccess: Bool) -> KeyboardReactionAction {
        hasFullAccess ? .copyLocalGIF(reaction) : .explainFullAccess
    }
}

/// Monotonic tokens prevent a slower prior KLIPY search from replacing newer results.
struct KeyboardSearchGeneration {
    private(set) var current: UInt = 0

    mutating func begin() -> UInt {
        current &+= 1
        return current
    }

    func isCurrent(_ search: UInt) -> Bool {
        search == current
    }
}

/// Monotonic tokens prevent an older GIF copy from replacing the pasteboard
/// after the user has tapped a newer GIF.
struct KeyboardCopyGeneration {
    private(set) var current: UInt = 0

    mutating func begin() -> UInt {
        current &+= 1
        return current
    }

    func isCurrent(_ copy: UInt) -> Bool {
        copy == current
    }
}

/// Every submitted query, including an empty one, invalidates older searches.
struct KeyboardSearchSession {
    private var generation = KeyboardSearchGeneration()
    private var running: UInt?

    mutating func submit(_ query: String) -> UInt? {
        let token = generation.begin()
        running = query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : token
        return running
    }

    func isCurrent(_ search: UInt) -> Bool {
        running == search && generation.isCurrent(search)
    }
}

enum KeyboardLayer: Equatable {
    case letters
    case numbers
    case symbols

    var next: KeyboardLayer {
        switch self {
        case .letters: return .numbers
        case .numbers: return .symbols
        case .symbols: return .letters
        }
    }

    var switchKeyTitle: String {
        switch self {
        case .letters: return "123"
        case .numbers: return "#+="
        case .symbols: return "ABC"
        }
    }

    var showsShift: Bool { self == .letters }
}

enum KeyboardStatus {
    static let typingLocal = "Typing stays local"
    static let ready = "Search KLIPY or tap a starter"
    static let fullAccessPrompt = "Turn on Full Access. Typing stays local."
    static let localUnavailable = "Local GIF unavailable"
    static let searchNotConfigured = "GIF search is not available yet."
    static let searchNeedsQuery = "Type a search and tap Search"
    static let searching = "Searching KLIPY…"
    static let unavailable = "KLIPY is unavailable. Try again."
    static let noResults = "No GIFs found — try again"
    static let results = "Powered By KLIPY — tap to copy"
    static let sharingUnavailable = "GIF sharing is not available yet"
    static let preparing = "Preparing GIF…"
    static let copyFailed = "Couldn’t copy that GIF"
    static let copied = "Copied — paste in the conversation ✓"

    /// Every visible keyboard status, for compact-height text-fit regression checks.
    static let all: [String] = [
        typingLocal, ready, fullAccessPrompt, localUnavailable, searchNotConfigured,
        searchNeedsQuery, searching, unavailable, noResults, results,
        sharingUnavailable, preparing, copyFailed, copied
    ]
}

/// The keyboard is rendered in the system keyboard's limited height. Keep the
/// character data here so the three layers stay testable without UIKit.
enum KeyboardLayout {
    static let letters: [[String]] = [
        ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"],
        ["a", "s", "d", "f", "g", "h", "j", "k", "l"],
        ["z", "x", "c", "v", "b", "n", "m"]
    ]

    static let numbers: [[String]] = [
        ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
        ["-", "/", ":", ";", "(", ")", "$", "&", "@", "\""],
        [".", ",", "?", "!", "'", "#", "%", "*", "+", "="]
    ]

    static let symbols: [[String]] = [
        ["[", "]", "{", "}", "#", "%", "^", "*", "+", "="],
        ["_", "\\", "|", "~", "<", ">", "€", "£", "¥", "•"],
        [".", ",", "?", "!", "'", "\"", "-", ":", ";", "/"]
    ]

    static func rows(for layer: KeyboardLayer) -> [[String]] {
        switch layer {
        case .letters: return letters
        case .numbers: return numbers
        case .symbols: return symbols
        }
    }

    static func character(for key: String, layer: KeyboardLayer, shifted: Bool) -> String {
        guard layer == .letters, shifted else { return key }
        return key.uppercased()
    }
}
