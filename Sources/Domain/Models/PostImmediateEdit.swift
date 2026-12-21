import Foundation

// MARK: - Immediate Edit Window

/// Bluesky's in-place post edit: one edit within five minutes of posting,
/// limited to text, facets, languages and image alt text (the `createdAt`,
/// reply, embed blobs and other record fields must stay byte-identical).
extension RichPost {
    /// How long the AppView keeps the edit window open after indexing a post.
    static let immediateEditWindow: TimeInterval = 5 * 60

    /// Whether the AppView has already accepted an edit for this post.
    var isEdited: Bool {
        editedAt != nil
    }

    /// The instant the immediate-edit window closes. Measured from `indexedAt`
    /// (the AppView's clock, which is what it enforces the window against),
    /// falling back to the record's `createdAt` when `indexedAt` is absent.
    var immediateEditDeadline: Date? {
        (parseDate(indexedAt) ?? parseDate(record?.createdAt))
            .map { $0.addingTimeInterval(Self.immediateEditWindow) }
    }

    /// Whole seconds left in the edit window (0 when expired or unknown).
    func immediateEditSecondsRemaining(at now: Date = .now) -> Int {
        guard let deadline = immediateEditDeadline else { return 0 }
        return max(0, Int(ceil(deadline.timeIntervalSince(now))))
    }

    /// Formats a remaining-seconds count as `m:ss`, rounding up so the timer
    /// only shows `0:00` once the window has actually closed.
    static func formatImmediateEditRemaining(_ seconds: Int) -> String {
        let clamped = max(0, seconds)
        return String(format: "%d:%02d", clamped / 60, clamped % 60)
    }
}

// MARK: - Edit Errors

/// Failures specific to editing an existing post record in place.
enum PostEditError: Error {
    /// Outside the five-minute AppView edit window.
    case windowExpired
    /// The AppView already accepted one edit for this post.
    case editLimitReached
    /// The record changed on the PDS between opening and saving the editor.
    case changedElsewhere
    /// The PDS stored the edit but the AppView did not accept it.
    case notConfirmed
}

// MARK: - Beta Gate

extension RichPost {
    /// Whether the current post can offer "Immediate edit": the beta flag is on,
    /// the post belongs to the active account, it has not been edited yet, and
    /// the five-minute window is still open.
    func canImmediateEdit(isOwnPost: Bool, betaEnabled: Bool, at now: Date = .now) -> Bool {
        betaEnabled && isOwnPost && !isEdited && immediateEditSecondsRemaining(at: now) > 0
    }
}

/// State of the "Immediate edit" gear-menu entry for one post row.
struct ImmediateEditMenuState {
    /// Action for an enabled entry; `nil` while the window is expired or the
    /// entry is hidden.
    var onOpen: (() -> Void)?
    /// Remaining edit-window time, e.g. `"4:32"`; `nil` when expired or hidden.
    var remaining: String?
    /// `true` when the post is eligible but the five-minute window has closed.
    /// The entry is then rendered disabled so the feature stays discoverable
    /// and the reason it cannot be used is visible.
    var isExpired: Bool
    /// Moment the edit window closes; drives the live run-down in the menu.
    var deadline: Date?

    /// Whether the row shows the entry at all.
    var isVisible: Bool {
        onOpen != nil || isExpired
    }
}

/// Builds the "Immediate edit" gear-menu state (action, countdown label, or
/// disabled/expired state) for a post row. Hidden entirely when the beta flag
/// is off, the post is not the active account's, or it was already edited.
@MainActor
func makeImmediateEditMenuState(
    post: RichPost,
    isOwnPost: Bool,
    betaEnabled: Bool,
    onOpen: @escaping () -> Void
) -> ImmediateEditMenuState {
    guard betaEnabled, isOwnPost, !post.isEdited, let deadline = post.immediateEditDeadline else {
        return ImmediateEditMenuState(onOpen: nil, remaining: nil, isExpired: false, deadline: nil)
    }
    let seconds = post.immediateEditSecondsRemaining()
    if seconds > 0 {
        return ImmediateEditMenuState(
            onOpen: onOpen,
            remaining: RichPost.formatImmediateEditRemaining(seconds),
            isExpired: false,
            deadline: deadline
        )
    }
    return ImmediateEditMenuState(onOpen: nil, remaining: nil, isExpired: true, deadline: deadline)
}
