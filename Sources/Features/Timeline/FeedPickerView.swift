import SwiftUI

// MARK: - FeedPickerView

/// Sheet for switching between the default "Following" feed and custom
/// Bluesky feed URIs, with a list of recently used feeds.
struct FeedPickerView: View {
    @ObservedObject var feedStore: FeedStore
    @Environment(\.dismiss) private var dismiss
    @State private var feedURIInput = ""
    @State private var feedNameInput = ""
    @EnvironmentObject private var localizationManager: LocalizationManager

    // MARK: - Body

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        feedStore.resetToFollowing()
                        dismiss()
                    } label: {
                        HStack(spacing: RulyxSpacing.sm + 2) {
                            RulyxIconTile(systemImage: "house.fill", size: 30)
                            Text(loc("timeline.following"))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Spacer(minLength: RulyxSpacing.xxs)
                            if !feedStore.isUsingCustomFeed {
                                Image(systemName: "checkmark")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(Color.skyPrimary)
                            }
                        }
                        .padding(.vertical, RulyxSpacing.xs - 1)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } header: {
                    sectionHeader(loc("timeline.picker_default"))
                }
                .listRowBackground(Color.rulyxCard)

                Section {
                    TextField(loc("timeline.feed_uri_placeholder"), text: $feedURIInput)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .font(.caption.monospaced())
                    TextField(loc("timeline.feed_name_placeholder"), text: $feedNameInput)
                        .font(.subheadline)
                    Button {
                        guard !feedURIInput.isEmpty else { return }
                        let name = feedNameInput.isEmpty ? loc("timeline.custom_feed") : feedNameInput
                        feedStore.setFeed(uri: feedURIInput, name: name)
                        dismiss()
                    } label: {
                        Text(loc("timeline.picker_apply"))
                            .font(.subheadline.weight(.semibold))
                    }
                    .disabled(feedURIInput.isEmpty)
                } header: {
                    sectionHeader(loc("timeline.picker_custom"))
                }
                .listRowBackground(Color.rulyxCard)

                if !feedStore.recentFeeds.isEmpty {
                    Section {
                        ForEach(feedStore.recentFeeds, id: \.uri) { recent in
                            Button {
                                feedStore.setFeed(uri: recent.uri, name: recent.name)
                                dismiss()
                            } label: {
                                HStack(spacing: RulyxSpacing.sm + 2) {
                                    RulyxIconTile(systemImage: "rectangle.stack", size: 30)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(recent.name)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Text(recent.uri)
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                    Spacer(minLength: RulyxSpacing.xxs)
                                    if feedStore.customFeedURI == recent.uri {
                                        Image(systemName: "checkmark")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(Color.skyPrimary)
                                    }
                                }
                                .padding(.vertical, RulyxSpacing.xs - 1)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    } header: {
                        sectionHeader(loc("timeline.picker_recent"))
                    }
                    .listRowBackground(Color.rulyxCard)
                }

                if feedStore.isUsingCustomFeed {
                    Section {
                        HStack {
                            Text(loc("timeline.current_feed"))
                                .font(.subheadline)
                            Spacer()
                            Text(feedStore.customFeedName)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Text(feedStore.customFeedURI ?? "")
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .listRowBackground(Color.rulyxCard)
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(.compact)
            .scrollContentBackground(.hidden)
            .background(Color.rulyxCanvas)
            .pageTitle(loc("timeline.picker_title"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    ToolbarCloseButton()
                }
            }
        }
    }

    /// Compact section header matching the unified dense list style.
    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .textCase(nil)
    }
}
