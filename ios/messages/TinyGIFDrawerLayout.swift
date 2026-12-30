import Messages
import UIKit

enum TinyGIFDrawerLayout {
    static let presentationStyle: MSMessagesAppPresentationStyle = .expanded
    static let columnCount: CGFloat = 3
    static let lineSpacing: CGFloat = 10
    static let interitemSpacing: CGFloat = 8
    static let sectionInsets = UIEdgeInsets(top: 4, left: 10, bottom: 10, right: 10)

    static func itemSize(containerWidth: CGFloat) -> CGSize {
        let totalInteritemSpacing = interitemSpacing * (columnCount - 1)
        let availableWidth = containerWidth
            - sectionInsets.left
            - sectionInsets.right
            - totalInteritemSpacing
        let width = floor(availableWidth / columnCount)
        return CGSize(width: max(80, width), height: max(72, width * 0.78))
    }

    static func shouldDismissToKeyboardAfterSend(succeeded: Bool) -> Bool {
        succeeded
    }

    /// The Messages extension can stage the GIF in the compose field, where the
    /// user must tap Send. Copy must never promise that one tap sends it.
    static let readyStatusMessage = "Tap a GIF, then tap Send"

    /// Apple's send completion only accepts the sticker for the compose field;
    /// automatic delivery is not guaranteed, so copy must not claim "sent".
    static let addedStatusMessage = "GIF added. Tap Send"

}

enum TinyGIFPickerAccessibility {
    static func sendLabel(forTitle title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = trimmed.isEmpty ? "KLIPY GIF" : trimmed
        return base.lowercased().hasSuffix("gif") ? "Send \(base)" : "Send \(base) GIF"
    }
}

/// Provider pages are 1-based. Keeping the counter here prevents the first
/// request from asking for page 0, which the service clamps to page 1 and
/// repeats when the counter advances to 1.
struct TinyGIFPaging {
    private(set) var nextPage = 1

    mutating func reset() {
        nextPage = 1
    }

    /// Advance only after the page loads, so a failed page is retried.
    mutating func advance() {
        nextPage += 1
    }
}

struct TinyGIFRequestGeneration {
    private(set) var current: UInt = 0

    mutating func begin() -> UInt {
        current &+= 1
        return current
    }

    func isCurrent(_ request: UInt) -> Bool {
        request == current
    }
}

struct TinyGIFSendState {
    private(set) var isSending = false

    mutating func begin() -> Bool {
        guard !isSending else { return false }
        isSending = true
        return true
    }

    mutating func finish() {
        isSending = false
    }
}

/// Tracks whether a prepared GIF still belongs to the current send attempt.
struct TinyGIFSendContext {
    private(set) var generation: UInt = 0

    mutating func begin() -> UInt {
        generation &+= 1
        return generation
    }

    mutating func invalidate() {
        generation &+= 1
    }

    func isCurrent(_ token: UInt) -> Bool {
        token == generation
    }
}
