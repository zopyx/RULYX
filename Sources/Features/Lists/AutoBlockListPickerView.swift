import SwiftUI

// MARK: - AutoBlockListPickerView

/// Multi-select list picker for configuring which lists automatically receive
/// newly blocked-back actors. Selection is persisted via `@AppStorage`.
struct AutoBlockListPickerView: View {
    @EnvironmentObject private var container: BlueskyServiceContainerWrapper
    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var localizationManager: LocalizationManager

    @AppStorage("autoBlockTargetListIDs") private var selectedIDsData: Data = .init()

    @State private var allLists: [BlueskyList] = []
    @State private var selectedIDs: Set<String> = []
    @State private var isLoading = true

    // MARK: - Body

    var body: some View {
        Group {
            if isLoading {
                VStack(spacing: RulyxSpacing.sm) {
                    ProgressView()
                    Text(loc("rel.loading_lists"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if allLists.isEmpty {
                EmptyStatePanel(
                    title: loc("rel.no_lists_title"),
                    message: loc("rel.no_lists_desc"),
                    systemImage: "tray"
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    let moderationLists = allLists.filter { $0.kind == .moderation }
                    if !moderationLists.isEmpty {
                        Section {
                            ForEach(moderationLists) { list in
                                listRow(list)
                            }
                        } header: {
                            RulyxSectionHeader(loc("lists.moderation_lists"), count: moderationLists.count)
                        }
                    }

                    let regularLists = allLists.filter { $0.kind == .regular }
                    if !regularLists.isEmpty {
                        Section {
                            ForEach(regularLists) { list in
                                listRow(list)
                            }
                        } header: {
                            RulyxSectionHeader(loc("lists.lists"), count: regularLists.count)
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                .background(Color.rulyxCanvas)
            }
        }
        .background(Color.rulyxCanvas.ignoresSafeArea())
        .pageTitle(loc("settings.autoblock.lists"))
        .task {
            await loadLists()
        }
        .onDisappear {
            persistSelection()
        }
    }

    // MARK: - Helpers

    private func listSubtitle(_ list: BlueskyList) -> String {
        var parts = [list.kind.title]
        if let count = list.memberCount {
            parts.append(loc("lists.members.count").replacingOccurrences(of: "{n}", with: "\(count)"))
        }
        return parts.joined(separator: " · ")
    }

    private func listRow(_ list: BlueskyList) -> some View {
        let isSelected = selectedIDs.contains(list.id)
        return HStack(spacing: RulyxSpacing.sm + 2) {
            RulyxIconTile(
                systemImage: list.kind.symbolName,
                tint: list.kind == .moderation ? .skyPrimary : .skyAccent,
                size: 30
            )
            VStack(alignment: .leading, spacing: 1) {
                Text(list.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(listSubtitle(list))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: RulyxSpacing.xs)
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(isSelected ? Color.skyPrimary : Color.secondary.opacity(0.45))
                .font(.title3)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 2)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .onTapGesture {
            toggle(list.id)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private func toggle(_ id: String) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
    }

    private func persistSelection() {
        let ids = Array(selectedIDs)
        if let data = try? JSONEncoder().encode(ids) {
            selectedIDsData = data
        }
    }

    private func loadLists() async {
        defer { isLoading = false }

        // Restore previous selection
        if let ids = try? JSONDecoder().decode([String].self, from: selectedIDsData) {
            selectedIDs = Set(ids)
        }

        var lists: [BlueskyList] = []
        if let account = accountStore.activeAccount,
           let appPassword = accountStore.appPassword(for: account)
        {
            do {
                lists = try await container.list.fetchLists(for: account, appPassword: appPassword)
            } catch {
                AppLogger.moderation.error("Failed to load lists for auto-block picker: \(error.localizedDescription, privacy: .public)")
            }
        }

        allLists = lists.sorted { lhs, rhs in
            if lhs.kind != rhs.kind {
                return lhs.kind.sortOrder < rhs.kind.sortOrder
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }
}

// MARK: - Preview

#Preview {
    NavigationStack {
        AutoBlockListPickerView()
            .environmentObject(PreviewBlueskyClient())
            .environmentObject(AccountStore(preview: true))
            .environmentObject(LocalizationManager.shared)
    }
}
