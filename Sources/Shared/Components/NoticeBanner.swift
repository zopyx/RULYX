import SwiftUI

// MARK: - NoticeStyle

/// Visual style of a transient notice banner.
enum NoticeStyle {
    /// Positive confirmation.
    case success
    /// Failure with an error tint.
    case error
    /// Neutral informational notice.
    case info
}

// MARK: - NoticeBannerItem

/// A single transient banner model.
struct NoticeBannerItem: Identifiable {
    let id: UUID
    let message: String
    let style: NoticeStyle
    let retry: (() -> Void)?
}

// MARK: - NoticeCenter

/// Shared coordinator for stackable, non-blocking transient banners shown at the
/// top of the app. Banners auto-dismiss after a few seconds and can be
/// dismissed manually or carry an optional Retry action.
@MainActor
final class NoticeCenter: ObservableObject {
    /// App-wide shared center.
    static let shared = NoticeCenter()

    /// Currently visible banners, oldest first.
    @Published private(set) var banners: [NoticeBannerItem] = []

    /// Auto-dismiss delay in seconds.
    private let defaultDuration: TimeInterval = 4

    private var dismissTasks: [UUID: Task<Void, Never>] = [:]

    private init() {}

    /// Posts a banner. When `retry` is provided the banner shows a Retry button.
    @discardableResult
    func show(
        _ message: String,
        style: NoticeStyle = .info,
        duration: TimeInterval? = nil,
        retry: (() -> Void)? = nil
    ) -> UUID {
        let id = UUID()
        banners.append(NoticeBannerItem(id: id, message: message, style: style, retry: retry))
        let delay = duration ?? defaultDuration
        dismissTasks[id] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.dismiss(id: id)
        }
        return id
    }

    /// Posts a success banner.
    @discardableResult
    func success(_ message: String) -> UUID {
        show(message, style: .success)
    }

    /// Posts an error banner, optionally with a retry action.
    @discardableResult
    func error(_ message: String, retry: (() -> Void)? = nil) -> UUID {
        show(message, style: .error, retry: retry)
    }

    /// Dismisses one banner by id.
    func dismiss(id: UUID) {
        dismissTasks[id]?.cancel()
        dismissTasks[id] = nil
        banners.removeAll { $0.id == id }
    }

    /// Dismisses every visible banner.
    func dismissAll() {
        for task in dismissTasks.values {
            task.cancel()
        }
        dismissTasks.removeAll()
        banners.removeAll()
    }
}

// MARK: - NoticeBannerView

/// A single banner row: status icon, message, optional Retry, and a dismiss button.
struct NoticeBannerView: View {
    let banner: NoticeBannerItem
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: iconName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tint)
                .accessibilityHidden(true)

            Text(banner.message)
                .appFont(.label)
                .foregroundStyle(.primary)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let retry = banner.retry {
                Button(action: retry) {
                    Text(loc("actions.retry"))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.skyPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.skyPrimary.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(loc("actions.retry"))
            }

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .padding(6)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(loc("actions.dismiss"))
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.vertical, 10)
        .glassBackground(
            in: RoundedRectangle(cornerRadius: 16, style: .continuous),
            opaqueFallback: Color(uiColor: .secondarySystemBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(tint.opacity(0.3), lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
    }

    private var iconName: String {
        switch banner.style {
        case .success: "checkmark.circle.fill"
        case .error: "exclamationmark.triangle.fill"
        case .info: "info.circle.fill"
        }
    }

    private var tint: Color {
        switch banner.style {
        case .success: .successGreen
        case .error: .errorRed
        case .info: .skyPrimary
        }
    }
}

// MARK: - NoticeBannerStack

/// Stack of currently visible notices rendered at the top of the screen.
struct NoticeBannerStack: View {
    @ObservedObject private var center = NoticeCenter.shared

    var body: some View {
        VStack(spacing: 8) {
            ForEach(center.banners) { banner in
                NoticeBannerView(banner: banner) {
                    center.dismiss(id: banner.id)
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .animation(.spring(response: 0.32, dampingFraction: 0.84), value: center.banners.map(\.id))
        .allowsHitTesting(!center.banners.isEmpty)
    }
}

// MARK: - NoticeBanners Modifier

extension View {
    /// Overlays stackable, auto-dismissing notice banners at the top of the view.
    func noticeBanners() -> some View {
        overlay(alignment: .top) {
            NoticeBannerStack()
        }
    }
}

#Preview {
    ZStack(alignment: .top) {
        Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
        NoticeBannerView(
            banner: NoticeBannerItem(id: UUID(), message: "Something went wrong.", style: .error, retry: {}),
            onDismiss: {}
        )
        .padding()
    }
}
