import SwiftUI

// MARK: - LookupView

/// The Lookup root — one read surface for investigating accounts, posts,
/// timelines and chats. Scopes share a single navigation stack so pushes
/// (threads, conversations) behave identically regardless of scope.
struct LookupView: View {
    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var workspaceStore: ModerationWorkspaceStore
    @EnvironmentObject private var localizationManager: LocalizationManager

    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                scopeChips
                Divider()
                    .opacity(0.5)
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    AccountLensChip()
                }
                ToolbarItem(placement: .principal) {
                    Text(loc("lookup.title"))
                        .font(.system(size: 17, weight: .semibold))
                }
            }
            .onChange(of: workspaceStore.lookupScope) { _, _ in
                path = NavigationPath()
            }
        }
    }

    // MARK: - Scope Chips

    private var scopeChips: some View {
        HStack(spacing: 8) {
            ForEach(LookupScope.allCases, id: \.self) { scope in
                scopeChip(for: scope)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private func scopeChip(for scope: LookupScope) -> some View {
        let isSelected = workspaceStore.lookupScope == scope
        return Button {
            Haptics.selection()
            workspaceStore.lookupScope = scope
        } label: {
            Text(loc("lookup.scope.\(scope.rawValue)"))
                .font(.footnote.weight(.semibold))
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
        .accessibilityIdentifier("lookup-scope-\(scope.rawValue)")
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        switch workspaceStore.lookupScope {
        case .search:
            CustomSearchView(titleOverride: loc("lookup.title"))
        case .timeline:
            TimelineTab(externalPath: $path)
        case .chat:
            ChatTab(externalPath: $path)
        }
    }
}

#Preview {
    LookupView()
        .environmentObject(AccountStore(preview: true))
        .environmentObject(PreviewBlueskyClient())
        .environmentObject(ModerationWorkspaceStore(preview: true))
        .environmentObject(LocalizationManager.shared)
        .environmentObject(MutedWordsStore())
        .environmentObject(AnalyticsStore())
        .environmentObject(InternalListStore())
        .environmentObject(ChatStore(chatService: ChatService(
            requestExecutor: BlueskyRequestExecutor(),
            sessionService: BlueskySessionService(requestExecutor: BlueskyRequestExecutor(), keychain: KeychainService())
        )))
}
