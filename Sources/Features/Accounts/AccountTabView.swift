import SwiftUI

/// The Accounts tab — manage saved Bluesky accounts, switch active account,
/// set preferred search account, edit account labels, and import/export
/// accounts as JSON.
struct AccountTabView: View {
    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var container: BlueskyServiceContainerWrapper
    @EnvironmentObject private var workspaceStore: ModerationWorkspaceStore
    @EnvironmentObject private var localizationManager: LocalizationManager
    @State private var isPresentingAddAccount = false
    @State private var editingLabelAccount: AppAccount?
    @State private var editLabelText = ""
    @State private var editMode: EditMode = .inactive
    @State private var switchingAccountID: AppAccount.ID?
    @State private var showPreferredSearchInfo = false
    @State private var showImportPicker = false
    @State private var exportFileURL: URL?
    @State private var importError: String?
    @State private var importSuccess: String?

    // MARK: - Body

    var body: some View {
        NavigationStack {
            List {
                if accountStore.accounts.isEmpty {
                    emptyState
                        .listRowInsets(EdgeInsets(top: 24, leading: 16, bottom: 16, trailing: 16))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                } else {
                    savedHeaderRow
                        .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 2, trailing: 12))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)

                    accountRows

                    savedFooterRow
                        .listRowInsets(EdgeInsets(top: 2, leading: 20, bottom: 4, trailing: 20))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)

                    preferredHeaderRow
                        .listRowInsets(EdgeInsets(top: 16, leading: 20, bottom: 2, trailing: 20))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)

                    preferredSearchCard
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 12, trailing: 16))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.rulyxCanvas)
            .pageTitle(loc("account.manage.title"))
            .navigationBarBackButtonHidden(true)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            Task { await exportAccounts() }
                        } label: {
                            Label(loc("account.export"), systemImage: "square.and.arrow.up")
                        }
                        .disabled(accountStore.accounts.isEmpty)

                        Button {
                            presentImportPicker()
                        } label: {
                            Label(loc("account.import"), systemImage: "square.and.arrow.down")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel(loc("account.manage.more"))
                }
            }
            .task {
                await accountStore.refreshAccountProfiles(using: container.profile)
            }
            .environment(\.editMode, $editMode)
            .sheet(isPresented: $isPresentingAddAccount) {
                AddAccountView()
                    .environmentObject(accountStore)
            }
            .alert(Text(loc: "account.manage.title"), isPresented: .constant(accountStore.errorMessage != nil), actions: {
                Button(loc("actions.ok")) {
                    accountStore.errorMessage = nil
                }
            }, message: {
                Text(accountStore.errorMessage ?? "")
            })
            .sheet(isPresented: $showPreferredSearchInfo) {
                NavigationStack {
                    ZStack {
                        Color.rulyxCanvas.ignoresSafeArea()
                        ScrollView {
                            VStack(alignment: .leading, spacing: RulyxSpacing.sm) {
                                Text(loc: "account.preferred_search.info.p1")
                                    .font(.subheadline)
                                Text(loc: "account.preferred_search.info.p2")
                                    .font(.subheadline)
                                Text(loc: "account.preferred_search.info.p3")
                                    .font(.subheadline)
                            }
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(RulyxSpacing.md)
                            .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
                            .padding(16)
                        }
                    }
                    .pageTitle(Text(loc: "account.preferred_search.info.title"))
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            ToolbarCloseButton(action: { showPreferredSearchInfo = false })
                        }
                    }
                }
            }
            .sheet(item: $editingLabelAccount) { account in
                NavigationStack {
                    List {
                        labelEditorSection(account: account)
                            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)

                        labelSuggestionsSection
                            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .background(Color.rulyxCanvas)
                    .pageTitle(loc("account.edit_label.title"))
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(loc("account.edit_label.save")) {
                                accountStore.setLabel(for: account, label: editLabelText)
                                editingLabelAccount = nil
                            }
                        }
                        ToolbarItem(placement: .cancellationAction) {
                            Button(loc("account.edit_label.cancel")) { editingLabelAccount = nil }
                        }
                    }
                }
                .presentationDetents([.medium])
            }
            .fileImporter(
                isPresented: $showImportPicker,
                allowedContentTypes: [.json]
            ) { result in
                handleImport(result)
            }
            .sheet(isPresented: .init(get: { exportFileURL != nil }, set: {
                if !$0 {
                    exportFileURL = nil
                }
            })) {
                if let url = exportFileURL {
                    ShareSheet(activityItems: [url])
                }
            }
            .alert(loc("account.import.error"), isPresented: .constant(importError != nil)) {
                Button(loc("actions.ok")) { importError = nil }
            } message: {
                Text(importError ?? "")
            }
            .alert(loc("account.import.success"), isPresented: .constant(importSuccess != nil)) {
                Button(loc("actions.ok")) { importSuccess = nil }
            } message: {
                Text(importSuccess ?? "")
            }
        }
    }

    // MARK: - Empty State

    /// Shown when no account is saved yet — the Add Account button stays visible and tappable.
    private var emptyState: some View {
        VStack(spacing: RulyxSpacing.md) {
            RulyxIconTile(systemImage: "person.crop.circle.badge.plus", tint: .skyPrimary, size: 52)

            VStack(spacing: RulyxSpacing.xxs) {
                Text(loc("account.no_accounts.title"))
                    .font(.headline.weight(.semibold))
                    .multilineTextAlignment(.center)
                Text(loc("account.no_accounts.desc"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: RulyxSpacing.sm) {
                Button {
                    isPresentingAddAccount = true
                } label: {
                    Label(loc("account.manage.add"), systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.rulyxPrimary)
                .accessibilityIdentifier("account-add-first")

                Button {
                    presentImportPicker()
                } label: {
                    Label(loc("account.import"), systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.rulyxSecondary)
            }
            .frame(maxWidth: 320)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Section Headers

    private var savedHeaderRow: some View {
        HStack(spacing: RulyxSpacing.sm) {
            Text(loc("account.manage.saved"))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer()
            Button(editMode.isEditing ? loc("actions.done") : loc("account.manage.edit")) {
                withAnimation {
                    editMode = editMode.isEditing ? .inactive : .active
                }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color.skyPrimary)
            .buttonStyle(.plain)
            .frame(minHeight: 44)
            .contentShape(Rectangle())

            Button {
                isPresentingAddAccount = true
            } label: {
                Image(systemName: "plus")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.skyPrimary)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(loc("account.manage.add"))
        }
    }

    private var savedFooterRow: some View {
        HStack(spacing: 6) {
            Spacer(minLength: 0)
            Button {
                Task { await exportAccounts() }
            } label: {
                Text(loc("account.export"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)

            Text("·")
                .font(.caption2)
                .foregroundStyle(.secondary)

            Button {
                presentImportPicker()
            } label: {
                Text(loc("account.import"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
    }

    private var preferredHeaderRow: some View {
        HStack(spacing: RulyxSpacing.xxs) {
            Text(loc("account.preferred_search.section"))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
            HelpInfoButton(
                action: { showPreferredSearchInfo = true },
                accessibilityLabel: loc("account.preferred_search.info.hint")
            )
            Spacer(minLength: 0)
        }
    }

    private var preferredSearchCard: some View {
        VStack(spacing: 0) {
            Menu {
                ForEach(accountStore.accounts) { account in
                    Button {
                        accountStore.preferredSearchAccountID = account.id
                    } label: {
                        HStack {
                            AccountRowView(
                                account: account,
                                isActive: account.id == accountStore.activeAccountID,
                                isDeactivated: accountStore.isDeactivated(account)
                            )
                            if account.id == accountStore.preferredSearchAccountID {
                                Spacer()
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: RulyxSpacing.xs) {
                    preferredSearchRow
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, RulyxSpacing.md)
                .padding(.vertical, 10)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Rectangle()
                .fill(Color.rulyxSeparator)
                .frame(height: 1)
                .padding(.leading, RulyxSpacing.md)

            Text(loc: "account.preferred_search.hint")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, RulyxSpacing.md)
                .padding(.vertical, RulyxSpacing.sm)
        }
        .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
    }

    // MARK: - Label Editor Sections

    private func labelEditorSection(account: AppAccount) -> some View {
        VStack(alignment: .leading, spacing: RulyxSpacing.xs) {
            Text(loc("account.edit_label.section"))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                TextField(loc("account.edit_label.placeholder"), text: $editLabelText)
                    .textInputAutocapitalization(.never)
                    .font(.subheadline)
                    .padding(.horizontal, RulyxSpacing.md)
                    .padding(.vertical, 10)
                    .frame(minHeight: 44)

                Rectangle()
                    .fill(Color.rulyxSeparator)
                    .frame(height: 1)
                    .padding(.leading, RulyxSpacing.md)

                Button(loc("account.edit_label.clear"), role: .destructive) {
                    accountStore.setLabel(for: account, label: nil)
                    editingLabelAccount = nil
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.errorRed)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.horizontal, RulyxSpacing.md)
                .contentShape(Rectangle())
            }
            .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
        }
    }

    private var labelSuggestionsSection: some View {
        VStack(alignment: .leading, spacing: RulyxSpacing.xs) {
            Text(loc("account.edit_label.suggestions"))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                ForEach(["Work", "Personal", "Community", "Testing"], id: \.self) { option in
                    Button {
                        editLabelText = option
                    } label: {
                        HStack {
                            Text(loc: "account.edit_label.\(option.lowercased())")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Spacer()
                            if editLabelText == option {
                                Image(systemName: "checkmark")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.skyPrimary)
                            }
                        }
                        .padding(.horizontal, RulyxSpacing.md)
                        .padding(.vertical, 10)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if option != "Testing" {
                        Rectangle()
                            .fill(Color.rulyxSeparator)
                            .frame(height: 1)
                            .padding(.leading, RulyxSpacing.md)
                    }
                }
            }
            .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
        }
    }

    // MARK: - Import / Export

    private func presentImportPicker() {
        Task {
            guard await AppLockManager.shared.authenticateSensitive() else { return }
            showImportPicker = true
        }
    }

    private func exportAccounts() async {
        guard await AppLockManager.shared.authenticateSensitive() else { return }
        var entries: [[String: String]] = []
        for account in accountStore.accounts {
            let password = accountStore.appPassword(for: account) ?? ""
            var entry: [String: String] = [
                "handle": account.handle,
                "displayName": account.displayName,
                "appPassword": password,
            ]
            if let entryway = account.entrywayURL?.host {
                entry["entrywayURL"] = entryway
            }
            entries.append(entry)
        }

        do {
            let data = try JSONSerialization.data(withJSONObject: entries, options: [.prettyPrinted, .sortedKeys])
            let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("bluesky_accounts.json")
            try data.write(to: tempURL, options: .atomic)
            exportFileURL = tempURL
        } catch {
            importError = error.localizedDescription
        }
    }

    private func handleImport(_ result: Result<URL, Error>) {
        switch result {
        case let .success(url):
            do {
                guard url.startAccessingSecurityScopedResource() else {
                    importError = loc("account.import.access_error")
                    return
                }
                defer { url.stopAccessingSecurityScopedResource() }
                let data = try Data(contentsOf: url)
                guard let entries = try JSONSerialization.jsonObject(with: data) as? [[String: String]] else {
                    importError = loc("account.import.invalid_format")
                    return
                }
                Task {
                    var added = 0
                    var skipped = 0
                    for entry in entries {
                        guard let handle = entry["handle"], !handle.isEmpty,
                              let password = entry["appPassword"], !password.isEmpty
                        else {
                            skipped += 1
                            continue
                        }
                        let entrywayHost = entry["entrywayURL"]
                        let entrywayURL = entrywayHost.flatMap { URL(string: "https://\($0)") }
                        let result = await accountStore.addAccount(
                            handle: handle,
                            appPassword: password,
                            entrywayURL: entrywayURL,
                            client: container.authenticating
                        )
                        if result == .success {
                            added += 1
                        } else {
                            skipped += 1
                        }
                    }
                    if added > 0 {
                        importSuccess = loc("account.import.count").replacingOccurrences(of: "{n}", with: "\(added)")
                    }
                    if skipped > 0 {
                        importError = loc("account.import.skipped").replacingOccurrences(of: "{n}", with: "\(skipped)")
                    }
                }
            } catch {
                importError = error.localizedDescription
            }
        case let .failure(error):
            importError = error.localizedDescription
        }
    }

    // MARK: - Helpers

    @ViewBuilder
    private var preferredSearchRow: some View {
        if let prefID = accountStore.preferredSearchAccountID,
           let prefAccount = accountStore.accounts.first(where: { $0.id == prefID })
        {
            AccountRowView(
                account: prefAccount,
                isActive: prefAccount.id == accountStore.activeAccountID,
                isDeactivated: accountStore.isDeactivated(prefAccount)
            )
        } else if let first = accountStore.accounts.first {
            AccountRowView(
                account: first,
                isActive: first.id == accountStore.activeAccountID,
                isDeactivated: accountStore.isDeactivated(first)
            )
        }
    }

    // MARK: - Account Rows

    /// The saved-account rows. Reordering uses `onMove` (edit mode), which is the only reorder
    /// path available to this project: CI builds with Xcode 26.6, whose SDK has no iOS 27
    /// `reorderable()`/`reorderContainer` — those symbols do not exist there at all, so an
    /// `if #available(iOS 27, *)` guard cannot make them compile.
    private var accountRows: some View {
        ForEach(accountStore.accounts) { account in
            accountRow(account)
        }
        .onMove(perform: accountStore.moveAccount)
        .onDelete(perform: deleteAccounts)
    }

    private func accountRow(_ account: AppAccount) -> some View {
        Button {
            switchToAccount(account)
        } label: {
            HStack(spacing: RulyxSpacing.sm) {
                AccountRowView(
                    account: account,
                    isActive: account.id == accountStore.activeAccountID,
                    isDeactivated: accountStore.isDeactivated(account)
                )
                if switchingAccountID == account.id {
                    Spacer(minLength: 0)
                    ProgressView()
                        .controlSize(.small)
                }
            }
            .padding(.horizontal, RulyxSpacing.md)
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
        }
        .buttonStyle(.plain)
        .disabled(switchingAccountID != nil)
        .accessibilityHint(loc("account.switch_tab.hint"))
        .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 2, trailing: 16))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    private func deleteAccounts(_ indexSet: IndexSet) {
        for index in indexSet {
            let account = accountStore.accounts[index]
            accountStore.removeAccount(account, client: container.authenticating)
        }
    }

    private func switchToAccount(_ account: AppAccount) {
        switchingAccountID = account.id
        workspaceStore.returnToModerationRoot()
        let generator = Haptics.preparedImpact(.rigid)
        Task { @MainActor in
            await accountStore.switchAccount(to: account, using: container.liveClient)
            generator.impactOccurred()
            switchingAccountID = nil
        }
    }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context _: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_: UIActivityViewController, context _: Context) {}
}

#Preview {
    AccountTabView()
        .environmentObject(AccountStore(preview: true))
        .environmentObject(PreviewBlueskyClient())
        .environmentObject(ModerationWorkspaceStore(preview: true))
}
