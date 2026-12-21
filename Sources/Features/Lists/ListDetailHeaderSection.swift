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
                VStack(alignment: .leading, spacing: 12) {
                    headerRow

                    if !isOwnedList, let owner = ownerDisplay {
                        Divider()
                            .overlay(Color.rulyxSeparator)
                        ownerSection(owner)
                    }
                }
                .padding(14)
                .rulyxCard()
            }
            .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }

        // MARK: - Header Row

        private var headerRow: some View {
            HStack(alignment: .top, spacing: 14) {
                if let avatarURL = currentList.avatarURL {
                    Button {
                        imagePreview = ImagePreviewCollection(urls: [avatarURL], initialIndex: 0)
                    } label: {
                        ThumbnailImageView(url: avatarURL, maxPixelSize: 96) {
                            avatarPlaceholder
                        }
                        .frame(width: 48, height: 48)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Color.white.opacity(0.18), lineWidth: 1)
                        }
                    }
                    .buttonStyle(.plain)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .appFont(.title)
                        .lineLimit(3)
                    if !currentList.description.isEmpty, currentList.description != currentList.name {
                        Text(currentList.description)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
        }

        // MARK: - Owner Section

        /// Owner caption + tappable row linking to the owner's profile.
        private func ownerSection(_ owner: BlueskyActor) -> some View {
            VStack(alignment: .leading, spacing: 6) {
                Text(loc("list.detail.owner"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                NavigationLink {
                    BlueskyProfileView(
                        member: BlueskyListMember(
                            recordURI: "owner:\(owner.did)",
                            actor: owner
                        ),
                        list: nil
                    )
                } label: {
                    HStack(spacing: 10) {
                        ownerAvatar(owner)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(ownerTitle(owner))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(owner.handle.hasPrefix("did:") ? String(owner.handle.prefix(24)) : "@\(owner.handle)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .flipsForRightToLeftLayoutDirection(true)
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                    .padding(10)
                    .background(Color.rulyxInset, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityHint(loc("list.detail.owner"))
            }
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
                .frame(width: 32, height: 32)
                .clipShape(Circle())
            } else {
                ownerAvatarPlaceholder(owner)
            }
        }

        private func ownerAvatarPlaceholder(_ owner: BlueskyActor) -> some View {
            Circle()
                .fill(Color.skyPrimary.opacity(0.16))
                .frame(width: 32, height: 32)
                .overlay {
                    Text(ownerTitle(owner).prefix(1).uppercased())
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.skyPrimary)
                }
        }

        /// Placeholder shown while the list avatar is loading or missing.
        private var avatarPlaceholder: some View {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.skyPrimary.opacity(0.12))
                .overlay {
                    Image(systemName: currentList.kind.symbolName)
                        .font(.title3)
                        .foregroundStyle(Color.skyPrimary)
                }
        }
    }
}
