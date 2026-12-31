import PhotosUI
import SwiftUI

// MARK: - ReplyComposerView

/// Composes a reply to a post — shows the parent post preview, a text editor
/// with character count, optional images, and posts via the Bluesky API.
struct ReplyComposerView: View {
    let account: AppAccount
    let appPassword: String
    let blueskyClient: LiveBlueskyClient
    let parentURI: String
    let parentCID: String
    let rootURI: String
    let rootCID: String
    var onComplete: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var postText = ""
    @State private var isPosting = false
    @State private var parentPost: RichPost?
    @State private var errorMessage: String?
    @State private var profileToShow: BlueskyActor?

    // Media attachments
    @State private var selectedItems: [PhotosPickerItem] = []
    @State private var selectedImages: [(data: Data, mimeType: String)] = []

    private let maxImages = 10
    private let maxChars = 300

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    if let parentPost {
                        parentPreview(parentPost)
                    }

                    TextEditor(text: $postText)
                        .font(.body)
                        .scrollContentBackground(.hidden)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .frame(minHeight: 100)
                        .overlay(alignment: .topLeading) {
                            if postText.isEmpty {
                                Text(loc("compose.placeholder"))
                                    .font(.body)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 20)
                                    .padding(.vertical, 14)
                                    .allowsHitTesting(false)
                            }
                        }

                    if !selectedImages.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: RulyxSpacing.sm) {
                                ForEach(Array(selectedImages.enumerated()), id: \.offset) { index, img in
                                    ZStack(alignment: .topTrailing) {
                                        if let uiImage = UIImage(data: img.data) {
                                            Image(uiImage: uiImage)
                                                .resizable()
                                                .scaledToFill()
                                                .frame(width: 72, height: 72)
                                                .clipped()
                                                .clipShape(RoundedRectangle(cornerRadius: RulyxRadius.button, style: .continuous))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: RulyxRadius.button, style: .continuous)
                                                        .strokeBorder(Color.rulyxCardBorder, lineWidth: 0.5)
                                                )
                                        }
                                        Button {
                                            selectedImages.remove(at: index)
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.caption2.weight(.bold))
                                                .foregroundStyle(.white)
                                                .frame(width: 20, height: 20)
                                                .background(Circle().fill(Color.black.opacity(0.65)))
                                                .overlay(Circle().strokeBorder(.white.opacity(0.22), lineWidth: 0.5))
                                                .frame(width: 44, height: 44)
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel(loc("actions.remove"))
                                        .offset(x: 14, y: -14)
                                    }
                                }
                            }
                            .padding(.horizontal, RulyxSpacing.md + 4)
                            .padding(.vertical, RulyxSpacing.sm)
                        }
                    }

                    if selectedImages.count < maxImages {
                        // `loc` is resolved here (MainActor) because PhotosPicker's
                        // label closure is nonisolated in the SDK.
                        let addImagesTitle = loc("compose.add_images")
                        PhotosPicker(
                            selection: $selectedItems,
                            maxSelectionCount: maxImages - selectedImages.count,
                            matching: .images
                        ) {
                            Label(addImagesTitle, systemImage: "photo.on.rectangle.angled")
                                .font(.subheadline)
                                .foregroundStyle(Color.skyPrimary)
                        }
                        .disabled(selectedImages.count >= maxImages)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    }

                    Divider()

                    HStack {
                        HStack(spacing: 2) {
                            Text("\(postText.count)")
                                .font(.caption.weight(.medium))
                                .monospacedDigit()
                                .foregroundStyle(postText.count > maxChars ? .red : postText.count > maxChars - 40 ? .orange : .secondary)
                            Text("/ \(maxChars)")
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        if let errorMessage {
                            Text(errorMessage)
                                .font(.caption)
                                .foregroundStyle(Color.errorRed)
                                .lineLimit(1)
                        }
                    }
                    .padding(.horizontal, RulyxSpacing.md + 4)
                    .padding(.vertical, RulyxSpacing.sm)
                }
            }
            .background(Color.rulyxCanvas)
            .pageTitle(loc("compose.reply_title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(loc("actions.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isPosting {
                        ProgressView()
                            .scaleEffect(0.8)
                    } else {
                        Button(loc("actions.reply")) {
                            Task { await post() }
                        }
                        .disabled(postText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isPosting)
                    }
                }
            }
        }
        .task {
            await loadParentPost()
        }
        .onChange(of: selectedItems) { _, newItems in
            Task { await handleImageSelection(newItems) }
        }
        .interactiveDismissDisabled(!postText.isEmpty || !selectedImages.isEmpty)
        .sheet(item: $profileToShow) { actor in
            NavigationStack {
                BlueskyProfileView(
                    member: BlueskyListMember(
                        recordURI: "profile:\(actor.did)",
                        actor: actor
                    ),
                    list: nil
                )
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(loc("actions.done")) { profileToShow = nil }
                    }
                }
            }
        }
    }

    /// Shows the parent post author, avatar, and truncated text.
    @ViewBuilder
    private func parentPreview(_ post: RichPost) -> some View {
        let author = post.safeAuthor
        VStack(alignment: .leading, spacing: 4) {
            Button {
                profileToShow = BlueskyActor(
                    did: author.did ?? author.handle ?? "",
                    handle: author.handle ?? "",
                    displayName: author.displayName,
                    avatarURL: author.avatar.flatMap(URL.init)
                )
            } label: {
                HStack(spacing: 6) {
                    if let avatar = author.avatar.flatMap(URL.init) {
                        AsyncImage(url: avatar) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
                            Circle().fill(Color.skyPrimary.opacity(0.16))
                        }
                        .frame(width: 24, height: 24)
                        .clipShape(Circle())
                    }
                    Text(author.displayName ?? author.handle ?? "")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                    if let handle = author.handle {
                        Text("@\(handle)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            }
            .buttonStyle(.plain)
            if let text = post.safeRecord.text, !text.isEmpty {
                PostTextContent(
                    text: text,
                    onOpenProfile: { handle in openProfile(handle) },
                    font: .subheadline,
                    lineLimit: 4,
                    foregroundStyle: .secondary
                )
            }
            if let embed = post.embed {
                PostEmbedView(embed: embed)
                    .padding(.top, 4)
            }
        }
        .padding(RulyxSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.rulyxCard, in: RoundedRectangle(cornerRadius: RulyxRadius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: RulyxRadius.card, style: .continuous)
                .strokeBorder(Color.rulyxCardBorder, lineWidth: 1)
        )
        .padding(.horizontal, RulyxSpacing.md + 4)
        .padding(.top, RulyxSpacing.sm)
        .padding(.bottom, RulyxSpacing.xxs)
    }

    // MARK: - Image Handling

    private func handleImageSelection(_ items: [PhotosPickerItem]) async {
        for item in items where selectedImages.count < maxImages {
            guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
            let mime = item.supportedContentTypes.first?.preferredMIMEType ?? "image/jpeg"
            selectedImages.append((data: data, mimeType: mime))
        }
        selectedItems = []
    }

    private func openProfile(_ handle: String) {
        Task {
            do {
                let did = try await blueskyClient.resolveHandle(handle)
                profileToShow = BlueskyActor(did: did, handle: handle, displayName: nil)
            } catch {
                profileToShow = BlueskyActor(did: handle, handle: handle, displayName: nil)
            }
        }
    }

    /// Fetches the parent post from the API to display as context.
    private func loadParentPost() async {
        do {
            let response = try await blueskyClient.fetchPostThread(uri: parentURI, account: account, appPassword: appPassword)
            let node = response.thread
            parentPost = RichPost(
                uri: node.post.uri ?? parentURI,
                cid: node.post.cid,
                author: node.post.author,
                record: node.post.record,
                embed: node.post.embed,
                viewer: node.post.viewer,
                replyCount: node.post.replyCount,
                repostCount: node.post.repostCount,
                likeCount: node.post.likeCount,
                indexedAt: node.post.indexedAt
            )
        } catch {
            errorMessage = AppError.userMessage(from: error)
        }
    }

    /// Sends the reply via the Bluesky API and dismisses on success.
    private func post() async {
        let text = postText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        isPosting = true
        errorMessage = nil
        do {
            // Upload images first
            var attachments: [PostImageAttachment] = []
            for img in selectedImages {
                let response = try await blueskyClient.uploadBlob(data: img.data, mimeType: img.mimeType, account: account, appPassword: appPassword)
                attachments.append(PostImageAttachment(blob: response.blob, alt: ""))
            }

            _ = try await blueskyClient.createPost(
                text: text,
                images: attachments.isEmpty ? nil : attachments,
                video: nil,
                external: nil,
                replyTo: (parentURI: parentURI, parentCID: parentCID, rootURI: rootURI, rootCID: rootCID),
                quote: nil,
                threadGate: nil,
                allowQuoting: true,
                account: account,
                appPassword: appPassword
            )
            onComplete?()
            dismiss()
        } catch {
            errorMessage = AppError.userMessage(from: error)
            AppLogger.moderation.error("Reply failed: \(error.localizedDescription, privacy: .public)")
        }
        isPosting = false
    }
}
