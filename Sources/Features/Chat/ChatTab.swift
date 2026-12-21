import SwiftUI

/// The Chat tab wrapper — hosts the conversation list and syncs the
/// `ChatStore` account on active-account changes.
struct ChatTab: View {
    @EnvironmentObject var accountStore: AccountStore
    @EnvironmentObject var chatStore: ChatStore
    /// When embedded in the Lookup root, the parent owns the navigation stack.
    var externalPath: Binding<NavigationPath>?

    var body: some View {
        ConversationListView(externalPath: externalPath)
            .environmentObject(chatStore)
            .environmentObject(accountStore)
    }
}

#Preview {
    ChatTab()
        .environmentObject(AccountStore(preview: true))
        .environmentObject(ChatStore(chatService: ChatService(
            requestExecutor: BlueskyRequestExecutor(),
            sessionService: BlueskySessionService(requestExecutor: BlueskyRequestExecutor(), keychain: KeychainService())
        )))
}
