import UIKit

// MARK: - AppHaptics

/// Semantic haptic vocabulary for shared UI components.
///
/// `Haptics` stays the low-level generator wrapper (and keeps the prepared-generator
/// variants used by the two-phase account-switch path). `AppHaptics` names the *meaning*
/// of each feedback so call sites read as intent — success, warning, error, selection,
/// impact — instead of generator plumbing. Shared components and new features should
/// call `AppHaptics` so the feel of the app stays consistent and auditable in one place.
@MainActor
enum AppHaptics {
    /// A task or batch operation finished successfully.
    static func success() {
        Haptics.success()
    }

    /// Something needs attention but is not a failure (e.g. offline or partial data).
    static func warning() {
        Haptics.warning()
    }

    /// An action failed (request error, validation failure).
    static func error() {
        Haptics.error()
    }

    /// A selection changed (picker row, account, tab, filter).
    static func selection() {
        Haptics.selection()
    }

    /// A short impact (button tap, toggle, drag handle).
    static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        Haptics.impact(style)
    }
}
