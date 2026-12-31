import Observation
import SwiftUI

// MARK: - BulkProfileLookupView

/// Bulk-resolve handles or DIDs entered as a block of text. Shows each
/// resolved profile (with avatar, display name, handle) or an error for
/// unresolvable entries.
struct BulkProfileLookupView: View {
    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var container: BlueskyServiceContainerWrapper
    @EnvironmentObject private var localizationManager: LocalizationManager
    @State private var viewModel = BulkProfileLookupViewModel()

    // MARK: - Body

    var body: some View {
        List {
            Section {
                TextField(loc("bulk.input_placeholder"), text: $viewModel.rawInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .lineLimit(5 ... 15)
                    .font(.body.monospaced())
            } header: {
                Text(loc: "bulk.input")
            } footer: {
                Text(loc: "bulk.input_footer")
            }

            if !viewModel.results.isEmpty {
                Section {
                    ForEach(viewModel.results) { result in
                        if result.isResolved, let profile = result.profile {
                            NavigationLink {
                                BlueskyProfileView(
                                    member: BlueskyListMember(
                                        recordURI: "bulk:\(profile.did)",
                                        actor: BlueskyActor(
                                            did: profile.did,
                                            handle: profile.handle,
                                            displayName: profile.displayName,
                                            avatarURL: profile.avatarURL
                                        )
                                    ),
                                    list: nil
                                )
                            } label: {
                                ProfileLookupResultRow(result: result, profile: profile)
                            }
                            .accessibilityHint("Opens the profile view for this account")
                        } else {
                            ProfileLookupResultRow(result: result, profile: nil)
                        }
                    }
                } header: {
                    let resolved = viewModel.results.filter(\.isResolved).count
                    RulyxSectionHeader(loc("bulk.results")) {
                        Text(verbatim: String.localized("bulk.resolved", replacements: ["resolved": "\(resolved)", "total": "\(viewModel.results.count)"]))
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if let errorMessage = viewModel.errorMessage {
                RulyxBanner(message: errorMessage, style: .error, actionTitle: loc("actions.dismiss")) {
                    viewModel.errorMessage = nil
                }
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.rulyxCanvas)
        .pageTitle(Text(loc("bulk.title")))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if viewModel.isLoading {
                    ProgressView()
                } else {
                    Button {
                        Task { await runLookup() }
                    } label: {
                        Text(loc: "bulk.lookup")
                    }
                    .disabled(viewModel.rawInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityHint("Looks up the entered handles or DIDs")
                }
            }

            ToolbarItem(placement: .topBarLeading) {
                if !viewModel.results.isEmpty {
                    Button(loc("bulk.clear")) { viewModel.clear() }
                        .accessibilityHint("Clears all lookup results")
                }
            }
        }
    }

    /// Triggers the viewModel lookup with the active account.
    private func runLookup() async {
        await viewModel.lookup(
            account: accountStore.activeAccount,
            appPassword: accountStore.activeAccount.flatMap { accountStore.appPassword(for: $0) },
            using: container.liveClient
        )
    }
}

// MARK: - ProfileLookupResultRow

/// Row showing a resolved profile (avatar, name, handle) or an error state.
private struct ProfileLookupResultRow: View {
    let result: ProfileLookupResult
    let profile: BlueskyProfile?

    var body: some View {
        HStack(spacing: RulyxSpacing.sm + 2) {
            if result.isResolved, let profile {
                Group {
                    if let avatarURL = profile.avatarURL {
                        ThumbnailImageView(url: avatarURL, maxPixelSize: 64) {
                            Circle().fill(Color.skyPrimary.opacity(0.16))
                                .overlay { Text(profile.title.prefix(1).uppercased()).font(.caption.weight(.semibold)).foregroundStyle(Color.skyPrimary) }
                        }
                        .scaledToFill()
                    } else {
                        Circle().fill(Color.skyPrimary.opacity(0.16))
                            .overlay { Text(profile.title.prefix(1).uppercased()).font(.caption.weight(.semibold)).foregroundStyle(Color.skyPrimary) }
                    }
                }
                .frame(width: 30, height: 30)
                .clipShape(Circle())

                VStack(alignment: .leading, spacing: 1) {
                    Text(profile.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text("@\(profile.handle)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            } else {
                RulyxIconTile(systemImage: "questionmark", tint: .errorRed, size: 30)

                VStack(alignment: .leading, spacing: 1) {
                    Text(result.query)
                        .font(.caption.monospaced())
                        .lineLimit(1)
                    if let error = result.error {
                        Text(error)
                            .font(.caption2)
                            .foregroundStyle(Color.errorRed)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.vertical, 2)
        .frame(minHeight: 40)
    }
}

#Preview {
    NavigationStack {
        BulkProfileLookupView()
            .environmentObject(AccountStore(preview: true))
            .environmentObject(PreviewBlueskyClient())
    }
}
