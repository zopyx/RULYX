import SwiftUI

extension ListDetailView {
    // MARK: - ListMembersSection

    /// Section for filtering and browsing existing list members, with
    /// swipe-to-remove, pagination, and double-tap to follow/unfollow.
    struct ListMembersSection: View {
        @ObservedObject var viewModel: ListDetailViewModel
        @ObservedObject var batchState: ListBatchProgressState
        @Binding var memberSearchQuery: String
        let currentList: BlueskyList
        let account: AppAccount
        let appPassword: String
        let syncSnapshot: () -> Void

        @EnvironmentObject var accountStore: AccountStore
        @EnvironmentObject var container: BlueskyServiceContainerWrapper
        @EnvironmentObject var workspaceStore: ModerationWorkspaceStore
        @EnvironmentObject private var localizationManager: LocalizationManager
        /// At accessibility text sizes the compact one-line row is too cramped; the section falls
        /// back to the taller layout with full badge capsules instead.
        @Environment(\.dynamicTypeSize) private var dynamicTypeSize

        /// Removing members requires the viewer to own the list (`at://<myDid>/…`).
        private var canRemoveMembers: Bool {
            currentList.id.hasPrefix("at://\(account.did)/")
        }

        // MARK: - Member Filter & Internal-List State

        /// Sort/filter chip applied on top of the search query.
        enum MemberFilter: String, CaseIterable, Hashable {
            case newest
            case following
            case followsYou
            case blocked

            var locKey: String {
                switch self {
                case .newest: "list.members.filter.newest"
                case .following: "list.members.filter.following"
                case .followsYou: "list.members.filter.follows_you"
                case .blocked: "list.members.filter.blocked"
                }
            }
        }

        @State private var memberFilter: MemberFilter = .newest

        /// Members passing both the search query and the active sort/filter chip.
        private var displayedMembers: [BlueskyListMember] {
            switch memberFilter {
            case .newest:
                viewModel.filteredMembers
            case .following:
                viewModel.filteredMembers.filter { effectiveViewerState(for: $0)?.isFollowing == true }
            case .followsYou:
                viewModel.filteredMembers.filter { effectiveViewerState(for: $0)?.followsYou == true }
            case .blocked:
                viewModel.filteredMembers.filter { effectiveViewerState(for: $0)?.isBlocking == true }
            }
        }

        // MARK: - Optimistic Follow State

        @State private var pendingFollowActions: Set<String> = []
        @State private var pendingUnfollowActions: Set<String> = []
        /// Follow record URIs captured from successful follow calls (needed for unfollow before next API reload).
        @State private var optimisticFollowRecordURIs: [String: String] = [:]
        /// Member opened from the list; drives navigation to their profile. Taps are handled the
        /// same way as the relationship lists (single tap → profile, double tap → follow toggle)
        /// because a `NavigationLink` combined with a simultaneous tap gesture swallowed taps.
        @State private var selectedMember: BlueskyListMember?

        private func effectiveViewerState(for member: BlueskyListMember) -> BlueskyViewerState? {
            guard var state = member.viewerState else { return nil }
            if pendingFollowActions.contains(member.actor.did) {
                state = BlueskyViewerState(
                    muted: state.muted, blockedBy: state.blockedBy,
                    isBlocking: state.isBlocking, blockingRecordURI: state.blockingRecordURI,
                    isFollowing: true, followingRecordURI: optimisticFollowRecordURIs[member.actor.did] ?? state.followingRecordURI,
                    followsYou: state.followsYou,
                    mutedByListName: state.mutedByListName, blockingByListName: state.blockingByListName
                )
            }
            if pendingUnfollowActions.contains(member.actor.did) {
                state = BlueskyViewerState(
                    muted: state.muted, blockedBy: state.blockedBy,
                    isBlocking: state.isBlocking, blockingRecordURI: state.blockingRecordURI,
                    isFollowing: false, followingRecordURI: nil,
                    followsYou: state.followsYou,
                    mutedByListName: state.mutedByListName, blockingByListName: state.blockingByListName
                )
            }
            return state
        }

        // MARK: - Body

        var body: some View {
            findMembersSection
            membersSection
                .navigationDestination(item: $selectedMember) { member in
                    BlueskyProfileView(member: member, list: currentList)
                }
        }

        @FocusState private var memberFilterFocused: Bool

        private var findMembersSection: some View {
            Section {
                VStack(alignment: .leading, spacing: RulyxSpacing.sm) {
                    HStack(spacing: RulyxSpacing.xs + 1) {
                        Image(systemName: "magnifyingglass")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        TextField(loc("list.members.filter_placeholder"), text: $memberSearchQuery)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .accessibilityLabel(loc("list.members.filter.label"))
                            .focused($memberFilterFocused)
                            .font(.subheadline)
                    }
                    .padding(.horizontal, RulyxSpacing.sm + 2)
                    .padding(.vertical, RulyxSpacing.xs + 1)
                    .frame(minHeight: 40)
                    .background(Color.rulyxInset, in: RoundedRectangle(cornerRadius: RulyxRadius.button, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: RulyxRadius.button, style: .continuous)
                            .strokeBorder(Color.rulyxCardBorder, lineWidth: 1)
                    )

                    if !viewModel.members.isEmpty || !memberSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        VStack(alignment: .leading, spacing: 1) {
                            if !viewModel.members.isEmpty {
                                Text(viewModel.loadedMemberSummary)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            if !memberSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Text(verbatim: loc("list.members.matching").replacingOccurrences(of: "{count}", with: "\(viewModel.filteredMembers.count)"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: RulyxSpacing.xs) {
                            ForEach(MemberFilter.allCases, id: \.self) { filter in
                                RulyxFilterChip(
                                    title: loc(filter.locKey),
                                    isActive: memberFilter == filter
                                ) {
                                    withAnimation(.snappy(duration: 0.2)) {
                                        memberFilter = memberFilter == filter ? .newest : filter
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(loc("list.members.filter_accessibility"))
                }
                .padding(RulyxSpacing.md)
                .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
            } header: {
                RulyxSectionHeader(loc("list.members.find"))
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }

        /// The paginated list of members. Double-tap a row to follow/unfollow.
        private var membersSection: some View {
            Section {
                if viewModel.isLoadingMembers, viewModel.members.isEmpty {
                    LoadingPanel(message: loc("list.members.loading"))
                } else if let errorMsg = viewModel.membersErrorMessage, viewModel.members.isEmpty {
                    RulyxBanner(message: errorMsg, style: .error, actionTitle: loc("actions.retry")) {
                        Task {
                            await viewModel.loadMembers(
                                for: currentList, account: account,
                                appPassword: appPassword, using: container.liveClient
                            )
                        }
                    }
                    .listRowSeparator(.hidden)
                } else if viewModel.members.isEmpty {
                    EmptyStatePanel(title: loc("list.members.no_members"), message: loc("list.members.no_members_desc"))
                } else if displayedMembers.isEmpty {
                    EmptyStatePanel(title: loc("list.members.no_matches"), message: loc("list.members.no_matches_desc"))
                } else {
                    ForEach(displayedMembers) { member in
                        Group {
                            if dynamicTypeSize.isAccessibilitySize {
                                accessibleMemberRow(member)
                            } else {
                                compactMemberRow(member)
                            }
                        }
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                        // Start the separator at the text edge (inset + avatar + gap) instead of
                        // running under the avatar.
                        .alignmentGuide(.listRowSeparatorLeading) { _ in 54 }
                        .contentShape(Rectangle())
                        .accessibilityIdentifier("member-row-\(member.id)")
                        .appHoverLift()
                        .onTapGesture(count: 2) {
                            Task { await toggleFollow(member: member) }
                        }
                        .onTapGesture(count: 1) {
                            selectedMember = member
                        }
                        // Only the list owner can remove members; foreign lists (e.g. reached
                        // from a profile's "Listed on" entries) must not offer swipe-to-remove.
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if canRemoveMembers {
                                Button(role: .destructive) {
                                    Task {
                                        await viewModel.remove(
                                            member: member, account: account,
                                            appPassword: appPassword, using: container.liveClient
                                        )
                                        syncSnapshot()
                                    }
                                } label: {
                                    Label(loc("actions.remove"), systemImage: "person.crop.circle.badge.minus")
                                }
                                .disabled(viewModel.isRemoving(member) || batchState.isPerformingBulkAction)
                                .accessibilityHint(loc("list.members.remove.hint"))
                            }
                        }
                    }

                    if viewModel.isLoadingMoreMembers {
                        HStack(spacing: RulyxSpacing.xs) {
                            ProgressView()
                                .controlSize(.small)
                            Text(loc("list.members.loading_more"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .listRowSeparator(.hidden)
                    } else if viewModel.hasMoreMembers {
                        Button {
                            Task {
                                await viewModel.loadMoreMembersIfNeeded(
                                    currentMember: displayedMembers.last,
                                    list: currentList, account: account,
                                    appPassword: appPassword, using: container.liveClient
                                )
                            }
                        } label: {
                            Text(loc("list.members.load_more_button"))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.skyPrimary)
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(loc("list.members.load_more.label"))
                        .accessibilityHint(loc("list.members.load_more.hint"))
                    }
                }
            } header: {
                RulyxSectionHeader(loc("list.members.title"), count: viewModel.members.isEmpty ? nil : viewModel.members.count)
            }
            .listRowBackground(Color.rulyxCard)
        }

        // MARK: - Member Rows

        /// Compact member row (~44 pt): 28 pt avatar, two-line identity (name + @handle in
        /// caption), follow state as tiny inline glyphs on the handle line and the "added" time
        /// as a tertiary caption on the trailing edge — no second badge line, no capsules.
        private func compactMemberRow(_ member: BlueskyListMember) -> some View {
            CompactActorRow(
                actor: member.actor,
                viewerState: effectiveViewerState(for: member),
                avatarSize: 28,
                trailingText: member.createdAt.map { relativeTimeString(from: $0) }
            )
        }

        /// Pre-compact row kept for accessibility text sizes: larger actor row with a separate
        /// line of full "Following" / "Follows you" badges.
        private func accessibleMemberRow(_ member: BlueskyListMember) -> some View {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .center, spacing: 8) {
                    BlueskyActorRow(actor: member.actor)
                    Spacer(minLength: 0)
                    if let createdAt = member.createdAt {
                        Text(relativeTimeString(from: createdAt))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                memberFollowBadges(member: member)
                    .padding(.leading, 46)
            }
        }

        // MARK: - Follow / Unfollow via Double-Tap

        private func toggleFollow(member: BlueskyListMember) async {
            guard let activeAccount = accountStore.activeAccount,
                  let appPassword = accountStore.appPassword(for: activeAccount)
            else { return }

            let did = member.actor.did
            let isCurrentlyFollowing = pendingFollowActions.contains(did)
                || (member.viewerState?.isFollowing == true && !pendingUnfollowActions.contains(did))

            if isCurrentlyFollowing {
                pendingUnfollowActions.insert(did)
                pendingFollowActions.remove(did)
                guard let recordURI = optimisticFollowRecordURIs[did] ?? member.viewerState?.followingRecordURI else {
                    pendingUnfollowActions.remove(did)
                    return
                }
                do {
                    try await container.social.unfollowActor(recordURI: recordURI, account: activeAccount, appPassword: appPassword)
                    optimisticFollowRecordURIs.removeValue(forKey: did)
                } catch {
                    pendingUnfollowActions.remove(did)
                }
            } else {
                pendingFollowActions.insert(did)
                pendingUnfollowActions.remove(did)
                do {
                    let recordURI = try await container.social.followActor(did: did, account: activeAccount, appPassword: appPassword)
                    optimisticFollowRecordURIs[did] = recordURI
                } catch {
                    pendingFollowActions.remove(did)
                }
            }
        }

        // MARK: - Follow Badges

        @ViewBuilder
        private func memberFollowBadges(member: BlueskyListMember) -> some View {
            if let state = effectiveViewerState(for: member) {
                HStack(spacing: 3) {
                    if state.isFollowing {
                        Text(loc("profile.badge.following"))
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(Color.infoBlue)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.infoBlue.opacity(0.12), in: Capsule())
                    }
                    if state.followsYou {
                        Text(loc("profile.badge.follows_me"))
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(Color.successGreen)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.successGreen.opacity(0.12), in: Capsule())
                    }
                }
            }
        }
    }
}
