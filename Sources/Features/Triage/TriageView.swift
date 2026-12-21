import SwiftUI

// MARK: - TriageRoute

/// Push destinations reachable from the Triage queue.
enum TriageRoute: Hashable {
    case profile(did: String, handle: String, displayName: String?, avatarURL: URL?)
    case thread(uri: String)
}

// MARK: - TriageView

/// The Triage root — one attention queue fed by mentions, replies, quotes,
/// new followers and other notifications. Cards carry inline moderation actions
/// with a five-second undo window; the digest below summarises today's work.
struct TriageView: View {
    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var container: BlueskyServiceContainerWrapper
    @EnvironmentObject private var workspaceStore: ModerationWorkspaceStore
    @EnvironmentObject private var localizationManager: LocalizationManager
    @EnvironmentObject private var internalListStore: InternalListStore
    @EnvironmentObject private var mutedWordsStore: MutedWordsStore
    @EnvironmentObject private var analyticsStore: AnalyticsStore

    @State private var viewModel = TriageViewModel()
    @State private var path = NavigationPath()
    @State private var listTarget: TriageItem?
    @State private var showAddAccount = false

    private var activeAccount: AppAccount? {
        accountStore.activeAccount
    }

    private var appPassword: String? {
        activeAccount.flatMap { accountStore.appPassword(for: $0) }
    }

    // MARK: - Body

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    scopeChips
                    content
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .refreshable { await reload() }
            .navigationTitle("")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    AccountLensChip()
                }
                ToolbarItem(placement: .principal) {
                    Text(loc("triage.title"))
                        .font(.system(size: 17, weight: .semibold))
                }
            }
            .navigationDestination(for: TriageRoute.self) { route in
                destination(for: route)
            }
            .sheet(item: $listTarget) { item in
                listPicker(for: item)
            }
            .sheet(isPresented: $showAddAccount) {
                AddAccountView()
            }
            .overlay(alignment: .bottom) {
                bottomOverlays
            }
            .task(id: accountStore.activeAccount?.did) {
                viewModel.reset()
                await reload()
            }
        }
    }

    // MARK: - Scope Chips

    private var scopeChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(TriageScope.allCases) { scope in
                    scopeChip(for: scope)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func scopeChip(for scope: TriageScope) -> some View {
        let isSelected = viewModel.scope == scope
        let count = viewModel.count(for: scope)
        return Button {
            Haptics.selection()
            viewModel.scope = scope
        } label: {
            HStack(spacing: 5) {
                Text(loc("triage.scope.\(scope.rawValue)"))
                    .font(.footnote.weight(.semibold))
                if count > 0 {
                    Text("\(count)")
                        .font(.caption2.weight(.semibold))
                        .opacity(0.75)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .background {
                Capsule()
                    .fill(isSelected ? Color.skyPrimary : Color(uiColor: .secondarySystemGroupedBackground))
            }
            .overlay {
                Capsule()
                    .stroke(Color.primary.opacity(isSelected ? 0 : 0.08), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("triage-scope-\(scope.rawValue)")
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if accountStore.accounts.isEmpty {
            noAccountState
        } else {
            switch viewModel.state {
            case .initialLoading:
                HStack {
                    Spacer()
                    ProgressView(loc("triage.loading"))
                    Spacer()
                }
                .padding(.top, 48)
            case let .failed(message):
                failureState(message)
            default:
                queueContent
            }
        }
    }

    private var noAccountState: some View {
        VStack(spacing: 14) {
            Image(systemName: "person.crop.circle.badge.plus")
                .font(.system(size: 44))
                .foregroundStyle(Color.skyPrimary)
            Text(loc("triage.no_account.title"))
                .font(.headline)
            Text(loc("triage.no_account.desc"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                showAddAccount = true
            } label: {
                Label(loc("account.manage.add"), systemImage: "plus")
                    .frame(maxWidth: 220)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .accessibilityIdentifier("triage-add-account")
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }

    private func failureState(_ message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.bubble")
                .font(.system(size: 40))
                .foregroundStyle(Color.warningOrange)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button(loc("actions.retry")) {
                Task { await reload() }
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }

    @ViewBuilder
    private var queueContent: some View {
        let decisions = viewModel.items(in: .decision)
        let fyi = viewModel.items(in: .fyi)

        if decisions.isEmpty, fyi.isEmpty {
            allClearState
        } else {
            if !decisions.isEmpty {
                sectionHeader(loc("triage.section.decision"), count: decisions.count)
                ForEach(decisions) { item in
                    card(for: item)
                }
            }
            if !fyi.isEmpty {
                sectionHeader(loc("triage.section.fyi"), count: fyi.count)
                ForEach(fyi) { item in
                    compactRow(for: item)
                }
            }
        }
        digestCard
    }

    private var allClearState: some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 44))
                .foregroundStyle(Color.successGreen)
            Text(loc("triage.empty.title"))
                .font(.headline)
            Text(loc("triage.empty.desc"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
    }

    private func sectionHeader(_ title: String, count: Int) -> some View {
        HStack {
            Text(title.uppercased())
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer()
            Text("\(count)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.top, 4)
        .padding(.horizontal, 2)
    }

    // MARK: - Cards

    private func card(for item: TriageItem) -> some View {
        TriageCardView(
            item: item,
            isBusy: viewModel.busyIDs.contains(item.id),
            onOpenProfile: { openProfile(for: item) },
            onOpenPost: { openPost(for: item) },
            onBlock: { Task { await block(item) } },
            onMute: { Task { await mute(item) } },
            onAddToList: { listTarget = item },
            onDismiss: {
                withAnimation(.snappy) { viewModel.dismiss(item) }
            }
        )
        .onAppear { loadMoreIfNeeded(currentItem: item) }
    }

    private func compactRow(for item: TriageItem) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                openProfile(for: item)
            } label: {
                TriageAvatar(url: item.authorAvatarURL, initials: initials(for: item.authorDisplayName), size: 32)
            }
            .buttonStyle(.plain)

            Button {
                openProfile(for: item)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.authorDisplayName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text("@\(item.authorHandle) · \(TriageViewModel.reasonText(for: item.reason))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Text(relativeTime(for: item))
                .font(.caption)
                .foregroundStyle(.secondary)

            Menu {
                Button {
                    openProfile(for: item)
                } label: {
                    Label(loc("triage.action.open_profile"), systemImage: "person.crop.circle")
                }
                Button {
                    withAnimation(.snappy) { viewModel.dismiss(item) }
                } label: {
                    Label(loc("actions.dismiss"), systemImage: "eye.slash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 32)
            }
            .accessibilityLabel(loc("triage.action.more"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .glassBackground(
            in: RoundedRectangle(cornerRadius: 14, style: .continuous),
            opaqueFallback: Color(uiColor: .secondarySystemGroupedBackground)
        )
        .onAppear { loadMoreIfNeeded(currentItem: item) }
    }

    // MARK: - Digest

    private var digestCard: some View {
        let todayOps = workspaceStore.operationLog.filter { Calendar.current.isDateInToday($0.createdAt) }
        return VStack(alignment: .leading, spacing: 10) {
            Text(loc("triage.digest.title").uppercased())
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 16) {
                digestStat(value: "\(todayOps.count)", label: loc("triage.digest.today"))
                Divider().frame(height: 30)
                digestStat(value: "\(viewModel.items.count)", label: loc("triage.digest.queue"))
            }
            if let latest = todayOps.first {
                Divider()
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(latest.title)
                            .font(.footnote.weight(.semibold))
                        Text(latest.summary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Text(latest.createdAt, style: .time)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassBackground(
            in: RoundedRectangle(cornerRadius: 16, style: .continuous),
            opaqueFallback: Color(uiColor: .secondarySystemGroupedBackground)
        )
        .padding(.top, 6)
    }

    private func digestStat(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.title2.weight(.bold))
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Overlays

    private var bottomOverlays: some View {
        VStack(spacing: 8) {
            if let message = viewModel.errorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.warningOrange)
                    Text(message)
                        .font(.footnote)
                        .lineLimit(2)
                    Spacer()
                    Button(loc("actions.dismiss")) {
                        viewModel.clearError()
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.skyPrimary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .glassBackground(
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous),
                    opaqueFallback: Color(uiColor: .secondarySystemGroupedBackground)
                )
                .padding(.horizontal, 16)
                .accessibilityIdentifier("triage-error-banner")
            }
            if let undo = viewModel.undo {
                TriageUndoToast(message: undo.message) {
                    Task { await viewModel.performUndo() }
                }
                .padding(.horizontal, 16)
            }
        }
        .padding(.bottom, 8)
        .animation(.snappy, value: viewModel.undo?.id)
    }

    // MARK: - Actions

    private func reload() async {
        guard let account = activeAccount else { return }
        await viewModel.load(account: account, appPassword: appPassword, using: container.liveClient)
        await viewModel.loadLists(account: account, appPassword: appPassword, using: container.liveClient)
    }

    private func loadMoreIfNeeded(currentItem: TriageItem) {
        guard currentItem.id == viewModel.items.last?.id,
              let account = activeAccount
        else { return }
        Task {
            await viewModel.loadMore(account: account, appPassword: appPassword, using: container.liveClient)
        }
    }

    private func block(_ item: TriageItem) async {
        guard let account = activeAccount else { return }
        await viewModel.block(
            item,
            account: account,
            appPassword: appPassword,
            using: container.liveClient,
            workspaceStore: workspaceStore
        )
    }

    private func mute(_ item: TriageItem) async {
        guard let account = activeAccount else { return }
        await viewModel.mute(
            item,
            account: account,
            appPassword: appPassword,
            using: container.liveClient,
            workspaceStore: workspaceStore
        )
    }

    private func addToList(_ item: TriageItem, list: BlueskyList) async {
        guard let account = activeAccount else { return }
        await viewModel.addToList(
            item,
            list: list,
            account: account,
            appPassword: appPassword,
            using: container.liveClient,
            internalListStore: internalListStore,
            workspaceStore: workspaceStore
        )
    }

    // MARK: - Navigation

    private func openProfile(for item: TriageItem) {
        path.append(TriageRoute.profile(
            did: item.authorDID,
            handle: item.authorHandle,
            displayName: item.authorDisplayName,
            avatarURL: item.authorAvatarURL
        ))
    }

    private func openPost(for item: TriageItem) {
        guard let uri = item.openablePostURI else { return }
        path.append(TriageRoute.thread(uri: uri))
    }

    @ViewBuilder
    private func destination(for route: TriageRoute) -> some View {
        switch route {
        case let .profile(did, handle, displayName, avatarURL):
            BlueskyProfileView(
                member: BlueskyListMember(
                    recordURI: "profile:\(did)",
                    actor: BlueskyActor(
                        did: did,
                        handle: handle,
                        displayName: displayName,
                        avatarURL: avatarURL
                    )
                ),
                list: nil
            )
        case let .thread(uri):
            ThreadView(postURI: uri)
                .environmentObject(accountStore)
                .environmentObject(workspaceStore)
                .environmentObject(mutedWordsStore)
                .environmentObject(analyticsStore)
        }
    }

    // MARK: - List Picker

    private func listPicker(for item: TriageItem) -> some View {
        let internalLists = internalListStore.lists.map { internalList in
            BlueskyList(
                id: "internal:\(internalList.id.uuidString)",
                name: internalList.name,
                description: "Internal",
                memberCount: internalList.memberCount,
                kind: .internal,
                cid: nil
            )
        }
        let actingLabel = activeAccount?.label ?? activeAccount?.handle ?? ""
        return TriageListPickerSheet(
            item: item,
            lists: internalLists + viewModel.availableLists,
            actingLabel: actingLabel
        ) { list in
            Task { await addToList(item, list: list) }
        }
    }

    // MARK: - Helpers

    private func initials(for name: String) -> String {
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first)
        if letters.isEmpty {
            return String(name.prefix(1)).uppercased()
        }
        return letters.map { String($0).uppercased() }.joined()
    }

    private func relativeTime(for item: TriageItem) -> String {
        guard let date = item.createdAt else { return "" }
        return relativeTimeString(from: date)
    }
}

#Preview {
    TriageView()
        .environmentObject(AccountStore(preview: true))
        .environmentObject(PreviewBlueskyClient())
        .environmentObject(ModerationWorkspaceStore(preview: true))
        .environmentObject(LocalizationManager.shared)
        .environmentObject(InternalListStore())
        .environmentObject(MutedWordsStore())
        .environmentObject(AnalyticsStore())
}
