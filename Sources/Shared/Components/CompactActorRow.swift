import SwiftUI

// MARK: - CompactActorRow

/// Compact two-line identity row shared by member lists and relationship lists
/// (followers, following, blocking, blocked by). A small avatar sits next to the display
/// name and a secondary `@handle` line; follow state is shown as tiny inline glyphs on the
/// handle line instead of a separate badge row. Optional trailing text (e.g. a blocked date
/// or relative timestamp), an optional subtitle line and a compact "New" badge.
///
/// At accessibility text sizes the row relaxes: the avatar scales (capped), the avatar aligns
/// to the first text baseline, title/handle/subtitle wrap instead of truncating, and trailing
/// text moves to its own line under the rest of the row.
struct CompactActorRow: View {
    let actor: BlueskyActor
    /// Viewer relationship merged with optimistic follow state, if any.
    var viewerState: BlueskyViewerState?
    var avatarSize: CGFloat = 30
    /// Short caption pinned to the trailing edge (e.g. "3d ago", "on 12/01/2026").
    var trailingText: String?
    /// Optional caption rendered under the handle (e.g. posts / followers / following stats).
    var subtitle: String?
    var showsNewBadge: Bool = false
    /// Optional description override (e.g. from profile stats); falls back to `actor.description`.
    /// Only shown when the "Show Descriptions" preference is enabled.
    var descriptionText: String?

    @Environment(\.showActorDescriptions) private var showActorDescriptions
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Scales the fixed avatar diameter with the text size, capped so rows stay scannable.
    @ScaledMetric(relativeTo: .subheadline) private var avatarScale: CGFloat = 1

    private var isAccessibilitySize: Bool {
        dynamicTypeSize.isAccessibilitySize
    }

    /// Effective avatar diameter: caller-provided size scaled (1×–1.5×) with Dynamic Type.
    private var scaledAvatarSize: CGFloat {
        avatarSize * min(max(avatarScale, 1), 1.5)
    }

    // MARK: - Body

    var body: some View {
        HStack(alignment: isAccessibilitySize ? .firstTextBaseline : .center, spacing: 10) {
            avatar
                .alignmentGuide(.firstTextBaseline) { dimensions in
                    dimensions[VerticalAlignment.bottom] - 2
                }

            VStack(alignment: .leading, spacing: 1) {
                titleLine
                handleLine

                if let subtitle {
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(isAccessibilitySize ? 2 : 1)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if showActorDescriptions,
                   let description = (descriptionText ?? actor.description)?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !description.isEmpty
                {
                    Text(description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(isAccessibilitySize ? 4 : 2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 1)
                }

                // At accessibility sizes the trailing caption gets its own line below the
                // content instead of competing with the display name for horizontal space.
                if isAccessibilitySize, let trailingText {
                    trailingCaption(trailingText)
                        .padding(.top, 2)
                }
            }

            Spacer(minLength: 4)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Lines

    private var titleLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(actor.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(isAccessibilitySize ? 2 : 1)
                .fixedSize(horizontal: false, vertical: true)

            if showsNewBadge {
                Text(loc("rel.new_badge"))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.warningOrange)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Color.orange.opacity(0.14), in: Capsule())
                    .fixedSize()
            }

            if !isAccessibilitySize, let trailingText {
                Spacer(minLength: 8)
                trailingCaption(trailingText)
            }
        }
    }

    private var handleLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text("@\(actor.handle)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(isAccessibilitySize ? 2 : 1)
                .fixedSize(horizontal: false, vertical: true)

            if viewerState?.isFollowing == true {
                followGlyph("checkmark.circle.fill", tint: .infoBlue, label: loc("profile.badge.following"))
            }
            if viewerState?.followsYou == true {
                followGlyph("arrow.uturn.left.circle.fill", tint: .successGreen, label: loc("profile.badge.follows_me"))
            }
        }
    }

    /// Relative age caption: light grey in light mode, white in dark mode for contrast.
    private func trailingCaption(_ text: String) -> some View {
        Text(text)
            .font(.caption2)
            .foregroundStyle(colorScheme == .dark ? Color(.label) : Color(.secondaryLabel))
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
    }

    private func followGlyph(_ systemImage: String, tint: Color, label: String) -> some View {
        Image(systemName: systemImage)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(tint)
            .accessibilityLabel(label)
    }

    // MARK: - Avatar

    @ViewBuilder
    private var avatar: some View {
        if let url = actor.avatarURL {
            FreshAvatarImage(url: url) {
                avatarPlaceholder
            }
            .frame(width: scaledAvatarSize, height: scaledAvatarSize)
            .clipShape(Circle())
            .overlay {
                Circle().stroke(Color.white.opacity(0.18), lineWidth: 1)
            }
            .accessibilityHidden(true)
        } else {
            avatarPlaceholder
                .accessibilityHidden(true)
        }
    }

    private var avatarPlaceholder: some View {
        Circle()
            .fill(Color.skyPrimary.opacity(0.16))
            .frame(width: scaledAvatarSize, height: scaledAvatarSize)
            .overlay {
                Text(actor.title.prefix(1).uppercased())
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.skyPrimary)
                    .accessibilityHidden(true)
            }
    }
}

#Preview {
    List {
        CompactActorRow(
            actor: BlueskyActor(did: "did:example:1", handle: "alice.bsky.social", displayName: "Alice"),
            trailingText: "2d"
        )
        CompactActorRow(
            actor: BlueskyActor(did: "did:example:2", handle: "bob.bsky.social", displayName: "Bob"),
            subtitle: "12 Posts · 340 Followers · 56 Following",
            showsNewBadge: true
        )
    }
}
