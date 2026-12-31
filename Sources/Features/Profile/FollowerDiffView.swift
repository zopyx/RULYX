import SwiftUI

// MARK: - FollowerDiffView

struct FollowerDiffView: View {
    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var container: BlueskyServiceContainerWrapper
    @EnvironmentObject private var localizationManager: LocalizationManager
    @State private var followers: [BlueskyActor] = []
    @State private var previousFollowers: [BlueskyActor] = []
    @State private var isLoading = false
    @State private var statusMessage: String?
    @State private var statusIsError = false

    // MARK: - Computed properties

    private var newFollowers: [BlueskyActor] {
        let prev = Set(previousFollowers.map(\.did))
        return followers.filter { !prev.contains($0.did) }
    }

    private var unfollowed: [BlueskyActor] {
        let curr = Set(followers.map(\.did))
        return previousFollowers.filter { !curr.contains($0.did) }
    }

    // MARK: - Body

    var body: some View {
        List {
            if isLoading {
                Section {
                    SkeletonRow()
                    SkeletonRow()
                    SkeletonRow()
                }
            }

            if !newFollowers.isEmpty {
                Section {
                    ForEach(newFollowers) { actor in
                        RulyxListRow(
                            title: actor.handle,
                            systemImage: "person.fill.badge.plus",
                            tint: .successGreen,
                            showsChevron: false
                        )
                    }
                } header: {
                    RulyxSectionHeader(
                        loc("follower_diff.new").replacingOccurrences(of: "{count}", with: "\(newFollowers.count)")
                    )
                }
            }

            if !unfollowed.isEmpty {
                Section {
                    ForEach(unfollowed) { actor in
                        RulyxListRow(
                            title: actor.handle,
                            systemImage: "person.fill.badge.minus",
                            tint: .errorRed,
                            showsChevron: false
                        )
                    }
                } header: {
                    RulyxSectionHeader(
                        loc("follower_diff.unfollowed").replacingOccurrences(of: "{count}", with: "\(unfollowed.count)")
                    )
                }
            }

            if !isLoading, newFollowers.isEmpty, unfollowed.isEmpty, !followers.isEmpty {
                EmptyStatePanel(
                    title: loc("follower_diff.no_changes"),
                    message: loc("follower_diff.no_changes_desc"),
                    systemImage: "person.3"
                )
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }

            if let statusMessage {
                RulyxBanner(message: statusMessage, style: statusIsError ? .error : .info)
                    .listRowInsets(EdgeInsets(top: RulyxSpacing.xs, leading: 0, bottom: RulyxSpacing.xs, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.rulyxCanvas)
        .pageTitle(Text(loc("follower_diff.title")))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(loc("follower_diff.refresh")) { Task { await load() } }
                    .disabled(isLoading)
                    .accessibilityHint(loc("follower_diff.refresh.hint"))
            }
        }
        .task(id: accountStore.activeAccountID) { await load() }
    }

    /// Fetches followers, saves as new baseline, and computes diff from cached data.
    private func load() async {
        guard let account = accountStore.activeAccount,
              let appPassword = accountStore.appPassword(for: account) else { return }
        isLoading = true
        statusMessage = nil
        statusIsError = false
        let did = account.did ?? account.handle

        let cacheKey = "followers_diff_\(did)"
        previousFollowers = await RelationshipCache.loadAsync(forKey: cacheKey)

        do {
            followers = try await container.profile.fetchFollowers(actor: did, account: account, appPassword: appPassword)
            await RelationshipCache.saveAsync(followers, forKey: cacheKey)
            statusMessage = previousFollowers.isEmpty ? loc("follower_diff.baseline") : nil
        } catch {
            if !previousFollowers.isEmpty {
                followers = previousFollowers
            }
            statusMessage = AppError.userMessage(from: error)
            statusIsError = true
        }
        isLoading = false
    }
}

#Preview {
    NavigationStack { FollowerDiffView().environmentObject(AccountStore(preview: true)).environmentObject(PreviewBlueskyClient()) }
}
