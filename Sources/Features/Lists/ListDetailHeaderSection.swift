import SwiftUI

extension ListDetailView {
    // MARK: - ListDetailHeaderSection

    /// Header section for a list detail — shows avatar, name, description,
    /// and owner info (with navigation to owner profile).
    struct ListDetailHeaderSection: View {
        let currentList: BlueskyList
        let title: String
        let isOwnedList: Bool
        let ownerActor: BlueskyActor?
        let ownerDID: String?
        @Binding var imagePreview: ImagePreviewCollection?

        /// The actor used for the owner row / profile link. Falls back to a DID-only
        /// actor while the public profile is still loading (or if the lookup fails),
        /// so the owner and the link to the owner's profile are always available.
        private var ownerDisplay: BlueskyActor? {
            if let ownerActor {
                return ownerActor
            }
            guard let ownerDID, !ownerDID.isEmpty else { return nil }
            return BlueskyActor(did: ownerDID, handle: ownerDID, displayName: nil)
        }

        // MARK: - Body

        var body: some View {
            Section {
                VStack(alignment: .leading, spacing: RulyxSpacing.sm) {
                    headerRow

                    if let owner = ownerDisplay {
                        Rectangle()
                            .fill(Color.rulyxSeparator)
                            .frame(height: 1)
                        ownerRow(owner)
                    }
                }
                .padding(RulyxSpacing.md)
                .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }

        // MARK: - Header Row

        /// List identity: avatar, compact title (with member count) and description, plus the
        /// list's kind as a state badge.
        private var headerRow: some View {
            HStack(alignment: .top, spacing: RulyxSpacing.md) {
                if let avatarURL = currentList.avatarURL {
                    Button {
                        imagePreview = ImagePreviewCollection(urls: [avatarURL], initialIndex: 0)
                    } label: {
                        ThumbnailImageView(url: avatarURL, maxPixelSize: 96) {
                            avatarPlaceholder
                        }
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: RulyxRadius.button, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: RulyxRadius.button, style: .continuous)
                                .stroke(Color.white.opacity(0.18), lineWidth: 1)
                        }
                    }
                    .buttonStyle(.plain)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.headline)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                    HStack(spacing: RulyxSpacing.xs) {
                        RulyxPill(
                            text: currentList.kind.title,
                            tone: currentList.kind == .moderation ? .accent : .neutral,
                            systemImage: currentList.kind.symbolName
                        )
                        if let memberCount = currentList.memberCount {
                            RulyxCountPill(count: memberCount)
                        }
                    }
                    if !currentList.description.isEmpty, currentList.description != currentList.name {
                        Text(currentList.description)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
        }

        // MARK: - Owner Row

        /// Inline owner footer inside the same card — small avatar, name and @handle, tappable
        /// to open the owner's profile. No nested card and no separate "Owner" caption.
        private func ownerRow(_ owner: BlueskyActor) -> some View {
            NavigationLink {
                BlueskyProfileView(
                    member: BlueskyListMember(
                        recordURI: "owner:\(owner.did)",
                        actor: owner
                    ),
                    list: nil
                )
            } label: {
                HStack(spacing: RulyxSpacing.sm) {
                    ownerAvatar(owner)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(ownerTitle(owner))
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(ownerSubtitle(owner))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: RulyxSpacing.xs)
                }
                .frame(minHeight: 32)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(loc("list.detail.owner"))
        }

        private func ownerSubtitle(_ owner: BlueskyActor) -> String {
            owner.handle.hasPrefix("did:") ? String(owner.handle.prefix(24)) : "@\(owner.handle)"
        }

        private func ownerTitle(_ owner: BlueskyActor) -> String {
            if let name = owner.displayName, !name.isEmpty {
                return name
            }
            return owner.handle
        }

        @ViewBuilder
        private func ownerAvatar(_ owner: BlueskyActor) -> some View {
            if let avatarURL = owner.avatarURL {
                ThumbnailImageView(url: avatarURL, maxPixelSize: 56) {
                    ownerAvatarPlaceholder(owner)
                }
                .frame(width: 28, height: 28)
                .clipShape(Circle())
            } else {
                ownerAvatarPlaceholder(owner)
            }
        }

        private func ownerAvatarPlaceholder(_ owner: BlueskyActor) -> some View {
            Circle()
                .fill(Color.skyPrimary.opacity(0.16))
                .frame(width: 28, height: 28)
                .overlay {
                    Text(ownerTitle(owner).prefix(1).uppercased())
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.skyPrimary)
                }
        }

        /// Placeholder shown while the list avatar is loading or missing.
        private var avatarPlaceholder: some View {
            RoundedRectangle(cornerRadius: RulyxRadius.button, style: .continuous)
                .fill(Color.skyPrimary.opacity(0.12))
                .overlay {
                    Image(systemName: currentList.kind.symbolName)
                        .font(.title3)
                        .foregroundStyle(Color.skyPrimary)
                }
        }
    }
}
