import SwiftUI

// MARK: - UndoBarView

/// Glass capsule snackbar showing a short message and an Undo action.
struct UndoBarView: View {
    /// The message describing the action that can be undone.
    let message: String
    /// Invoked when the user taps Undo.
    let onUndo: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(message)
                .appFont(.label)
                .foregroundStyle(.primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: onUndo) {
                Text(loc("undo.button"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(LinearGradient.skyPrimaryGradient, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(loc("undo.button"))
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .glassBackground(in: Capsule(), opaqueFallback: Color(uiColor: .secondarySystemBackground))
        .padding(.horizontal, 16)
        .accessibilityElement(children: .contain)
    }
}

// MARK: - UndoBarCenter

/// Shared coordinator for the app-wide undo snackbar.
///
/// Post a notice with ``show(message:duration:onUndo:)``; the shared
/// `UndoBarHost` rendered at the app root shows the capsule and auto-dismisses
/// it after `duration` seconds.
@MainActor
final class UndoBarCenter: ObservableObject {
    /// A currently visible undo notice.
    struct Notice: Identifiable, Equatable {
        let id: UUID
        let message: String
    }

    /// App-wide shared center.
    static let shared = UndoBarCenter()

    /// The visible notice, or `nil` when the bar is hidden.
    @Published private(set) var notice: Notice?

    private var onUndo: (() -> Void)?
    private var dismissTask: Task<Void, Never>?

    private init() {}

    /// Shows an undo notice, replacing any notice that is currently visible.
    /// - Parameters:
    ///   - message: Localized description of what can be undone.
    ///   - duration: Seconds before the bar dismisses itself.
    ///   - onUndo: Action executed when the user taps Undo.
    func show(message: String, duration: TimeInterval = 5, onUndo: @escaping () -> Void) {
        dismissTask?.cancel()
        self.onUndo = onUndo
        let newNotice = Notice(id: UUID(), message: message)
        notice = newNotice
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled, let self, self.notice?.id == newNotice.id else { return }
            dismiss()
        }
    }

    /// Executes the pending undo action, dismisses the bar, and confirms with a haptic.
    func undo() {
        guard let action = onUndo else { return }
        dismiss()
        action()
        AppHaptics.success()
    }

    /// Dismisses the bar without running the undo action.
    func dismiss() {
        dismissTask?.cancel()
        dismissTask = nil
        onUndo = nil
        notice = nil
    }
}

// MARK: - UndoBarHost

/// Renders the shared `UndoBarCenter` notice as a bottom snackbar.
struct UndoBarHost: View {
    @ObservedObject private var center = UndoBarCenter.shared

    var body: some View {
        Group {
            if let notice = center.notice {
                UndoBarView(message: notice.message) {
                    center.undo()
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .id(notice.id)
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.84), value: center.notice)
    }
}

// MARK: - UndoBar View Modifier

extension View {
    /// Presents a local undo snackbar whenever `message` becomes non-nil.
    ///
    /// The bar auto-dismisses after `duration` seconds; tapping Undo invokes
    /// `onUndo`. For a single app-wide undo surface use `UndoBarCenter.shared`
    /// with `UndoBarHost` instead.
    func undoBar(
        message: String?,
        duration: TimeInterval = 5,
        onUndo: @escaping () -> Void
    ) -> some View {
        modifier(UndoBarModifier(message: message, duration: duration, onUndo: onUndo))
    }
}

private struct UndoBarModifier: ViewModifier {
    let message: String?
    let duration: TimeInterval
    let onUndo: () -> Void

    @State private var activeMessage: String?
    @State private var dismissTask: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let activeMessage {
                    UndoBarView(message: activeMessage) {
                        dismiss()
                        onUndo()
                    }
                    .padding(.bottom, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.32, dampingFraction: 0.84), value: activeMessage)
            .onChange(of: message) { _, newValue in
                guard let newValue, !newValue.isEmpty else { return }
                activeMessage = newValue
                scheduleDismiss()
            }
            .onDisappear {
                dismissTask?.cancel()
                dismissTask = nil
            }
    }

    private func scheduleDismiss() {
        dismissTask?.cancel()
        dismissTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            dismiss()
        }
    }

    private func dismiss() {
        dismissTask?.cancel()
        dismissTask = nil
        activeMessage = nil
    }
}

#Preview {
    ZStack {
        Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
        UndoBarView(message: "Blocked @alice.bsky.social") {}
    }
}
