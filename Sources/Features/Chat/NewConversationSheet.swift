import SwiftUI

/// Sheet for starting a new chat conversation — search for a user by
/// handle/display name, select them, and create (or get existing) conversation.
struct NewConversationSheet: View {
    @EnvironmentObject var accountStore: AccountStore
    @EnvironmentObject var container: BlueskyServiceContainerWrapper
    @EnvironmentObject var chatStore: ChatStore
    @Environment(\.dismiss) private var dismiss
    @State private var searchQuery = ""
    @State private var searchResults: [BlueskyActor] = []
    @State private var isSearching = false
    @State private var selectedActor: BlueskyActor?
    @State private var isCreating = false

    let onComplete: (ChatConversation?) -> Void
    @EnvironmentObject private var localizationManager: LocalizationManager

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: RulyxSpacing.sm) {
                        Image(systemName: "magnifyingglass")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        TextField(loc("chat.new.search_placeholder"), text: $searchQuery)
                            .font(.subheadline)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .onSubmit { Task { await search() } }
                    }
                    .padding(.vertical, 2)
                }
                .listRowBackground(Color.rulyxCard)

                if isSearching {
                    Section {
                        HStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
                    }
                    .listRowBackground(Color.rulyxCard)
                }

                if !searchResults.isEmpty {
                    Section {
                        ForEach(searchResults) { actor in
                            ActorSearchRow(actor: actor, isSelected: selectedActor?.did == actor.did)
                                .contentShape(Rectangle())
                                .onTapGesture { selectedActor = actor }
                        }
                    } header: {
                        Text(loc("chat.new.results"))
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .textCase(nil)
                    }
                    .listRowBackground(Color.rulyxCard)
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(.compact)
            .scrollContentBackground(.hidden)
            .background(Color.rulyxCanvas)
            .pageTitle(loc("chat.new.title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(loc("actions.cancel")) {
                        dismiss()
                        onComplete(nil)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if let selectedActor {
                        Button(loc("chat.new.start")) {
                            Task { await startConversation(actor: selectedActor) }
                        }
                        .disabled(isCreating)
                    }
                }
            }
        }
    }

    private func search() async {
        guard !searchQuery.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        isSearching = true
        defer { isSearching = false }

        guard let account = accountStore.activeAccount else { return }
        do {
            let pw = accountStore.appPassword(for: account)
            let response = try await container.profile.searchActors(query: searchQuery, account: account, appPassword: pw)
            searchResults = response
        } catch {
            searchResults = []
        }
    }

    private func startConversation(actor: BlueskyActor) async {
        guard let account = accountStore.activeAccount else {
            dismiss()
            onComplete(nil)
            return
        }

        let appPassword = accountStore.appPassword(for: account)
        chatStore.setAccount(account, appPassword: appPassword)
        isCreating = true
        let convo = await chatStore.getOrCreateConvo(memberDID: actor.did)
        isCreating = false
        dismiss()
        onComplete(convo)
    }
}

private struct ActorSearchRow: View {
    let actor: BlueskyActor
    let isSelected: Bool

    var body: some View {
        HStack(spacing: RulyxSpacing.sm + 2) {
            if let url = actor.avatarURL {
                FreshAvatarImage(url: url) {
                    Image(systemName: "person.circle.fill")
                        .resizable()
                        .foregroundStyle(.secondary)
                }
                .frame(width: 36, height: 36)
                .clipShape(Circle())
            } else {
                Image(systemName: "person.circle.fill")
                    .resizable()
                    .frame(width: 36, height: 36)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(actor.displayName ?? actor.handle)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text("@\(actor.handle)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: RulyxSpacing.xxs)

            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.skyPrimary)
            }
        }
        .padding(.vertical, RulyxSpacing.xs - 1)
    }
}
