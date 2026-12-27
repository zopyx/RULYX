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

// MARK: - RecentListsStorage

/// Persists the most recently opened list IDs (newest first, capped at `maxCount`) in
/// `UserDefaults` so the main view can offer a compact "Recent lists" section.
/// Stored as a JSON array string so `@AppStorage` can observe the same key.
enum RecentListsStorage {
    static let key = "recentListIDs"
    static let maxCount = 5

    static func decode(_ raw: String) -> [String] {
        guard let data = raw.data(using: .utf8),
              let ids = try? JSONDecoder().decode([String].self, from: data)
        else { return [] }
        return ids
    }

    static func encode(_ ids: [String]) -> String {
        guard let data = try? JSONEncoder().encode(ids),
              let raw = String(data: data, encoding: .utf8)
        else { return "" }
        return raw
    }

    static func record(_ id: String, in defaults: UserDefaults = .standard) {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var ids = decode(defaults.string(forKey: key) ?? "").filter { $0 != trimmed }
        ids.insert(trimmed, at: 0)
        if ids.count > maxCount {
            ids = Array(ids.prefix(maxCount))
        }
        defaults.set(encode(ids), forKey: key)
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
