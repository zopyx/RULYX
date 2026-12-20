import SwiftUI

/// Thin wrapper that delegates to `ListsView` for the Moderation tab.
struct ModerationSplitView: View {
    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var workspaceStore: ModerationWorkspaceStore
    @EnvironmentObject private var localizationManager: LocalizationManager

    var body: some View {
        ListsView()
            .environmentObject(accountStore)
            .environmentObject(workspaceStore)
            .environmentObject(localizationManager)
    }
}

#Preview {
    ModerationSplitView()
        .environmentObject(AccountStore(preview: true))
        .environmentObject(PreviewBlueskyClient())
        .environmentObject(ModerationWorkspaceStore(preview: true))
        .environmentObject(LocalizationManager.shared)
}
