import SwiftUI
import UIKit

// MARK: - AccountQuickSwitcherSheet

/// A compact, fast account switcher presented as a sheet.
/// Shows accounts in a list with a single tap to switch, plus a "Manage Accounts" link.
/// Used from toolbar buttons for quick context switching.
struct AccountQuickSwitcherSheet: View {
    /// Controls whether the sheet is presented.
    @Binding var isPresented: Bool
    /// Called when the user taps "Manage Accounts" to open the full account management UI.
    let onManageAccounts: () -> Void

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var workspaceStore: ModerationWorkspaceStore
    @EnvironmentObject private var container: BlueskyServiceContainerWrapper
    @EnvironmentObject private var localizationManager: LocalizationManager
    @State private var switchingAccountID: AppAccount.ID?

    // MARK: - Body

    var body: some View {
        NavigationStack {
            List {
                Text(loc("account.switcher.title"))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 2, trailing: 20))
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
                    .accessibilityHint("Switches to \(account.label ?? account.handle)")
                    .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 2, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }

                Button {
                    isPresented = false
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(250))
                        onManageAccounts()
                    }
                } label: {
                    HStack(spacing: RulyxSpacing.sm) {
                        RulyxIconTile(systemImage: "slider.horizontal.3", tint: .skyPrimary, size: 28)
                        Text(loc("account.switcher.manage"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .flipsForRightToLeftLayoutDirection(true)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, RulyxSpacing.md)
                    .padding(.vertical, 10)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                    .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the full account management screen")
                .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 8, trailing: 16))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.rulyxCanvas)
            .toolbar(.hidden)
        }
        .presentationDetents([.height(360), .medium])
        .presentationDragIndicator(.visible)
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
    AccountQuickSwitcherSheet(
        isPresented: .constant(true),
        onManageAccounts: {}
    )
    .environmentObject(AccountStore(preview: true))
    .environmentObject(PreviewBlueskyClient())
}
