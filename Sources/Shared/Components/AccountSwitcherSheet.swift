import SwiftUI
import UIKit

// MARK: - AccountSwitcherSheet

/// Full account management sheet — lists all saved accounts with active/switch/edit/delete actions.
/// Includes drag-to-reorder, swipe-to-delete, label editing, and an add-account entry point.
struct AccountSwitcherSheet: View {
    /// Controls whether the sheet is presented.
    @Binding var isPresented: Bool
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var container: BlueskyServiceContainerWrapper
    @EnvironmentObject private var workspaceStore: ModerationWorkspaceStore
    @EnvironmentObject private var localizationManager: LocalizationManager
    @State private var isPresentingAddAccount = false
    @State private var editingLabelAccount: AppAccount?
    @State private var editLabelText = ""
    @State private var switchingAccountID: AppAccount.ID?
    @State private var editMode: EditMode = .inactive
    @State private var showAccountHelp = false

    // MARK: - Body

    var body: some View {
        NavigationStack {
            List {
                if accountStore.accounts.isEmpty {
                    EmptyStatePanel(
                        title: loc("account.no_accounts.title"),
                        message: loc("account.no_accounts.desc"),
                        systemImage: "person.crop.circle.badge.plus"
                    )
                    .listRowInsets(EdgeInsets(top: 24, leading: 16, bottom: 16, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                } else {
                    HStack(spacing: RulyxSpacing.xxs) {
                        Text(loc("account.manage.saved"))
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                        HelpInfoButton(action: { showAccountHelp = true }, accessibilityLabel: loc("account.manage.saved"))
                        Spacer(minLength: 0)
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 2, trailing: 20))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)

                    ForEach(accountStore.accounts) { account in
                        Button {
                            switchAccount(to: account)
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
                        .accessibilityHint("Switches the active account to \(account.label ?? account.handle)")
                        .contextMenu {
                            Button(role: .destructive) {
                                accountStore.removeAccount(account, client: container.authenticating)
                            } label: {
                                Label(loc("account.remove"), systemImage: "trash")
                            }
                            .accessibilityHint("Permanently removes this saved account")

                            Button {
                                editLabelText = account.label ?? ""
                                editingLabelAccount = account
                            } label: {
                                Label(loc("account.edit_label"), systemImage: "tag")
                            }
                            .accessibilityHint("Sets a custom label to help identify this account")
                        }
                        .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 2, trailing: 16))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                    }
                    .onMove(perform: accountStore.moveAccount)
                    .onDelete { indexSet in
                        for index in indexSet {
                            let account = accountStore.accounts[index]
                            accountStore.removeAccount(account, client: container.authenticating)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.rulyxCanvas)
            .pageTitle(loc("account.manage.title"))
            .task {
                await accountStore.refreshAccountProfiles(using: container.profile)
            }
            .environment(\.editMode, $editMode)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(editMode.isEditing ? loc("actions.done") : loc("account.manage.edit")) {
                        withAnimation {
                            editMode = editMode.isEditing ? .inactive : .active
                        }
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isPresentingAddAccount = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel(loc("account.manage.add"))
                    .accessibilityHint("Opens the form to add a new Bluesky account")
                }
            }
            .sheet(isPresented: $isPresentingAddAccount) {
                AddAccountView()
                    .environmentObject(accountStore)
            }
            .sheet(isPresented: $showAccountHelp) {
                NavigationStack {
                    ZStack {
                        Color.rulyxCanvas.ignoresSafeArea()
                        VStack(alignment: .leading, spacing: 0) {
                            Text(loc("account.manage.saved.info"))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(RulyxSpacing.md)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
                        .padding(16)
                        .frame(maxHeight: .infinity, alignment: .top)
                    }
                    .pageTitle(loc("account.manage.saved"))
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            ToolbarCloseButton(action: { showAccountHelp = false })
                        }
                    }
                }
                .presentationDetents([.height(200)])
            }
            .alert(loc("account.manage.title"), isPresented: .constant(accountStore.errorMessage != nil), actions: {
                Button(loc("actions.ok")) {
                    accountStore.errorMessage = nil
                }
            }, message: {
                Text(accountStore.errorMessage ?? "")
            })
            .sheet(item: $editingLabelAccount) { account in
                NavigationStack {
                    List {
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
                                .accessibilityHint("Removes the current label from this account")
                            }
                            .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
                        }
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)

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
                                    .accessibilityHint("Sets the label to \(option)")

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
                            .accessibilityHint("Saves the label for this account")
                        }
                        ToolbarItem(placement: .cancellationAction) {
                            Button(loc("account.edit_label.cancel")) { editingLabelAccount = nil }
                                .accessibilityHint("Discards changes and closes the label editor")
                        }
                    }
                }
                .presentationDetents([.medium])
            }
        }
        .presentationDetents([.large])
    }

    // MARK: - Private Helpers

    /// Switch to the given account with haptic feedback, then dismiss the sheet.
    private func switchAccount(to account: AppAccount) {
        switchingAccountID = account.id
        let generator = Haptics.preparedImpact(.rigid)
        Task { @MainActor in
            await accountStore.switchAccount(to: account, using: container.liveClient)
            workspaceStore.returnToModerationRoot()
            generator.impactOccurred()
            switchingAccountID = nil
            dismiss()
        }
    }
}

#Preview {
    AccountSwitcherSheet(isPresented: .constant(true))
        .environmentObject(AccountStore(preview: true))
        .environmentObject(PreviewBlueskyClient())
}
