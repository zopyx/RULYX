import SwiftUI

/// PDS provider options for account creation.
enum ProviderOption: String, CaseIterable, Identifiable {
    case bluesky = "Bluesky"
    case eurosky = "Eurosky"
    case other = "Other"

    var id: String {
        rawValue
    }

    var entrywayURL: URL {
        switch self {
        case .bluesky: URL.bskySocial
        case .eurosky: URL(string: "https://eurosky.social") ?? URL.bskySocial
        case .other: URL.bskySocial
        }
    }

    /// Localization key of the provider's display name.
    var titleKey: String {
        switch self {
        case .bluesky: "account.add.bluesky"
        case .eurosky: "account.add.eurosky"
        case .other: "account.add.other"
        }
    }
}

/// Form view for adding a new Bluesky account — select PDS provider
/// (Bluesky, Eurosky, or custom), enter handle and app password.
struct AddAccountView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var container: BlueskyServiceContainerWrapper
    @EnvironmentObject private var localizationManager: LocalizationManager

    @State private var handle = ""
    @State private var appPassword = ""
    @State private var selectedProvider: ProviderOption = .bluesky
    @State private var customPDS = ""
    @State private var needsAuthFactorToken = false
    @State private var authFactorToken = ""
    @State private var authFactorEntrywayURL: URL?

    var body: some View {
        NavigationStack {
            List {
                if needsAuthFactorToken {
                    formGroup(loc("account.add.2fa.title")) {
                        Text(loc: "account.add.2fa.description")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, RulyxSpacing.md)
                            .padding(.vertical, 10)

                        formDivider

                        TextField(loc("account.add.2fa.code_placeholder"), text: $authFactorToken)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.asciiCapable)
                            .font(.subheadline)
                            .padding(.horizontal, RulyxSpacing.md)
                            .padding(.vertical, 10)
                            .frame(minHeight: 44)
                    }
                } else {
                    formGroup(loc("account.add.provider")) {
                        Menu {
                            ForEach(ProviderOption.allCases) { option in
                                Button {
                                    selectedProvider = option
                                } label: {
                                    if option == selectedProvider {
                                        Label {
                                            Text(loc(option.titleKey))
                                        } icon: {
                                            Image(systemName: "checkmark")
                                        }
                                    } else {
                                        Text(loc(option.titleKey))
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: RulyxSpacing.sm) {
                                RulyxIconTile(systemImage: "server.rack", tint: .skyPrimary, size: 28)
                                Text(loc("account.add.provider"))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                Text(loc(selectedProvider.titleKey))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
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
                        .accessibilityHint(loc("account.select_pds.hint"))

                        if selectedProvider == .other {
                            formDivider

                            TextField(loc("account.add.placeholder.url"), text: $customPDS)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .keyboardType(.URL)
                                .font(.subheadline)
                                .padding(.horizontal, RulyxSpacing.md)
                                .padding(.vertical, 10)
                                .frame(minHeight: 44)
                        }
                    }

                    formGroup(loc("account.add.credentials")) {
                        TextField(loc("account.add.placeholder.handle"), text: $handle)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.subheadline)
                            .padding(.horizontal, RulyxSpacing.md)
                            .padding(.vertical, 10)
                            .frame(minHeight: 44)

                        formDivider

                        SecureField(loc("account.add.placeholder.password"), text: $appPassword)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.subheadline)
                            .padding(.horizontal, RulyxSpacing.md)
                            .padding(.vertical, 10)
                            .frame(minHeight: 44)
                    }

                    formGroup(loc("account.add.why_password")) {
                        Text(loc: "account.add.password_hint")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, RulyxSpacing.md)
                            .padding(.vertical, 10)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.rulyxCanvas)
            .pageTitle(Text(loc: "account.add.title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(loc("account.add.cancel")) {
                        dismiss()
                    }
                    .accessibilityHint(loc("account.discard_add.hint"))
                }

                ToolbarItem(placement: .confirmationAction) {
                    if needsAuthFactorToken {
                        Button(loc("account.add.2fa.verify")) {
                            Task {
                                let entrywayURL = authFactorEntrywayURL
                                let success = await accountStore.completeAuthWithFactor(
                                    handle: handle,
                                    appPassword: appPassword,
                                    authFactorToken: authFactorToken,
                                    entrywayURL: entrywayURL,
                                    client: container.authenticating
                                )
                                if success {
                                    await accountStore.refreshAccountProfiles(using: container.profile)
                                    dismiss()
                                }
                            }
                        }
                        .disabled(authFactorToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || accountStore.isAddingAccount)
                    } else {
                        Button(loc("account.add.save")) {
                            Task {
                                let entrywayURL: URL? = if selectedProvider == .other, !customPDS.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    URL(string: customPDS.trimmingCharacters(in: .whitespacesAndNewlines))
                                } else {
                                    selectedProvider.entrywayURL
                                }
                                let result = await accountStore.addAccount(
                                    handle: handle,
                                    appPassword: appPassword,
                                    entrywayURL: entrywayURL,
                                    client: container.authenticating
                                )
                                switch result {
                                case .success:
                                    await accountStore.refreshAccountProfiles(using: container.profile)
                                    dismiss()
                                case .needsAuthFactorToken:
                                    needsAuthFactorToken = true
                                    authFactorEntrywayURL = entrywayURL
                                case .failure:
                                    break
                                }
                            }
                        }
                        .disabled(
                            handle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                                appPassword.isEmpty ||
                                accountStore.isAddingAccount
                        )
                        .accessibilityHint(loc("account.validate.hint"))
                    }
                }
            }
            .overlay {
                if accountStore.isAddingAccount {
                    ZStack {
                        Color.black.opacity(0.12).ignoresSafeArea()
                        HStack(spacing: RulyxSpacing.xs) {
                            ProgressView()
                                .controlSize(.small)
                            Text(loc("account.add.validating"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, RulyxSpacing.md)
                        .padding(.vertical, 10)
                        .rulyxCard(cornerRadius: RulyxRadius.button, hasShadow: false)
                    }
                }
            }
        }
    }

    // MARK: - Layout Building Blocks

    /// A compact section card with a footnote header.
    private func formGroup(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: RulyxSpacing.xs) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                content()
            }
            .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
        }
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    /// Hairline divider inside a form card.
    private var formDivider: some View {
        Rectangle()
            .fill(Color.rulyxSeparator)
            .frame(height: 1)
            .padding(.leading, RulyxSpacing.md)
    }
}

#Preview {
    AddAccountView()
        .environmentObject(AccountStore(preview: true))
        .environmentObject(PreviewBlueskyClient())
}
