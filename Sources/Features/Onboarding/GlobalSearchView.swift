import SwiftUI
import UIKit

// MARK: - Global Search View

/// Lightweight global search sheet across:
/// - saved accounts and Bluesky accounts (remote actor search)
/// - internal lists and the active account's Bluesky lists
/// - the local moderation activity log
///
/// Tapping an account or list row copies its handle/name to the clipboard and
/// confirms with a notice banner.
struct GlobalSearchView: View {
    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var container: BlueskyServiceContainerWrapper
    @EnvironmentObject private var workspaceStore: ModerationWorkspaceStore
    @EnvironmentObject private var internalListStore: InternalListStore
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

    private var matchingInternalLists: [InternalList] {
        guard !isQueryEmpty else { return [] }
        return internalListStore.lists.filter { $0.name.localizedCaseInsensitiveContains(trimmedQuery) }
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
            !matchingInternalLists.isEmpty ||
            !matchingUserLists.isEmpty ||
            !matchingActivity.isEmpty
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            List {
                if isQueryEmpty {
                    Section {
                        Text(loc("search.global.prompt"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    accountsSection
                    listsSection
                    activitySection

                    if !hasResults, !isLoadingRemoteAccounts, !isLoadingLists {
                        Section {
                            ContentUnavailableView {
                                Label(loc("search.global.empty"), systemImage: "magnifyingglass")
                            }
                            .listRowBackground(Color.clear)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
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

    @ViewBuilder
    private var accountsSection: some View {
        let saved = matchingSavedAccounts
        let remote = matchingRemoteAccounts
        if !saved.isEmpty || !remote.isEmpty || isLoadingRemoteAccounts {
            Section {
                ForEach(saved) { account in
                    Button {
                        copyToPasteboard(account.handle)
                    } label: {
                        resultRow(
                            icon: "person.crop.circle.fill",
                            tint: .skyPrimary,
                            title: account.displayName,
                            subtitle: account.handle,
                            showsCopyHint: true
                        )
                    }
                    .buttonStyle(.plain)
                }

                ForEach(remote) { actor in
                    Button {
                        copyToPasteboard(actor.handle)
                    } label: {
                        resultRow(
                            icon: "person.crop.circle",
                            tint: .skyAccent,
                            title: actor.displayName ?? actor.handle,
                            subtitle: actor.handle,
                            showsCopyHint: true
                        )
                    }
                    .buttonStyle(.plain)
                }

                if isLoadingRemoteAccounts, remote.isEmpty {
                    HStack(spacing: 8) {
                        ProgressView()
                            .scaleEffect(0.7)
                        Text(loc("search.global.searching"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text(loc("search.global.section.accounts"))
            }
        }
    }

    @ViewBuilder
    private var listsSection: some View {
        let internalLists = matchingInternalLists
        let remoteLists = matchingUserLists
        if !internalLists.isEmpty || !remoteLists.isEmpty || isLoadingLists {
            Section {
                ForEach(internalLists) { list in
                    resultRow(
                        icon: "list.bullet.rectangle",
                        tint: .successGreen,
                        title: list.name,
                        subtitle: loc("internal.list.member_count").replacingOccurrences(of: "{n}", with: "\(list.members.count)"),
                        showsCopyHint: false
                    )
                }

                ForEach(remoteLists) { list in
                    resultRow(
                        icon: list.kind.symbolName,
                        tint: list.kind == .moderation ? .warningOrange : .skyPrimary,
                        title: list.name,
                        subtitle: list.description,
                        showsCopyHint: false
                    )
                }

                if isLoadingLists, remoteLists.isEmpty, internalLists.isEmpty {
                    HStack(spacing: 8) {
                        ProgressView()
                            .scaleEffect(0.7)
                        Text(loc("search.global.searching"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text(loc("search.global.section.lists"))
            }
        }
    }

    @ViewBuilder
    private var activitySection: some View {
        let entries = matchingActivity
        if !entries.isEmpty {
            Section {
                ForEach(entries) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(entry.summary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(entry.createdAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
            } header: {
                Text(loc("search.global.section.activity"))
            }
        }
    }

    // MARK: - Row

    private func resultRow(
        icon: String,
        tint: Color,
        title: String,
        subtitle: String,
        showsCopyHint: Bool
    ) -> some View {
        HStack(spacing: 10) {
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
            Spacer(minLength: 0)
            if showsCopyHint {
                Image(systemName: "doc.on.doc")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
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
        .environmentObject(InternalListStore())
        .environmentObject(LocalizationManager.shared)
}
