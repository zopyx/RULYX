import Observation
import SwiftUI

// MARK: - TimelineTab

struct TimelineTab: View {
    @EnvironmentObject var accountStore: AccountStore
    @EnvironmentObject var container: BlueskyServiceContainerWrapper
    @EnvironmentObject var workspaceStore: ModerationWorkspaceStore
    @EnvironmentObject var mutedWordsStore: MutedWordsStore
    @EnvironmentObject var analyticsStore: AnalyticsStore
    @State private var viewModel = FeedTimelineViewModel()
    @State private var navigationPath = NavigationPath()
    /// When embedded in the Lookup root, the parent owns the navigation stack;
    /// timeline pushes then go through this shared path.
    var externalPath: Binding<NavigationPath>?

    private var activePath: Binding<NavigationPath> {
        externalPath ?? $navigationPath
    }

    // MARK: - Body

    var body: some View {
        Group {
            if externalPath == nil {
                NavigationStack(path: activePath) {
                    timelineContent
                }
            } else {
                timelineContent
            }
        }
        .onAppear {
            syncFeedStore()
        }
        .onChange(of: accountStore.activeAccount?.did) { _, _ in
            viewModel.prepareForAccountChange()
            syncFeedStore()
        }
    }

    private var timelineContent: some View {
        FeedTimelineView(viewModel: viewModel, navigationPath: activePath)
            .environmentObject(accountStore)
            .environmentObject(workspaceStore)
            .environmentObject(mutedWordsStore)
            .environmentObject(analyticsStore)
            .navigationDestination(for: TimelineRoute.self) { route in
                switch route {
                case let .thread(postURI):
                    ThreadView(postURI: postURI)
                        .environmentObject(accountStore)
                        .environmentObject(workspaceStore)
                        .environmentObject(mutedWordsStore)
                        .environmentObject(analyticsStore)
                }
            }
    }

    /// Ensures the feed store uses the current active account's DID.
    private func syncFeedStore() {
        guard let account = accountStore.activeAccount else { return }
        viewModel.feedStore.setAccount(did: account.did)
    }
}

#Preview {
    TimelineTab()
        .environmentObject(AccountStore(preview: true))
        .environmentObject(PreviewBlueskyClient())
}
