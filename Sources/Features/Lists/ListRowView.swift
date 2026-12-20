import SwiftUI

// MARK: - ListRowView

/// A single row showing a list name, description, and member count.
struct ListRowView: View {
    /// The list to display.
    let list: BlueskyList

    // MARK: - Body

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(list.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.skyPrimary)
                    .lineLimit(2)
                Text(list.description)
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }

            Spacer()

            if let memberCount = list.memberCount {
                Text("\(memberCount)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        // Stable handle for UI tests and VoiceOver: one row per list.
        // Keep the identifier *inside* the scroll transition: applying it afterwards made SwiftUI
        // copy `ScrollTransitionModifier` from a dead reference and crash (EXC_BAD_ACCESS in
        // swift::RefCounts::incrementSlow, device reports of 22–23 Oct, iOS 27.2).
        .accessibilityIdentifier("list-row-\(list.id)")
        .appScrollTransition()
        .appHoverLift()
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
    }
}
