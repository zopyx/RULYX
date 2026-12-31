import SwiftUI

// MARK: - ListRowView

/// A single compact row showing a list's icon tile, name, optional description and member
/// count. All list rows share one count-pill style (brand blue) regardless of list kind.
struct ListRowView: View {
    /// The list to display.
    let list: BlueskyList

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    // MARK: - Body

    private var hasDescription: Bool {
        !list.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Subtitle line: the list description when present, otherwise the list kind title.
    private var subtitle: String {
        hasDescription ? list.description : list.kind.title
    }

    private var tileTint: Color {
        list.kind == .moderation ? .skyPrimary : .skyAccent
    }

    var body: some View {
        HStack(spacing: RulyxSpacing.sm + 2) {
            RulyxIconTile(systemImage: list.kind.symbolName, tint: tileTint, size: 30)

            VStack(alignment: .leading, spacing: 1) {
                Text(list.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: RulyxSpacing.xs)

            if let memberCount = list.memberCount {
                RulyxCountPill(count: memberCount)
            }

            Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold))
                .flipsForRightToLeftLayoutDirection(true)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, RulyxSpacing.md)
        .padding(.vertical, RulyxSpacing.xs + 1)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        // Stable handle for UI tests and VoiceOver: one row per list.
        // Keep the identifier *inside* the scroll transition: applying it afterwards made SwiftUI
        // copy `ScrollTransitionModifier` from a dead reference and crash (EXC_BAD_ACCESS in
        // swift::RefCounts::incrementSlow, device reports of 22–23 Oct, iOS 27.2).
        .accessibilityIdentifier("list-row-\(list.id)")
        .appScrollTransition()
        .appHoverLift()
    }
}

// MARK: - RulyxFilterChip

/// Capsule filter chip shared by the relationship screens and the list-member section:
/// brand-blue gradient wash plus rim when active, quiet tertiary fill otherwise.
struct RulyxFilterChip: View {
    let title: String
    let isActive: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(isActive ? .semibold : .medium))
                .foregroundStyle(isActive ? Color.white : Color.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background {
                    if isActive {
                        Capsule(style: .continuous).fill(
                            LinearGradient(
                                colors: [Color.skyPrimary, Color.skyAccent],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    } else {
                        Capsule(style: .continuous).fill(Color(.tertiarySystemFill))
                    }
                }
                .overlay {
                    Capsule(style: .continuous)
                        .strokeBorder(isActive ? Color.white.opacity(0.25) : Color.primary.opacity(0.08), lineWidth: 0.5)
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

#Preview {
    List {
        ListRowView(
            list: BlueskyList(
                id: "preview",
                name: "Trusted Sources",
                description: "Accounts curated for signal over noise.",
                memberCount: 67,
                kind: .regular
            )
        )
        ListRowView(
            list: BlueskyList(
                id: "preview-mod",
                name: "Spam Watch",
                description: "Accounts frequently reported for spam patterns.",
                memberCount: 121,
                kind: .moderation
            )
        )
    }
}
