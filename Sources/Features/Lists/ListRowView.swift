import SwiftUI

// MARK: - ListRowView

/// A single row showing a list name, description, and member count.
struct ListRowView: View {
    /// The list to display.
    let list: BlueskyList

    // MARK: - Body

    private var tint: Color {
        list.kind == .moderation ? .errorRed : .skyPrimary
    }

    var body: some View {
        HStack(spacing: 12) {
            RulyxIconTile(
                systemImage: list.kind.symbolName,
                tint: tint,
                size: 34
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(list.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                Text(list.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if let memberCount = list.memberCount {
                Text("\(memberCount)")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.rulyxInset, in: Capsule())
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
