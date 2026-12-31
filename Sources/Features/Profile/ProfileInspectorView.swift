import Observation
import SwiftUI

// MARK: - ProfileInspectorView

struct ProfileInspectorView: View {
    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var container: BlueskyServiceContainerWrapper
    @EnvironmentObject private var workspaceStore: ModerationWorkspaceStore
    @EnvironmentObject private var localizationManager: LocalizationManager
    @State private var viewModel = ProfileInspectorViewModel()
    @State private var isShowingAccountManagement = false
    @State private var reportEvidenceText = ""
    @State private var selectedReportReason = ModerationReportReasonType.simplifiedDefault
    @State private var isShowingReportSheet = false
    @State private var isSubmittingReport = false

    // MARK: - Body

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField(loc("profile.search.placeholder"), text: $viewModel.query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityLabel(loc("profile.search.label"))
                        .accessibilityHint(loc("profile.search.hint"))

                    if viewModel.isSearching {
                        LoadingPanel(message: localizationManager.localized("profile.searching"))
                    } else if !viewModel.query.isEmpty, viewModel.query.trimmingCharacters(in: .whitespacesAndNewlines).count < 2 {
                        Text(verbatim: localizationManager.localized("profile.search.hint"))
                            .foregroundStyle(.secondary)
                    } else if !viewModel.searchResults.isEmpty {
                        ForEach(viewModel.searchResults) { actor in
                            Button {
                                Task {
                                    await viewModel.inspect(
                                        actor: actor,
                                        account: accountStore.activeAccount,
                                        appPassword: activePassword,
                                        using: container.profile
                                    )
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: RulyxSpacing.xxs) {
                                    CompactActorRow(actor: actor, avatarSize: 30)
                                    MemberFollowBadgesView(viewerState: actor.viewerState)
                                        .padding(.leading, 40)
                                }
                                .padding(.vertical, 2)
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint(localizationManager.localized("profile.result.hint"))
                        }
                    } else if !viewModel.query.isEmpty, !viewModel.isSearching {
                        EmptyStatePanel(
                            title: localizationManager.localized("profile.search.no_results"),
                            systemImage: "magnifyingglass"
                        )
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }

                    Button {
                        Task {
                            await viewModel.inspect(
                                account: accountStore.activeAccount,
                                appPassword: activePassword,
                                using: container.profile
                            )
                        }
                    } label: {
                        if viewModel.isLoading {
                            HStack {
                                ProgressView()
                                Text(verbatim: localizationManager.localized("profile.inspecting"))
                            }
                        } else {
                            Label {
                                Text(verbatim: localizationManager.localized("profile.inspect"))
                            } icon: {
                                Image(systemName: "magnifyingglass")
                            }
                        }
                    }
                    .disabled(viewModel.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || viewModel.isLoading)
                    .accessibilityLabel(localizationManager.localized("profile.inspect.label"))
                    .accessibilityHint(localizationManager.localized("profile.inspect.hint"))

                    Button {
                        workspaceStore.saveProfileSearch(viewModel.query)
                    } label: {
                        Label {
                            Text(verbatim: localizationManager.localized("profile.save_search"))
                        } icon: {
                            Image(systemName: "bookmark")
                        }
                    }
                    .disabled(viewModel.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel(loc("profile.save_search.label"))
                    .accessibilityHint(loc("profile.save_search.hint"))

                    if let activeAccount = accountStore.activeAccount {
                        Text(verbatim: localizationManager.localized("profile.using_account").replacingOccurrences(of: "{handle}", with: activeAccount.handle))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(verbatim: localizationManager.localized("profile.add_account_first"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if let errorMessage = viewModel.errorMessage {
                    RulyxBanner(message: errorMessage, style: .error, actionTitle: loc("actions.retry")) {
                        viewModel.errorMessage = nil
                        Task {
                            await viewModel.search(
                                account: accountStore.activeAccount,
                                appPassword: activePassword,
                                using: container.profile
                            )
                        }
                    }
                    .listRowInsets(EdgeInsets(top: RulyxSpacing.xs, leading: 0, bottom: RulyxSpacing.xs, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }

                if !workspaceStore.savedSearches.isEmpty {
                    Section {
                        ForEach(workspaceStore.savedSearches) { search in
                            Button {
                                viewModel.query = search.query
                            } label: {
                                RulyxListRow(
                                    title: search.query,
                                    systemImage: "bookmark.fill",
                                    showsChevron: false
                                )
                            }
                            .accessibilityLabel(String.localized("profile.saved_search.label", replacements: ["query": search.query]))
                            .buttonStyle(.plain)
                            .swipeActions {
                                Button(role: .destructive) {
                                    workspaceStore.deleteSavedSearch(search)
                                } label: {
                                    Label(loc("actions.delete"), systemImage: "trash")
                                }
                            }
                        }
                    } header: {
                        RulyxSectionHeader(localizationManager.localized("profile.saved_searches"))
                    }
                }

                if !workspaceStore.recentSearches.isEmpty {
                    Section {
                        ForEach(workspaceStore.recentSearches) { search in
                            Button {
                                viewModel.query = search.query
                            } label: {
                                RulyxListRow(
                                    title: search.query,
                                    systemImage: "clock.arrow.circlepath",
                                    showsChevron: false
                                ) {
                                    Text(search.usedAt, style: .time)
                                        .font(.caption2)
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .accessibilityLabel(String.localized("profile.recent_search.label", replacements: ["query": search.query]))
                            .buttonStyle(.plain)
                        }
                    } header: {
                        RulyxSectionHeader(localizationManager.localized("profile.recent_searches"))
                    }
                }

                if let inspection = viewModel.inspection {
                    Section {
                        VStack(alignment: .leading, spacing: RulyxSpacing.xs) {
                            HStack(alignment: .center, spacing: RulyxSpacing.sm + 2) {
                                RulyxIconTile(systemImage: "person.crop.circle", tint: .skyPrimary, size: 34)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(inspection.profile.title)
                                        .font(.headline)
                                        .lineLimit(1)
                                    Text("@\(inspection.profile.handle)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 0)
                            }
                            Text(inspection.profile.did)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                                .truncationMode(.middle)

                            if let description = inspection.profile.description, !description.isEmpty {
                                Text(postAttributedString(from: description))
                                    .font(.subheadline)
                                    .environment(\.openURL, OpenURLAction { url in
                                        if url.scheme == "mention" {
                                            return .handled
                                        }
                                        return .systemAction
                                    })
                            }
                        }
                        .padding(.vertical, 2)
                    }

                    Section {
                        profileMetricsGrid(for: inspection)

                        HStack(spacing: RulyxSpacing.sm) {
                            Text(loc("profile.stats.starter_packs"))
                                .font(.subheadline)
                            Spacer(minLength: RulyxSpacing.sm)
                            Text(countText(inspection.profile.starterPacksCount))
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 1)
                    } header: {
                        RulyxSectionHeader(loc("profile.stats"))
                    }

                    Section {
                        Button {
                            selectedReportReason = .simplifiedDefault
                            reportEvidenceText = ""
                            isShowingReportSheet = true
                        } label: {
                            RulyxListRow(
                                title: loc("profile.report"),
                                systemImage: "exclamationmark.shield",
                                tint: .errorRed,
                                showsChevron: false
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(isSubmittingReport)

                        NavigationLink {
                            BlueskyProfileView(
                                member: BlueskyListMember(
                                    recordURI: "inspection:\(inspection.profile.did)",
                                    actor: BlueskyActor(
                                        did: inspection.profile.did,
                                        handle: inspection.profile.handle,
                                        displayName: inspection.profile.displayName,
                                        avatarURL: inspection.profile.avatarURL
                                    )
                                ),
                                list: nil
                            )
                        } label: {
                            RulyxListRow(
                                title: loc("profile.open_controls"),
                                systemImage: "slider.horizontal.3",
                                showsChevron: false
                            )
                        }
                        .accessibilityLabel(loc("profile.open_controls.label"))
                        .accessibilityHint(loc("profile.open_controls.hint"))
                    } header: {
                        RulyxSectionHeader(loc("profile.moderation_actions"))
                    }

                    if !inspection.profile.labels.isEmpty {
                        Section {
                            ForEach(inspection.profile.labels, id: \.self) { label in
                                Text(localizedLabel(label))
                                    .font(.subheadline)
                            }
                        } header: {
                            RulyxSectionHeader(loc("profile.labels_section"))
                        }
                    }

                    Section {
                        if inspection.listMemberships.isEmpty {
                            Text(loc("profile.no_lists"))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(inspection.listMemberships) { item in
                                HStack(spacing: RulyxSpacing.sm) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(item.name)
                                            .font(.subheadline.weight(.semibold))
                                            .lineLimit(1)
                                        if let count = item.memberCount {
                                            Text(loc("lists.members.count").replacingOccurrences(of: "{n}", with: "\(count)"))
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .monospacedDigit()
                                        } else {
                                            Text(item.kind.title)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer(minLength: RulyxSpacing.xs)
                                    RulyxPill(
                                        text: item.isMember ? loc("profile.member_status") : loc("profile.not_in_list_status"),
                                        tone: item.isMember ? .green : .neutral
                                    )
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    } header: {
                        RulyxSectionHeader(loc("profile.your_lists_section"))
                    }

                    Section {
                        if inspection.starterPackMemberships.isEmpty {
                            Text(loc("profile.no_starter_packs"))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(inspection.starterPackMemberships) { item in
                                HStack(spacing: RulyxSpacing.sm) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(item.name)
                                            .font(.subheadline.weight(.semibold))
                                            .lineLimit(1)
                                        if let joined = item.joinedAllTimeCount {
                                            Text(verbatim: loc("profile.joined_all_time").replacingOccurrences(of: "{count}", with: "\(joined)"))
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .monospacedDigit()
                                        }
                                    }
                                    Spacer(minLength: RulyxSpacing.xs)
                                    RulyxPill(
                                        text: item.isMember ? loc("profile.included_status") : loc("profile.not_included_status"),
                                        tone: item.isMember ? .green : .neutral
                                    )
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    } header: {
                        RulyxSectionHeader(loc("profile.your_starter_packs_section"))
                    }

                    if let profileURL = inspection.profile.profileURL {
                        Section {
                            Link(destination: profileURL) {
                                RulyxListRow(
                                    title: loc("profile.open_bluesky"),
                                    systemImage: "arrow.up.right.square",
                                    showsChevron: false
                                )
                            }
                            .accessibilityLabel(loc("profile.open_bluesky.label"))
                            .accessibilityHint(loc("profile.open_bluesky.hint"))
                        } header: {
                            RulyxSectionHeader(loc("profile.open_section"))
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.rulyxCanvas)
            .pageTitle(loc("profile.title"))
            .toolbar {
                accountSwitcherToolbar(
                    accountStore: accountStore,
                    blueskyClient: container.liveClient,
                    workspaceStore: workspaceStore,
                    localizationManager: localizationManager,
                    onManageAccounts: openAccountManagement
                )
            }
            .sheet(isPresented: $isShowingAccountManagement) {
                AccountSwitcherSheet(isPresented: $isShowingAccountManagement)
                    .environmentObject(accountStore)
            }
            .sheet(isPresented: $isShowingReportSheet) {
                if let inspection = viewModel.inspection,
                   let account = accountStore.activeAccount,
                   let appPassword = activePassword
                {
                    SimplifiedReportSheet(
                        title: loc("profile.report"),
                        selectedReason: $selectedReportReason,
                        evidenceText: $reportEvidenceText,
                        isSubmitting: isSubmittingReport,
                        makeSupportDraft: { makeProfileSupportDraft(from: inspection.profile) },
                        onCancel: {
                            isShowingReportSheet = false
                        },
                        onSubmit: {
                            isShowingReportSheet = false
                            Task {
                                await submitSimplifiedReport(
                                    did: inspection.profile.did,
                                    account: account,
                                    appPassword: appPassword
                                )
                            }
                        }
                    )
                }
            }
            .task {
                if viewModel.query.isEmpty {
                    viewModel.query = workspaceStore.lastProfileQuery
                }
            }
            .task(id: viewModel.query) {
                do {
                    try await Task.sleep(for: .milliseconds(300))
                } catch {
                    return
                }

                await viewModel.search(
                    account: accountStore.activeAccount,
                    appPassword: activePassword,
                    using: container.profile
                )
            }
            .refreshable {
                await viewModel.search(
                    account: accountStore.activeAccount,
                    appPassword: activePassword,
                    using: container.profile
                )
            }
            .onChange(of: viewModel.query) { _, newValue in
                workspaceStore.lastProfileQuery = newValue
            }
            .onChange(of: viewModel.inspection) { _, newInspection in
                if let newInspection {
                    workspaceStore.noteRecentSearch(newInspection.profile.handle)
                }
            }
        }
    }

    /// Four-cell metric strip (followers · following · posts · lists) for the inspected profile.
    /// Followers/following stay tappable for the active account's own profile.
    @ViewBuilder
    private func profileMetricsGrid(for inspection: ProfileInspection) -> some View {
        let columns = [
            GridItem(.flexible(), spacing: 0),
            GridItem(.flexible(), spacing: 0),
        ]
        LazyVGrid(columns: columns, spacing: 0) {
            if isOwnProfile {
                NavigationLink {
                    RelationshipsView(mode: .followers, initialCount: inspection.profile.followersCount)
                } label: {
                    RulyxMetricCell(
                        label: loc("profile.stats.followers"),
                        value: countText(inspection.profile.followersCount),
                        showBottomDivider: true,
                        showTrailingDivider: true
                    )
                }
                .buttonStyle(.plain)

                NavigationLink {
                    RelationshipsView(mode: .following, initialCount: inspection.profile.followsCount)
                } label: {
                    RulyxMetricCell(
                        label: loc("profile.stats.following"),
                        value: countText(inspection.profile.followsCount),
                        showBottomDivider: true
                    )
                }
                .buttonStyle(.plain)
            } else {
                RulyxMetricCell(
                    label: loc("profile.stats.followers"),
                    value: countText(inspection.profile.followersCount),
                    showBottomDivider: true,
                    showTrailingDivider: true
                )
                RulyxMetricCell(
                    label: loc("profile.stats.following"),
                    value: countText(inspection.profile.followsCount),
                    showBottomDivider: true
                )
            }

            RulyxMetricCell(
                label: loc("profile.stats.posts"),
                value: countText(inspection.profile.postsCount),
                showTrailingDivider: true
            )
            RulyxMetricCell(
                label: loc("profile.stats.lists"),
                value: countText(inspection.profile.listsCount)
            )
        }
        .listRowInsets(EdgeInsets())
    }

    /// Whether the inspected profile matches the active account.
    private var isOwnProfile: Bool {
        guard let account = accountStore.activeAccount,
              let inspection = viewModel.inspection else { return false }
        if let activeDID = account.did, activeDID == inspection.profile.did {
            return true
        }
        return account.handle.lowercased() == inspection.profile.handle.lowercased()
    }

    /// Convenience accessor for the active account's app password.
    private var activePassword: String? {
        accountStore.activeAccount.flatMap { accountStore.appPassword(for: $0) }
    }

    /// Formats a count: shows the number or "-" if nil.
    private func countText(_ value: Int?) -> String {
        if let value {
            return "\(value)"
        }
        return "-"
    }

    /// Opens the full account management sheet.
    private func openAccountManagement() {
        isShowingAccountManagement = true
    }

    /// Builds a pre-filled support email draft for reporting the profile.
    private func makeProfileSupportDraft(from profile: BlueskyProfile) -> SupportEmailDraft {
        let profileURL = profile.profileURL?.absoluteString ?? "https://bsky.app/profile/\(profile.handle)"
        return SupportEmailDraft(
            subject: "Bluesky Account Report — \(profile.handle)",
            body: SupportEmailDraft.htmlBody(
                intro: "I am reporting the following Bluesky account for review.",
                fields: [
                    ("Handle", "@\(profile.handle)"),
                    ("Display Name", profile.title),
                    ("DID", profile.did),
                    ("Profile URL", profileURL),
                    ("Reason", selectedReportReason.localizedTitle),
                    ("Additional Details", reportEvidenceText.nilIfBlank ?? "—"),
                ],
                footer: "Evidence screenshot attached below if provided."
            )
        )
    }

    /// Submits a simplified moderation report via the Bluesky API.
    private func submitSimplifiedReport(did: String, account: AppAccount, appPassword: String) async {
        isSubmittingReport = true
        defer { isSubmittingReport = false }

        do {
            try await container.profile.reportAccount(
                did: did,
                selectedReason: selectedReportReason,
                reason: reportEvidenceText.nilIfBlank,
                account: account,
                appPassword: appPassword
            )
        } catch {
            viewModel.errorMessage = AppError.userMessage(from: error)
        }
    }
}

#Preview {
    ProfileInspectorView()
        .environmentObject(AccountStore(preview: true))
        .environmentObject(PreviewBlueskyClient())
        .environmentObject(ModerationWorkspaceStore(preview: true))
}
