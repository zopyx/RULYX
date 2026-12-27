import SwiftUI

// MARK: - ListRowView

/// A single compact row showing a list name, optional description, and member count.
/// All list rows share one count-pill style (brand blue) regardless of list kind.
struct ListRowView: View {
    /// The list to display.
    let list: BlueskyList

    // MARK: - Body

    private var hasDescription: Bool {
        !list.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(list.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if hasDescription {
                    Text(list.description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            if let memberCount = list.memberCount {
                RulyxCountPill(count: memberCount)
            }
        }
        .padding(.vertical, 2)
        // Stable handle for UI tests and VoiceOver: one row per list.
        // Keep the identifier *inside* the scroll transition: applying it afterwards made SwiftUI
        // copy `ScrollTransitionModifier` from a dead reference and crash (EXC_BAD_ACCESS in
        // swift::RefCounts::incrementSlow, device reports of 22–23 Oct, iOS 27.2).
        .accessibilityIdentifier("list-row-\(list.id)")
        .appScrollTransition()
        .appHoverLift()
    }
}

// MARK: - InternalListRowView

/// Compact row for an internal (local-only) list on the main view. Renders the same layout as
/// `ListRowView` with the list's own colour on the count pill and no description line.
struct InternalListRowView: View {
    let list: InternalList

    var body: some View {
        HStack(spacing: 10) {
            Text(list.name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Spacer(minLength: 8)

            if list.memberCount > 0 {
                RulyxCountPill(count: list.memberCount)
            }
        }
        .padding(.vertical, 2)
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
        InternalListRowView(
            list: InternalList(name: "Watchlist", color: .blue)
        )
    }
}
