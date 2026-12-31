import PhotosUI
import SwiftUI

/// A sheet for editing the authenticated account's profile: display name,
/// description, avatar, and banner. Fetches the current profile record on
/// appear so existing blob refs can be preserved when fields are not changed.
struct ProfileEditView: View {
    let account: AppAccount
    let appPassword: String?

    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var container: BlueskyServiceContainerWrapper
    @EnvironmentObject private var localizationManager: LocalizationManager
    @Environment(\.dismiss) private var dismiss

    // MARK: - Form State

    @State private var displayName: String = ""
    @State private var description: String = ""

    // Avatar
    @State private var avatarPickerItem: PhotosPickerItem?
    @State private var avatarImageData: Data?
    @State private var removeAvatar = false
    @State private var currentAvatarBlob: UploadedBlob?

    // Banner
    @State private var bannerPickerItem: PhotosPickerItem?
    @State private var bannerImageData: Data?
    @State private var removeBanner = false
    @State private var currentBannerBlob: UploadedBlob?
    @State private var currentBannerURL: URL?

    // Loading / Error
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var showError = false

    // MARK: - Body

    var body: some View {
        NavigationStack {
            List {
                if isLoading {
                    HStack(spacing: RulyxSpacing.xs) {
                        Spacer()
                        ProgressView()
                            .controlSize(.small)
                        Spacer()
                    }
                    .padding(.vertical, 20)
                    .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
                    .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                } else {
                    avatarSection
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)

                    bannerSection
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)

                    textFieldsSection
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)

                    saveSection
                        .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 16, trailing: 16))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.rulyxCanvas)
            .pageTitle(loc("profile.edit.title"))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(loc("actions.cancel")) {
                        dismiss()
                    }
                }
            }
            .alert(loc("profile.edit.error"), isPresented: $showError) {
                Button(loc("actions.ok")) { showError = false }
            } message: {
                Text(errorMessage ?? "")
            }
            .disabled(isSaving)
            .overlay {
                if isSaving {
                    Color.black.opacity(0.15)
                        .ignoresSafeArea()
                        .overlay {
                            HStack(spacing: RulyxSpacing.xs) {
                                ProgressView()
                                    .controlSize(.small)
                                Text(loc("profile.edit.saving"))
                                    .font(.subheadline.weight(.medium))
                            }
                            .padding(.horizontal, RulyxSpacing.md)
                            .padding(.vertical, 12)
                            .rulyxCard(cornerRadius: RulyxRadius.button, hasShadow: false)
                        }
                }
            }
        }
        .task {
            await loadCurrentRecord()
        }
    }

    // MARK: - Sections

    @MainActor private var avatarSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: RulyxSpacing.md) {
                // Preview
                Group {
                    if removeAvatar {
                        avatarPlaceholder(size: 64)
                    } else if let avatarImageData,
                              let uiImage = UIImage(data: avatarImageData)
                    {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 64, height: 64)
                            .clipShape(Circle())
                    } else if let avatarURL = account.avatarURL ?? accountStore.activeAccount?.avatarURL {
                        ThumbnailImageView(url: avatarURL, maxPixelSize: 160) {
                            avatarPlaceholder(size: 64)
                        }
                        .scaledToFill()
                        .frame(width: 64, height: 64)
                        .clipShape(Circle())
                    } else {
                        avatarPlaceholder(size: 64)
                    }
                }
                .overlay {
                    Circle()
                        .stroke(Color.rulyxCardBorder, lineWidth: 1)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(loc("profile.edit.avatar.label"))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)

                    HStack(spacing: RulyxSpacing.md) {
                        // `loc` is resolved here (MainActor) because PhotosPicker's
                        // label closure is nonisolated in the SDK.
                        let changeAvatarTitle = loc("profile.edit.avatar.change")
                        PhotosPicker(
                            selection: $avatarPickerItem,
                            matching: .images,
                            photoLibrary: .shared()
                        ) {
                            Label(changeAvatarTitle, systemImage: "photo")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.skyPrimary)
                        }
                        .buttonStyle(.plain)
                        .onChange(of: avatarPickerItem) { _, newItem in
                            Task { await loadAvatar(from: newItem) }
                        }
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, RulyxSpacing.md)
            .padding(.vertical, 12)

            if currentAvatarBlob != nil || avatarImageData != nil, !removeAvatar {
                sectionDivider

                Button(role: .destructive) {
                    removeAvatar = true
                    avatarImageData = nil
                } label: {
                    Label(loc("profile.edit.avatar.remove"), systemImage: "trash")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.errorRed)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .padding(.horizontal, RulyxSpacing.md)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            if removeAvatar {
                sectionDivider

                Button(loc("actions.cancel")) {
                    removeAvatar = false
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.skyPrimary)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.horizontal, RulyxSpacing.md)
                .buttonStyle(.plain)
                .contentShape(Rectangle())
            }
        }
        .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
    }

    @MainActor private var bannerSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .center, spacing: RulyxSpacing.sm) {
                // Preview
                Group {
                    if removeBanner {
                        bannerPlaceholder
                    } else if let bannerImageData,
                              let uiImage = UIImage(data: bannerImageData)
                    {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: .infinity)
                            .frame(height: 96)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: RulyxRadius.button, style: .continuous))
                    } else if let bannerURL = currentBannerURL {
                        AsyncImage(url: bannerURL) { phase in
                            switch phase {
                            case let .success(image):
                                image
                                    .resizable()
                                    .scaledToFill()
                            default:
                                bannerPlaceholder
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 96)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: RulyxRadius.button, style: .continuous))
                    } else {
                        bannerPlaceholder
                    }
                }

                HStack(spacing: RulyxSpacing.md) {
                    Text(loc("profile.edit.banner.label"))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)

                    Spacer(minLength: 0)

                    // `loc` is resolved here (MainActor) because PhotosPicker's
                    // label closure is nonisolated in the SDK.
                    let changeBannerTitle = loc("profile.edit.banner.change")
                    PhotosPicker(
                        selection: $bannerPickerItem,
                        matching: .images,
                        photoLibrary: .shared()
                    ) {
                        Label(changeBannerTitle, systemImage: "photo")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.skyPrimary)
                    }
                    .buttonStyle(.plain)
                    .onChange(of: bannerPickerItem) { _, newItem in
                        Task { await loadBanner(from: newItem) }
                    }
                }
            }
            .padding(.horizontal, RulyxSpacing.md)
            .padding(.vertical, 12)

            if currentBannerBlob != nil || bannerImageData != nil, !removeBanner {
                sectionDivider

                Button(role: .destructive) {
                    removeBanner = true
                    bannerImageData = nil
                } label: {
                    Label(loc("profile.edit.banner.remove"), systemImage: "trash")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.errorRed)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .padding(.horizontal, RulyxSpacing.md)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            if removeBanner {
                sectionDivider

                Button(loc("actions.cancel")) {
                    removeBanner = false
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.skyPrimary)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.horizontal, RulyxSpacing.md)
                .buttonStyle(.plain)
                .contentShape(Rectangle())
            }
        }
        .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
    }

    private var textFieldsSection: some View {
        VStack(alignment: .leading, spacing: RulyxSpacing.xs) {
            Text(loc("profile.edit.text_fields"))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                TextField(loc("profile.edit.display_name"), text: $displayName)
                    .textInputAutocapitalization(.words)
                    .disableAutocorrection(false)
                    .font(.subheadline)
                    .padding(.horizontal, RulyxSpacing.md)
                    .padding(.vertical, 10)
                    .frame(minHeight: 44)

                sectionDivider

                TextEditor(text: $description)
                    .font(.subheadline)
                    .frame(minHeight: 90)
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, RulyxSpacing.xs)
                    .padding(.vertical, RulyxSpacing.xs)
            }
            .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
        }
    }

    private var saveSection: some View {
        Button {
            Task { await saveProfile() }
        } label: {
            HStack {
                Spacer()
                Text(loc("profile.edit.save"))
                Spacer()
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.rulyxPrimary)
        .disabled(isSaving)
    }

    // MARK: - Helpers

    private var sectionDivider: some View {
        Rectangle()
            .fill(Color.rulyxSeparator)
            .frame(height: 1)
            .padding(.leading, RulyxSpacing.md)
    }

    private func avatarPlaceholder(size: CGFloat) -> some View {
        Circle()
            .fill(Color.skyPrimary.opacity(0.16))
            .frame(width: size, height: size)
            .overlay {
                Text(account.displayName.prefix(1).uppercased())
                    .font(.title2.weight(.bold))
                    .foregroundStyle(Color.skyPrimary)
            }
    }

    private var bannerPlaceholder: some View {
        RoundedRectangle(cornerRadius: RulyxRadius.button, style: .continuous)
            .fill(Color.rulyxInset)
            .frame(maxWidth: .infinity)
            .frame(height: 96)
            .overlay {
                Image(systemName: "photo.badge.plus")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
    }

    // MARK: - Data Loading

    private func loadCurrentRecord() async {
        defer { isLoading = false }

        // Pre-fill text fields from account store
        displayName = account.displayName
        description = ""

        // Try to get description from a fresh profile fetch
        do {
            let profile = try await container.profile.fetchProfile(
                did: account.did ?? account.handle,
                account: account,
                appPassword: appPassword
            )
            if displayName == account.handle, profile.displayName != nil {
                displayName = profile.displayName ?? account.displayName
            }
            description = profile.description ?? ""
            currentBannerURL = profile.bannerURL
        } catch {
            AppLogger.moderation.error("Failed to fetch profile for edit: \(error.localizedDescription, privacy: .public)")
        }

        // Fetch raw profile record to get current blob refs
        do {
            if let record = try await container.liveClient.fetchMyProfileRecord(account: account, appPassword: appPassword) {
                currentAvatarBlob = record.avatar
                currentBannerBlob = record.banner
            }
        } catch {
            // Record may not exist yet (new accounts); that's fine
            AppLogger.moderation.debug("No existing profile record: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func loadAvatar(from item: PhotosPickerItem?) async {
        guard let item else { return }
        if let data = try? await item.loadTransferable(type: Data.self) {
            avatarImageData = data
            removeAvatar = false
        }
    }

    private func loadBanner(from item: PhotosPickerItem?) async {
        guard let item else { return }
        if let data = try? await item.loadTransferable(type: Data.self) {
            bannerImageData = data
            removeBanner = false
        }
    }

    // MARK: - Save

    private func saveProfile() async {
        isSaving = true
        defer { isSaving = false }

        do {
            // 1. Upload new avatar if changed
            var avatarBlob: UploadedBlob?
            if let data = avatarImageData {
                let response = try await container.media.uploadBlob(
                    data: data,
                    mimeType: "image/jpeg",
                    account: account,
                    appPassword: appPassword,
                    progress: nil
                )
                avatarBlob = response.blob
            } else if removeAvatar {
                avatarBlob = nil // Will be nil in the record → avatar cleared
            } else {
                avatarBlob = currentAvatarBlob // Keep current
            }

            // 2. Upload new banner if changed
            var bannerBlob: UploadedBlob?
            if let data = bannerImageData {
                let response = try await container.media.uploadBlob(
                    data: data,
                    mimeType: "image/jpeg",
                    account: account,
                    appPassword: appPassword,
                    progress: nil
                )
                bannerBlob = response.blob
            } else if removeBanner {
                bannerBlob = nil // Will be nil in the record → banner cleared
            } else {
                bannerBlob = currentBannerBlob // Keep current
            }

            // 3. Build the complete profile record
            let record = ProfileRecord(
                displayName: displayName.nilIfBlank,
                description: description.nilIfBlank,
                avatar: avatarBlob,
                banner: bannerBlob,
                createdAt: ISO8601DateFormatter().string(from: .now)
            )

            // 4. Write the record
            try await container.profile.putProfileRecord(record, account: account, appPassword: appPassword)

            // 5. Refresh account store profile data
            await accountStore.refreshAccountProfiles(using: container.profile)

            dismiss()
        } catch {
            errorMessage = AppError.userMessage(from: error)
            showError = true
            AppLogger.moderation.error("Profile save failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
