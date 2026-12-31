import SwiftUI
import UIKit

// MARK: - Global Search View

/// Lightweight global search sheet across:
/// - saved accounts and Bluesky accounts (remote actor search)
/// - the active account's Bluesky lists
/// - the local moderation activity log
///
/// Tapping an account or list row copies its handle/name to the clipboard and
/// confirms with a notice banner.
struct GlobalSearchView: View {
    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var container: BlueskyServiceContainerWrapper
    @EnvironmentObject private var workspaceStore: ModerationWorkspaceStore
    @EnvironmentObject private var localizationManager: LocalizationManager
    @Environment(\.dismiss) private var dismiss

    // MARK: - State

    @State private var query = ""
    @State private var remoteAccounts: [BlueskyActor] = []
    @State private var userLists: [BlueskyList] = []
    @State private var isLoadingRemoteAccounts = false
    @State private var isLoadingLists = false
    @State private var searchTask: Task<Void, Never>?

    // MARK: - Derived

    /// Account used for remote actor lookups: preferred search, else active.
    private var searchAccount: AppAccount? {
        if let prefID = accountStore.preferredSearchAccountID,
           let pref = accountStore.accounts.first(where: { $0.id == prefID })
        {
            return pref
        }
        return accountStore.activeAccount
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isQueryEmpty: Bool {
        trimmedQuery.isEmpty
    }

    private var matchingSavedAccounts: [AppAccount] {
        guard !isQueryEmpty else { return [] }
        return accountStore.accounts.filter {
            $0.handle.localizedCaseInsensitiveContains(trimmedQuery) ||
                $0.displayName.localizedCaseInsensitiveContains(trimmedQuery)
        }
    }

    private var matchingRemoteAccounts: [BlueskyActor] {
        guard !isQueryEmpty else { return [] }
        let savedHandles = Set(accountStore.accounts.map(\.handle))
        return remoteAccounts.filter { !savedHandles.contains($0.handle) }
    }

    private var matchingUserLists: [BlueskyList] {
        guard !isQueryEmpty else { return [] }
        return userLists.filter {
            $0.name.localizedCaseInsensitiveContains(trimmedQuery) ||
                $0.description.localizedCaseInsensitiveContains(trimmedQuery)
        }
    }

    private var matchingActivity: [ModerationOperationLogEntry] {
        guard !isQueryEmpty else { return [] }
        return workspaceStore.operationLog.filter { entry in
            entry.title.localizedCaseInsensitiveContains(trimmedQuery) ||
                entry.summary.localizedCaseInsensitiveContains(trimmedQuery) ||
                entry.succeededHandles.contains { $0.localizedCaseInsensitiveContains(trimmedQuery) } ||
                entry.failedHandles.contains { $0.localizedCaseInsensitiveContains(trimmedQuery) }
        }
    }

    private var hasResults: Bool {
        !matchingSavedAccounts.isEmpty ||
            !matchingRemoteAccounts.isEmpty ||
            !matchingUserLists.isEmpty ||
            !matchingActivity.isEmpty
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ZStack {
                Color.rulyxCanvas
                    .ignoresSafeArea()

                List {
                    if isQueryEmpty {
                        promptRow
                            .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
                            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                    } else {
                        accountsSection
                        listsSection
                        activitySection

                        if !hasResults, !isLoadingRemoteAccounts, !isLoadingLists {
                            EmptyStatePanel(
                                title: loc("search.global.empty"),
                                systemImage: "magnifyingglass"
                            )
                            .listRowInsets(EdgeInsets(top: 24, leading: 16, bottom: 16, trailing: 16))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(Color.clear)
            }
            .searchable(
                text: $query,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: loc("search.global.placeholder")
            )
            .pageTitle(localizationManager.localized("search.global.title"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    ToolbarCloseButton()
                }
            }
            .task { await loadUserLists() }
            .onChange(of: query) { _, newValue in
                scheduleAccountSearch(for: newValue)
            }
            .onDisappear {
                searchTask?.cancel()
            }
        }
    }

    // MARK: - Sections

    private var promptRow: some View {
        HStack(spacing: RulyxSpacing.sm) {
            RulyxIconTile(systemImage: "magnifyingglass", tint: .skyPrimary, size: 28)
            Text(loc("search.global.prompt"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: RulyxSpacing.xxs)
        }
        .padding(.horizontal, RulyxSpacing.md)
        .padding(.vertical, 10)
        .frame(minHeight: 44)
    }

    @ViewBuilder
    private var accountsSection: some View {
        let saved = matchingSavedAccounts
        let remote = matchingRemoteAccounts
        if !saved.isEmpty || !remote.isEmpty || isLoadingRemoteAccounts {
            sectionCard(loc("search.global.section.accounts")) {
                ForEach(Array(saved.enumerated()), id: \.element.id) { item in
                    Button {
                        copyToPasteboard(item.element.handle)
                    } label: {
                        resultRow(
                            icon: "person.crop.circle.fill",
                            tint: .skyPrimary,
                            title: item.element.displayName,
                            subtitle: item.element.handle,
                            showsCopyHint: true
                        )
                    }
                    .buttonStyle(.plain)
                    if item.offset < saved.count - 1 || !remote.isEmpty || isLoadingRemoteAccounts {
                        searchDivider
                    }
                }

                ForEach(Array(remote.enumerated()), id: \.element.id) { item in
                    Button {
                        copyToPasteboard(item.element.handle)
                    } label: {
                        resultRow(
                            icon: "person.crop.circle",
                            tint: .skyAccent,
                            title: item.element.displayName ?? item.element.handle,
                            subtitle: item.element.handle,
                            showsCopyHint: true
                        )
                    }
                    .buttonStyle(.plain)
                    if item.offset < remote.count - 1 || isLoadingRemoteAccounts {
                        searchDivider
                    }
                }

                if isLoadingRemoteAccounts, remote.isEmpty {
                    searchingRow
                }
            }
        }
    }

    @ViewBuilder
    private var listsSection: some View {
        let remoteLists = matchingUserLists
        if !remoteLists.isEmpty || isLoadingLists {
            sectionCard(loc("search.global.section.lists")) {
                ForEach(Array(remoteLists.enumerated()), id: \.element.id) { item in
                    resultRow(
                        icon: item.element.kind.symbolName,
                        tint: item.element.kind == .moderation ? .warningOrange : .skyPrimary,
                        title: item.element.name,
                        subtitle: item.element.description,
                        showsCopyHint: false
                    )
                    if item.offset < remoteLists.count - 1 || isLoadingLists {
                        searchDivider
                    }
                }

                if isLoadingLists, remoteLists.isEmpty {
                    searchingRow
                }
            }
        }
    }

    @ViewBuilder
    private var activitySection: some View {
        let entries = matchingActivity
        if !entries.isEmpty {
            sectionCard(loc("search.global.section.activity")) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { item in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.element.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(item.element.summary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                        Text(item.element.createdAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(.tertiary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, RulyxSpacing.md)
                    .padding(.vertical, 10)
                    if item.offset < entries.count - 1 {
                        searchDivider
                    }
                }
            }
        }
    }

    // MARK: - Layout Building Blocks

    /// A compact section: footnote header above a single rounded card of dense rows.
    private func sectionCard(
        _ title: String,
        @ViewBuilder content: () -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: RulyxSpacing.xs) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                content()
            }
            .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
        }
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    /// Hairline divider inside a result card.
    private var searchDivider: some View {
        Rectangle()
            .fill(Color.rulyxSeparator)
            .frame(height: 1)
            .padding(.leading, 50)
    }

    private var searchingRow: some View {
        HStack(spacing: RulyxSpacing.xs) {
            ProgressView()
                .controlSize(.small)
            Text(loc("search.global.searching"))
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, RulyxSpacing.md)
        .padding(.vertical, 10)
        .frame(minHeight: 44)
    }

    // MARK: - Row

    private func resultRow(
        icon: String,
        tint: Color,
        title: String,
        subtitle: String,
        showsCopyHint: Bool
    ) -> some View {
        HStack(spacing: RulyxSpacing.sm) {
            RulyxIconTile(systemImage: icon, tint: tint, size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: RulyxSpacing.xxs)
            if showsCopyHint {
                Image(systemName: "doc.on.doc")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, RulyxSpacing.md)
        .padding(.vertical, 10)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    // MARK: - Actions

    /// Loads the active account's Bluesky lists once for local filtering.
    private func loadUserLists() async {
        guard let account = accountStore.activeAccount else { return }
        isLoadingLists = true
        defer { isLoadingLists = false }
        let appPassword = accountStore.appPassword(for: account)
        do {
            userLists = try await container.list.fetchLists(for: account, appPassword: appPassword)
        } catch {
            userLists = []
        }
    }

    /// Debounced remote actor search for the current query.
    private func scheduleAccountSearch(for rawQuery: String) {
        searchTask?.cancel()
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2, let account = searchAccount else {
            remoteAccounts = []
            isLoadingRemoteAccounts = false
            return
        }
        let appPassword = accountStore.appPassword(for: account)
        isLoadingRemoteAccounts = true
        searchTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            do {
                let results = try await container.liveClient.searchActors(
                    query: trimmed,
                    account: account,
                    appPassword: appPassword
                )
                guard !Task.isCancelled else { return }
                remoteAccounts = results
            } catch {
                guard !Task.isCancelled else { return }
                remoteAccounts = []
                let message = AppError.userMessage(from: error)
                NoticeCenter.shared.error(message) { [trimmed] in
                    scheduleAccountSearch(for: trimmed)
                }
            }
            isLoadingRemoteAccounts = false
        }
    }

    /// Copies a value to the clipboard and confirms with a success notice.
    private func copyToPasteboard(_ value: String) {
        UIPasteboard.general.string = value
        AppHaptics.success()
        NoticeCenter.shared.success(loc("search.global.copied").replacingOccurrences(of: "{value}", with: value))
    }
}

#Preview {
    GlobalSearchView()
        .environmentObject(AccountStore(preview: true))
        .environmentObject(PreviewBlueskyClient())
        .environmentObject(ModerationWorkspaceStore(preview: true))
        .environmentObject(LocalizationManager.shared)
}
