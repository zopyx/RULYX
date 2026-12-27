import SwiftUI

// MARK: - EmptyStateActionView

/// Reusable empty-state block: tinted glyph tile, title, optional description and optional
/// primary/secondary actions. Used wherever a screen or section has no content and the user
/// can do something about it (retry, search again, add the first item).
///
/// The glyph and text are grouped into one accessibility element, while the action buttons
/// stay separate focusable elements so VoiceOver can reach them individually.
struct EmptyStateActionView: View {
    /// A tappable action rendered under the empty-state text.
    struct Action {
        /// Localized button title.
        let title: String
        /// Optional SF Symbol shown next to the title.
        var systemImage: String?
        /// Runs when the button is tapped.
        let handler: () -> Void
    }

    /// Localized title.
    let title: String
    /// Optional localized explanation shown below the title.
    let message: String
    /// SF Symbol shown inside the glyph tile.
    let systemImage: String
    /// Tint of the glyph tile.
    let tint: Color
    /// Prominent primary action (e.g. "Retry", "Add to List").
    let primaryAction: Action?
    /// Secondary, bordered action (e.g. "Learn More").
    let secondaryAction: Action?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Scales the glyph tile with the user's text size; capped so it stays proportionate.
    @ScaledMetric(relativeTo: .title3) private var glyphScale: CGFloat = 1

    // MARK: - Init

    init(
        title: String,
        message: String = "",
        systemImage: String = "tray",
        tint: Color = .skyPrimary,
        primaryAction: Action? = nil,
        secondaryAction: Action? = nil
    ) {
        self.title = title
        self.message = message
        self.systemImage = systemImage
        self.tint = tint
        self.primaryAction = primaryAction
        self.secondaryAction = secondaryAction
    }

    // MARK: - Body

    var body: some View {
        VStack(spacing: 12) {
            RulyxIconTile(
                systemImage: systemImage,
                tint: tint,
                size: 52 * min(max(glyphScale, 1), 1.5)
            )
            .accessibilityHidden(true)

            VStack(spacing: 6) {
                Text(title)
                    .appFont(.heading)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if !message.isEmpty {
                    Text(message)
                        .appFont(.label)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)

            if primaryAction != nil || secondaryAction != nil {
                VStack(spacing: 10) {
                    if let primaryAction {
                        actionButton(primaryAction, prominent: true)
                    }
                    if let secondaryAction {
                        actionButton(secondaryAction, prominent: false)
                    }
                }
                .frame(maxWidth: 320)
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, dynamicTypeSize.isAccessibilitySize ? 20 : 12)
        .padding(.horizontal, 16)
    }

    // MARK: - Action Buttons

    @ViewBuilder
    private func actionButton(_ action: Action, prominent: Bool) -> some View {
        let button = Button {
            AppHaptics.impact(.light)
            action.handler()
        } label: {
            actionLabel(action)
        }
        .accessibilityLabel(action.title)

        if prominent {
            button
                .buttonStyle(.borderedProminent)
                .glassProminentButton()
        } else {
            button
                .buttonStyle(.bordered)
                .glassBorderedButton()
        }
    }

    @ViewBuilder
    private func actionLabel(_ action: Action) -> some View {
        let label = Group {
            if let systemImage = action.systemImage {
                Label(action.title, systemImage: systemImage)
            } else {
                Text(action.title)
            }
        }
        .font(.body.weight(.semibold))
        .lineLimit(2)
        .minimumScaleFactor(0.85)
        .multilineTextAlignment(.center)

        label
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
    }
}

#Preview {
    VStack(spacing: 24) {
        EmptyStateActionView(
            title: "No members yet",
            message: "Search for accounts to add to this list.",
            primaryAction: .init(title: "Search Accounts", systemImage: "magnifyingglass") {},
            secondaryAction: .init(title: "Refresh") {}
        )
        EmptyStateActionView(
            title: "No results",
            message: "Try a different search term.",
            systemImage: "magnifyingglass"
        )
    }
}
