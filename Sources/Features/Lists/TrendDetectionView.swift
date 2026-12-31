import SwiftUI

/// Scans the active account's followers for "trend" signals (new accounts,
/// suspicious patterns) and lists them for review.
struct TrendDetectionView: View {
    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var container: BlueskyServiceContainerWrapper
    @EnvironmentObject private var localizationManager: LocalizationManager
    @State private var flaggedAccounts: [(BlueskyActor, String)] = [] // (actor, reason)
    @State private var isLoading = false

    var body: some View {
        ZStack {
            Color.rulyxCanvas
                .ignoresSafeArea()

            List {
                if isLoading {
                    VStack(spacing: 0) {
                        SkeletonRow()
                        SkeletonRow()
                        SkeletonRow()
                    }
                    .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }

                if flaggedAccounts.isEmpty, !isLoading {
                    EmptyStatePanel(
                        title: loc("trend.no_trends"),
                        message: loc("trend.no_trends_desc"),
                        systemImage: "chart.line.flatten.circle"
                    )
                    .listRowInsets(EdgeInsets(top: 24, leading: 16, bottom: 16, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }

                ForEach(flaggedAccounts.indices, id: \.self) { index in
                    let (actor, reason) = flaggedAccounts[index]
                    NavigationLink {
                        BlueskyProfileView(member: BlueskyListMember(recordURI: "trend:\(actor.did)", actor: actor), list: nil)
                            .environmentObject(accountStore)
                    } label: {
                        HStack(spacing: RulyxSpacing.sm) {
                            RulyxIconTile(systemImage: "person.crop.circle.badge.questionmark", tint: .warningOrange, size: 28)

                            VStack(alignment: .leading, spacing: 1) {
                                Text(actor.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(actor.handle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Text(reason)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Color.warningOrange)
                                    .lineLimit(1)
                            }

                            Spacer(minLength: RulyxSpacing.xxs)

                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .flipsForRightToLeftLayoutDirection(true)
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                        .padding(.horizontal, RulyxSpacing.md)
                        .padding(.vertical, 10)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                        .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 3, leading: 16, bottom: 3, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.clear)
        }
        .pageTitle(loc("trend.title"))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(loc("trend.scan")) { Task { await scan() } }.disabled(isLoading)
            }
        }
        .task { await scan() }
    }

    private func scan() async {
        guard let account = accountStore.activeAccount,
              let appPassword = accountStore.appPassword(for: account) else { return }
        isLoading = true
        flaggedAccounts = []
        let did = account.did ?? account.handle

        do {
            let followers = try await container.profile.fetchFollowers(actor: did, account: account, appPassword: appPassword)
            for actor in followers {
                var reasons: [String] = []
                if actor.isNew {
                    reasons.append(loc("trend.new_account"))
                }
                if !reasons.isEmpty {
                    flaggedAccounts.append((actor, reasons.joined(separator: " · ")))
                }
            }
            flaggedAccounts.sort { $0.0.createdAt ?? .distantPast > $1.0.createdAt ?? .distantPast }
        } catch {
            // Silent fail — data just won't load
        }
        isLoading = false
    }
}

#Preview {
    NavigationStack { TrendDetectionView().environmentObject(AccountStore(preview: true)).environmentObject(PreviewBlueskyClient()) }
}
