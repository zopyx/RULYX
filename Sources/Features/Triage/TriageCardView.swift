import SwiftUI

// MARK: - TriageAvatar

/// Small circular avatar with an initials fallback for queue cards.
struct TriageAvatar: View {
    let url: URL?
    let initials: String
    let size: CGFloat

    var body: some View {
        FreshAvatarImage(url: url) {
            Circle()
                .fill(Color.skyPrimary.opacity(0.16))
                .overlay {
                    Text(initials)
                        .font(.system(size: max(9, size * 0.34), weight: .bold))
                        .foregroundStyle(Color.skyPrimary)
                }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

// MARK: - TriageCardView

/// One decision card in the Triage queue: author, triggering content, why it is
/// here, and inline moderation actions (Block, Mute, Add to list, More).
struct TriageCardView: View {
    let item: TriageItem
    let isBusy: Bool
    let onOpenProfile: () -> Void
    let onOpenPost: () -> Void
    let onBlock: () -> Void
    let onMute: () -> Void
    let onAddToList: () -> Void
    let onDismiss: () -> Void

    private var accentColor: Color {
        switch item.reason {
        case "mention", "reply", "quote", "follow":
            Color.errorRed
        default:
            Color.warningOrange
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if let text = item.postText {
                postBox(text)
            }
            whyRow
            actionRow
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .background(
            Color(uiColor: .secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.primary.opacity(0.05), lineWidth: 1)
        }
        .overlay(alignment: .leading) {
            Capsule()
                .fill(accentColor)
                .frame(width: 3)
                .padding(.vertical, 14)
        }
        .opacity(isBusy ? 0.65 : 1)
        .allowsHitTesting(!isBusy)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("triage-card-\(item.id)")
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            Button(action: onOpenProfile) {
                TriageAvatar(
                    url: item.authorAvatarURL,
                    initials: initials(for: item.authorDisplayName),
                    size: 38
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(loc("triage.action.open_profile"))
            .accessibilityIdentifier("triage-open-profile-\(item.id)")

            Button(action: onOpenProfile) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.authorDisplayName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text("@\(item.authorHandle)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Text(relativeTime)
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.top, 2)
        }
    }

    // MARK: - Post Text

    private func postBox(_ text: String) -> some View {
        Button {
            if item.openablePostURI != nil {
                onOpenPost()
            }
        } label: {
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .lineLimit(4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    Color(uiColor: .tertiarySystemFill),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
        }
        .buttonStyle(.plain)
        .disabled(item.openablePostURI == nil)
        .accessibilityHint(loc("triage.post.hint"))
    }

    // MARK: - Why Row

    private var whyRow: some View {
        HStack(spacing: 5) {
            Image(systemName: "questionmark.circle")
                .font(.caption2)
            Text(loc("triage.why.prefix"))
                .font(.caption.weight(.semibold))
            Text(TriageViewModel.reasonText(for: item.reason))
                .font(.caption)
            Spacer()
        }
        .foregroundStyle(.secondary)
    }

    // MARK: - Actions

    private var actionRow: some View {
        HStack(spacing: 6) {
            actionButton(
                title: loc("actions.block"),
                tint: Color.errorRed,
                action: onBlock
            )
            actionButton(
                title: loc("actions.mute"),
                tint: Color.warningOrange,
                action: onMute
            )
            actionButton(
                title: loc("actions.add_to_list"),
                tint: Color.skyPrimary,
                action: onAddToList
            )
            Menu {
                Button(action: onOpenProfile) {
                    Label(loc("triage.action.open_profile"), systemImage: "person.crop.circle")
                }
                Button(action: onDismiss) {
                    Label(loc("actions.dismiss"), systemImage: "eye.slash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 36, height: 34)
                    .background(
                        Color(uiColor: .tertiarySystemFill),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
            }
            .accessibilityLabel(loc("triage.action.more"))
        }
    }

    private func actionButton(title: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .foregroundStyle(tint)
                .frame(maxWidth: .infinity)
                .frame(height: 34)
                .background(
                    tint.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Helpers

    private var relativeTime: String {
        guard let date = item.createdAt else { return "" }
        return relativeTimeString(from: date)
    }

    private func initials(for name: String) -> String {
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first)
        if letters.isEmpty {
            return String(name.prefix(1)).uppercased()
        }
        return letters.map { String($0).uppercased() }.joined()
    }
}

// MARK: - TriageUndoToast

/// The five-second undo toast shown after a Triage action succeeds.
struct TriageUndoToast: View {
    let message: String
    let onUndo: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(message)
                .font(.footnote.weight(.medium))
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onUndo) {
                Text(loc("triage.undo"))
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Color.skyPrimary)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("triage-undo-button")
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 12)
        .glassBackground(
            in: RoundedRectangle(cornerRadius: 14, style: .continuous),
            opaqueFallback: Color(uiColor: .secondarySystemGroupedBackground)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.16), radius: 14, y: 5)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("triage-undo-toast")
    }
}

// MARK: - TriageListPickerSheet

/// List picker for "Add to list" from a Triage card. Shows the author being
/// added and the acting account that performs the change.
struct TriageListPickerSheet: View {
    let item: TriageItem
    let lists: [BlueskyList]
    let actingLabel: String
    let onPick: (BlueskyList) -> Void

    @EnvironmentObject private var localizationManager: LocalizationManager
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var filteredLists: [BlueskyList] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return lists }
        return lists.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 10) {
                        TriageAvatar(
                            url: item.authorAvatarURL,
                            initials: String(item.authorDisplayName.prefix(1)).uppercased(),
                            size: 34
                        )
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.authorDisplayName)
                                .font(.subheadline.weight(.semibold))
                            Text("@\(item.authorHandle)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text(loc("triage.list_picker.target"))
                } footer: {
                    Text(loc("triage.list_picker.acting_as").replacingOccurrences(of: "{account}", with: actingLabel))
                }

                if filteredLists.isEmpty {
                    ContentUnavailableView(
                        loc("triage.list_picker.empty"),
                        systemImage: "list.bullet",
                        description: Text(loc("triage.list_picker.empty_desc"))
                    )
                } else {
                    Section {
                        ForEach(filteredLists) { list in
                            Button {
                                onPick(list)
                                dismiss()
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: list.kind.symbolName)
                                        .font(.footnote)
                                        .foregroundStyle(Color.skyPrimary)
                                        .frame(width: 24)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(list.name)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(.primary)
                                        Text(listSubtitle(list))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "plus.circle.fill")
                                        .foregroundStyle(Color.skyPrimary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("triage-list-\(list.id)")
                        }
                    } header: {
                        Text(loc("triage.list_picker.choose"))
                    }
                }
            }
            .searchable(text: $query, prompt: loc("triage.list_picker.search"))
            .pageTitle(loc("triage.list_picker.title"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    ToolbarCloseButton()
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func listSubtitle(_ list: BlueskyList) -> String {
        let kind = list.kind.title
        if let count = list.memberCount {
            return "\(kind) · \(count)"
        }
        return kind
    }
}
