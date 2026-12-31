import SwiftUI

/// Compares the follower/following relationships between two accounts,
/// showing mutual followers, mutual following, and whether each follows the other.
struct NetworkGraphView: View {
    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var container: BlueskyServiceContainerWrapper
    @EnvironmentObject private var localizationManager: LocalizationManager
    @State private var accountA: BlueskyActor?
    @State private var accountB: BlueskyActor?
    @State private var aFollowers: Set<String> = []
    @State private var aFollowing: Set<String> = []
    @State private var bFollowers: Set<String> = []
    @State private var bFollowing: Set<String> = []
    @State private var isLoading = false
    @State private var statusMessage: String?
    @State private var searchQueryA = ""
    @State private var searchQueryB = ""
    @State private var searchResultsA: [BlueskyActor] = []
    @State private var searchResultsB: [BlueskyActor] = []

    // MARK: - Computed properties

    private var mutualFollowers: [String] {
        Array(aFollowers.intersection(bFollowers)).sorted()
    }

    private var mutualFollowing: [String] {
        Array(aFollowing.intersection(bFollowing)).sorted()
    }

    private var aFollowsB: Bool {
        aFollowing.contains(accountB?.did ?? "")
    }

    private var bFollowsA: Bool {
        bFollowing.contains(accountA?.did ?? "")
    }

    var body: some View {
        List {
            Section {
                SearchField(query: $searchQueryA, results: $searchResultsA, onSelect: { actor in
                    accountA = actor
                    searchQueryA = actor.handle
                }, accountStore: accountStore, blueskyClient: container.liveClient)
                if let a = accountA {
                    HStack(spacing: RulyxSpacing.sm) {
                        RulyxIconTile(systemImage: "person.fill", tint: .skyPrimary, size: 26)
                        Text(a.handle)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                RulyxSectionHeader(loc("network.account_a"))
            }

            Section {
                SearchField(query: $searchQueryB, results: $searchResultsB, onSelect: { actor in
                    accountB = actor
                    searchQueryB = actor.handle
                }, accountStore: accountStore, blueskyClient: container.liveClient)
                if let b = accountB {
                    HStack(spacing: RulyxSpacing.sm) {
                        RulyxIconTile(systemImage: "person.fill", tint: .skyPrimary, size: 26)
                        Text(b.handle)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                RulyxSectionHeader(loc("network.account_b"))
            }

            if let a = accountA, let b = accountB {
                Section {
                    compactStatRow(loc("network.mutual_followers"), value: "\(mutualFollowers.count)")
                    compactStatRow(loc("network.mutual_following"), value: "\(mutualFollowing.count)")
                    compactStatRow(
                        String.localized("network.follows_relationship", replacements: ["handle1": a.handle, "handle2": b.handle]),
                        value: aFollowsB ? loc("network.yes") : loc("network.no")
                    )
                    compactStatRow(
                        String.localized("network.follows_relationship", replacements: ["handle1": b.handle, "handle2": a.handle]),
                        value: bFollowsA ? loc("network.yes") : loc("network.no")
                    )
                } header: {
                    RulyxSectionHeader(loc("network.overlap"))
                }

                if !mutualFollowers.isEmpty {
                    Section {
                        ForEach(mutualFollowers.prefix(20), id: \.self) { did in
                            Text(did)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        if mutualFollowers.count > 20 {
                            Text(verbatim: loc("network.more_count").replacingOccurrences(of: "{count}", with: "\(mutualFollowers.count - 20)"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } header: {
                        RulyxSectionHeader(loc("network.following_both"))
                    }
                }
            }

            Section {
                Button {
                    Task { await analyze() }
                } label: {
                    HStack(spacing: RulyxSpacing.xxs) {
                        Spacer()
                        Image(systemName: "point.3.connected.trianglepath.dotted")
                        Text(loc("network.analyze"))
                        Spacer()
                    }
                }
                .buttonStyle(.rulyxPrimary)
                .disabled(accountA == nil || accountB == nil || isLoading)
                .accessibilityHint(loc("network.analyze.hint"))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: RulyxSpacing.xs, leading: 0, bottom: RulyxSpacing.xs, trailing: 0))
            }

            if isLoading {
                Section {
                    SkeletonRow()
                    SkeletonRow()
                    SkeletonRow()
                }
            }

            if let statusMessage {
                RulyxBanner(message: statusMessage, style: .error)
                    .listRowInsets(EdgeInsets(top: RulyxSpacing.xs, leading: 0, bottom: RulyxSpacing.xs, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.rulyxCanvas)
        .pageTitle(loc("network.title"))
    }

    /// Dense label/value row: label on the left, monospaced value on the right.
    private func compactStatRow(_ label: String, value: String) -> some View {
        HStack(spacing: RulyxSpacing.sm) {
            Text(label)
                .font(.subheadline)
                .lineLimit(2)
            Spacer(minLength: RulyxSpacing.sm)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 1)
    }

    private func analyze() async {
        guard let account = accountStore.activeAccount,
              let appPassword = accountStore.appPassword(for: account),
              let a = accountA, let b = accountB else { return }
        isLoading = true
        statusMessage = nil

        do {
            async let aFol = container.profile.fetchFollowers(actor: a.did, account: account, appPassword: appPassword)
            async let aFing = container.profile.fetchFollowing(actor: a.did, account: account, appPassword: appPassword)
            async let bFol = container.profile.fetchFollowers(actor: b.did, account: account, appPassword: appPassword)
            async let bFing = container.profile.fetchFollowing(actor: b.did, account: account, appPassword: appPassword)
            let (af, afg, bf, bfg) = try await (aFol, aFing, bFol, bFing)
            aFollowers = Set(af.map(\.did))
            aFollowing = Set(afg.map(\.did))
            bFollowers = Set(bf.map(\.did))
            bFollowing = Set(bfg.map(\.did))
        } catch {
            statusMessage = AppError.userMessage(from: error)
        }
        isLoading = false
    }
}

private struct SearchField: View {
    @Binding var query: String
    @Binding var results: [BlueskyActor]
    let onSelect: (BlueskyActor) -> Void
    let accountStore: AccountStore
    let blueskyClient: LiveBlueskyClient

    var body: some View {
        TextField(loc("network.search_placeholder"), text: $query)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .task(id: query) {
                guard query.count >= 2 else { results = []
                    return
                }
                try? await Task.sleep(for: .milliseconds(300))
                guard let account = accountStore.activeAccount,
                      let appPassword = accountStore.appPassword(for: account) else { return }
                if let actors = try? await blueskyClient.searchActors(query: query, account: account, appPassword: appPassword) {
                    results = actors
                }
            }

        if !results.isEmpty {
            ForEach(results.prefix(5)) { actor in
                Button { onSelect(actor)
                    results = []
                } label: {
                    RulyxListRow(
                        title: actor.handle,
                        systemImage: "person",
                        showsChevron: false
                    )
                }
                .buttonStyle(.plain)
                .accessibilityHint(loc("network.select.hint"))
            }
        }
    }
}

#Preview {
    NavigationStack { NetworkGraphView().environmentObject(AccountStore(preview: true)).environmentObject(PreviewBlueskyClient()) }
}
