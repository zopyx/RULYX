import SwiftUI

// MARK: - ActivityLogView

/// A searchable, filterable activity log that displays `ModerationOperationLogEntry` records
/// from the `ModerationWorkspaceStore`. Supports filtering by operation type and text search
/// across titles, summaries, and succeeded/failed handles.
struct ActivityLogView: View {
    @EnvironmentObject private var workspaceStore: ModerationWorkspaceStore
    @EnvironmentObject private var localizationManager: LocalizationManager
    @State private var searchQuery = ""
    @State private var selectedType: String?

    // MARK: - Computed Properties

    /// Unique operation titles sorted alphabetically.
    private var types: [String] {
        Array(Set(workspaceStore.operationLog.map(\.title))).sorted()
    }

    /// Entries matching the current search query and type filter.
    private var filtered: [ModerationOperationLogEntry] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return workspaceStore.operationLog.filter { entry in
            if let selectedType, entry.title != selectedType {
                return false
            }
            if q.isEmpty {
                return true
            }
            return entry.title.lowercased().contains(q) ||
                entry.summary.lowercased().contains(q) ||
                entry.succeededHandles.contains { $0.lowercased().contains(q) } ||
                entry.failedHandles.contains { $0.lowercased().contains(q) }
        }
    }

    var body: some View {
        ZStack {
            Color.rulyxCanvas
                .ignoresSafeArea()

            List {
                // Search field
                HStack(spacing: RulyxSpacing.xs) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    TextField(loc("activity.search"), text: $searchQuery)
                        .textInputAutocapitalization(.never)
                        .font(.subheadline)
                }
                .padding(.horizontal, RulyxSpacing.md)
                .padding(.vertical, 10)
                .frame(minHeight: 44)
                .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)

                if !types.isEmpty {
                    VStack(alignment: .leading, spacing: RulyxSpacing.xs) {
                        Text(loc("activity.filter_by_type"))
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: RulyxSpacing.xs) {
                                FilterChip(title: loc("activity.all"), isSelected: selectedType == nil) { selectedType = nil }
                                    .accessibilityHint("Shows all activity types")
                                ForEach(types, id: \.self) { type in
                                    FilterChip(title: type, isSelected: selectedType == type) { selectedType = type }
                                        .accessibilityHint("Filters activity by \(type)")
                                }
                            }
                            .padding(.horizontal, 4)
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }

                if filtered.isEmpty {
                    EmptyStatePanel(
                        title: loc("activity.no_matches"),
                        message: loc("activity.no_matches_desc"),
                        systemImage: "magnifyingglass"
                    )
                    .listRowInsets(EdgeInsets(top: 24, leading: 16, bottom: 16, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(filtered.enumerated()), id: \.element.id) { item in
                            logRow(item.element)
                            if item.offset < filtered.count - 1 {
                                Rectangle()
                                    .fill(Color.rulyxSeparator)
                                    .frame(height: 1)
                                    .padding(.leading, RulyxSpacing.md)
                            }
                        }
                    }
                    .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 12, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.clear)
        }
        .pageTitle(loc("activity.title"))
    }

    /// A dense log entry: title, tabular date, summary and failed handles.
    private func logRow(_ entry: ModerationOperationLogEntry) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: RulyxSpacing.xs) {
                Text(entry.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: RulyxSpacing.xxs)
                Text(entry.createdAt, style: .date)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(entry.summary)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            if !entry.failedHandles.isEmpty {
                Text(verbatim: loc("activity.failed_format").replacingOccurrences(of: "{handles}", with: entry.failedHandles.joined(separator: ", ")))
                    .font(.caption2)
                    .foregroundStyle(Color.errorRed)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, RulyxSpacing.md)
        .padding(.vertical, 10)
    }
}

// MARK: - FilterChip

/// A small pill-shaped filter chip that toggles selection on tap.
private struct FilterChip: View {
    /// The chip label text.
    let title: String
    /// Whether this chip is currently selected.
    let isSelected: Bool
    /// Called when the chip is tapped.
    let action: () -> Void

    // MARK: - Body

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .foregroundStyle(isSelected ? Color(red: 0.02, green: 0.067, blue: 0.11) : Color.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    isSelected ? Color.skyPrimary : Color.rulyxInset,
                    in: Capsule()
                )
                .overlay(
                    Capsule()
                        .strokeBorder(isSelected ? Color.clear : Color.rulyxCardBorder, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

#Preview {
    NavigationStack {
        ActivityLogView()
            .environmentObject(ModerationWorkspaceStore(preview: true))
    }
}
