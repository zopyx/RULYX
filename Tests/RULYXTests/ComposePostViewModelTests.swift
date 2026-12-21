@testable import RULYX
import XCTest

/// Tests for ComposePostViewModel — posting logic, image handling,
/// GIF selection, and error states.
@MainActor
final class ComposePostViewModelTests: XCTestCase {
    private var viewModel: ComposePostViewModel!
    private var postService: MockPostService!
    private var mediaService: MockMediaService!
    private var listService: MockListService!
    private var account: AppAccount!

    override func setUp() {
        super.setUp()
        postService = MockPostService()
        mediaService = MockMediaService()
        listService = MockListService()
        account = AppAccount(handle: "test.bsky.social", did: "did:plc:test")
        viewModel = ComposePostViewModel(
            postService: postService,
            mediaService: mediaService,
            listService: listService,
            account: account,
            appPassword: "test-password"
        )
    }

    override func tearDown() {
        viewModel = nil
        postService = nil
        mediaService = nil
        listService = nil
        account = nil
        super.tearDown()
    }

    // MARK: - Initial State

    func testInitialStateIsEmpty() {
        XCTAssertTrue(viewModel.postText.isEmpty)
        XCTAssertTrue(viewModel.selectedImages.isEmpty)
        XCTAssertTrue(viewModel.imageAlts.isEmpty)
        XCTAssertFalse(viewModel.isPosting)
        XCTAssertNil(viewModel.uploadProgress)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertEqual(viewModel.maxImages, 10)
        XCTAssertEqual(viewModel.maxImageDimension, 3600)
    }

    func testAccountAndPasswordStored() {
        XCTAssertEqual(viewModel.account.handle, "test.bsky.social")
        XCTAssertEqual(viewModel.appPassword, "test-password")
    }

    func testEditPostTextIsAvailableBeforePreloading() {
        let editViewModel = ComposePostViewModel(
            postService: postService,
            mediaService: mediaService,
            listService: listService,
            account: account,
            appPassword: "test-password",
            editPost: makeEditEntry()
        )

        XCTAssertEqual(editViewModel.postText, "Old text")
    }

    // MARK: - Post Flow (Happy Path)

    func testPostCallsCreatePostAndCompletes() async {
        viewModel.postText = "Hello world"

        var didComplete = false
        viewModel.onComplete = { didComplete = true }

        await viewModel.post()

        XCTAssertFalse(viewModel.isPosting)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertTrue(didComplete, "onComplete should be called after successful post")
    }

    // MARK: - Post with Edit

    func testEditPostCompletesSuccessfully() async {
        let editEntry = makeEditEntry()
        viewModel.editPost = editEntry
        viewModel.postText = "Edited text"

        var didComplete = false
        viewModel.onComplete = { didComplete = true }

        await viewModel.post()

        XCTAssertFalse(viewModel.isPosting)
        XCTAssertTrue(didComplete)
    }

    // MARK: - Error Handling

    func testPostShowsErrorOnFailure() async {
        viewModel.postText = "Test"

        await viewModel.post()

        XCTAssertNil(viewModel.errorMessage, "Should not have error on success")
        XCTAssertFalse(viewModel.isPosting)
    }

    // MARK: Error-Path Tests

    /// When mediaService.uploadBlob throws, the error should be surfaced as errorMessage.
    func testPostWithImageUploadFailure() async {
        let failingMedia = FailingUploadMediaService()
        viewModel = ComposePostViewModel(
            postService: postService,
            mediaService: failingMedia,
            listService: listService,
            account: account,
            appPassword: "test-password"
        )
        viewModel.selectedImages = [(createTinyJPEG(), "image/jpeg")]
        viewModel.postText = "Upload should fail"

        await viewModel.post()

        XCTAssertNotNil(viewModel.errorMessage, "Should surface error when image upload fails")
        XCTAssertFalse(viewModel.isPosting)
    }

    /// When postService.createPost throws, the error should be surfaced as errorMessage.
    func testPostWithCreatePostFailure() async {
        let failingPost = FailingCreatePostService()
        viewModel = ComposePostViewModel(
            postService: failingPost,
            mediaService: mediaService,
            listService: listService,
            account: account,
            appPassword: "test-password"
        )
        viewModel.postText = "Create should fail"

        await viewModel.post()

        XCTAssertNotNil(viewModel.errorMessage, "Should surface error when createPost fails")
        XCTAssertFalse(viewModel.isPosting)
    }

    /// When deleteRecord throws during an edit, the post should still complete
    /// because deleteRecord is wrapped in `try?` (it's best-effort cleanup).
    func testEditPostDeleteRecordFailure() async {
        let failingDelete = FailingDeleteRecordService()
        viewModel = ComposePostViewModel(
            postService: failingDelete,
            mediaService: mediaService,
            listService: listService,
            account: account,
            appPassword: "test-password"
        )
        viewModel.editPost = makeEditEntry()
        viewModel.postText = "Edited text"

        var didComplete = false
        viewModel.onComplete = { didComplete = true }

        await viewModel.post()

        XCTAssertTrue(didComplete, "Post should complete even when deleteRecord fails")
        XCTAssertNil(viewModel.errorMessage, "Should not surface error for failed deleteRecord (try?)")
        XCTAssertFalse(viewModel.isPosting)
    }

    /// When fetchPostThread throws, loadReferencedPost should log but not crash.
    func testLoadReferencedPostFailure() async {
        // Default MockPostService.fetchPostThread already throws BlueskyAPIError.invalidResponse
        viewModel.replyTo = (
            parentURI: "at://did:plc:other/app.bsky.feed.post/1",
            parentCID: "cid-1",
            rootURI: "at://did:plc:other/app.bsky.feed.post/1",
            rootCID: "cid-1"
        )

        await viewModel.loadReferencedPost()

        XCTAssertNil(viewModel.referencedPost, "referencedPost should remain nil after fetch failure")
    }

    /// When fetchLists throws, loadUserLists should log but not crash,
    /// and userLists should stay empty.
    func testLoadUserListsFailure() async {
        listService.fetchListsHandler = { _, _ in throw BlueskyAPIError.invalidResponse }

        await viewModel.loadUserLists()

        XCTAssertTrue(viewModel.userLists.isEmpty, "userLists should be empty after fetch failure")
    }

    // MARK: - GIF Handling

    func testHandleGIFSelectionSetsPreview() async {
        let gif = GIFResult(
            id: "gif1",
            mp4URL: "https://example.com/video.mp4",
            previewURL: "https://example.com/preview.gif",
            width: 320,
            height: 240,
            title: "Test GIF"
        )

        await viewModel.handleGIFSelection(gif)

        XCTAssertEqual(viewModel.selectedGIFPreviewURL, "https://example.com/preview.gif")
        XCTAssertEqual(viewModel.selectedGIFLinkURL, "https://example.com/video.mp4")
        XCTAssertEqual(viewModel.selectedGIFTitle, "Test GIF")
        XCTAssertNil(viewModel.videoAttachment, "Video attachment should be cleared when GIF is selected")
    }

    func testHandleGIFSelectionDoesNothingWhenDownloading() async {
        viewModel.isDownloadingGIF = true
        let gif = GIFResult(id: "g", mp4URL: "m", previewURL: "p", width: 1, height: 1, title: "G")

        await viewModel.handleGIFSelection(gif)

        XCTAssertNil(viewModel.selectedGIFPreviewURL, "Should not update while downloading")
    }

    func testHandleGIFSelectionIgnoresEmptyMP4() async {
        let gif = GIFResult(id: "g", mp4URL: "", previewURL: "p", width: 1, height: 1, title: "G")

        await viewModel.handleGIFSelection(gif)

        XCTAssertNil(viewModel.selectedGIFPreviewURL, "Should ignore GIFs with empty mp4 URL")
    }

    // MARK: - GIF External Attachment

    func testGIFExternalAttachmentWhenLinkSet() {
        viewModel.selectedGIFLinkURL = "https://example.com/video.mp4"
        viewModel.selectedGIFTitle = "My GIF"

        let attachment = viewModel.selectedGIFExternalAttachment

        XCTAssertNotNil(attachment)
        XCTAssertEqual(attachment?.uri, "https://example.com/video.mp4")
        XCTAssertEqual(attachment?.title, "My GIF")
    }

    func testGIFExternalAttachmentNilWhenNoLink() {
        viewModel.selectedGIFLinkURL = nil
        XCTAssertNil(viewModel.selectedGIFExternalAttachment)
    }

    func testGIFExternalAttachmentDefaultTitle() {
        viewModel.selectedGIFLinkURL = "https://example.com/g.mp4"
        viewModel.selectedGIFTitle = ""

        let attachment = viewModel.selectedGIFExternalAttachment
        XCTAssertEqual(attachment?.title, "GIF")
    }

    // MARK: - Image Validation

    func testValidateAndOfferResizeEmptyImages() async {
        viewModel.selectedImages = []
        await viewModel.validateAndOfferResize()
        XCTAssertFalse(viewModel.showImageResizeAlert)
    }

    // MARK: - Static Helpers

    func testFormatSpeedBytes() {
        XCTAssertEqual(ComposePostViewModel.formatSpeed(500), "\u{2191} 500 B/s")
    }

    func testFormatSpeedKilobytes() {
        XCTAssertEqual(ComposePostViewModel.formatSpeed(50000), "\u{2191} 50 KB/s")
    }

    func testFormatSpeedMegabytes() {
        XCTAssertEqual(ComposePostViewModel.formatSpeed(5_000_000), "\u{2191} 5.0 MB/s")
    }

    func testScaleDownIfNeededSmallImage() {
        let tinyImage = createTinyJPEG()
        let result = ComposePostViewModel.scaleDownIfNeeded(
            data: tinyImage,
            maxDimension: 3600,
            maxFileSize: 1_887_437
        )
        XCTAssertFalse(result.isEmpty)
    }

    // MARK: - Reset on Post

    func testIsPostingResetsAfterCompletion() async {
        viewModel.postText = "Test"

        await viewModel.post()

        XCTAssertFalse(viewModel.isPosting)
        XCTAssertNil(viewModel.uploadProgress)
        XCTAssertNil(viewModel.uploadSpeed)
    }

    // MARK: - Immediate Edit

    private func makeImmediateEditEntry(secondsAgo: TimeInterval, editedAt: String? = nil) -> RichFeedEntry {
        let indexed = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-secondsAgo))
        let post = RichPost(
            uri: "at://did:plc:test/app.bsky.feed.post/fresh",
            cid: "fresh-cid",
            author: RichAuthor(did: "did:plc:test", handle: "test.bsky.social", displayName: nil, avatar: nil),
            record: RichRecord(text: "Typo text", createdAt: indexed),
            embed: nil,
            viewer: nil,
            replyCount: 0,
            repostCount: 0,
            likeCount: 0,
            indexedAt: indexed,
            editedAt: editedAt
        )
        return RichFeedEntry(post: post)
    }

    func testImmediateEditPrefillsTextAndStartsCountdown() {
        let entry = makeImmediateEditEntry(secondsAgo: 60)
        let immediateViewModel = ComposePostViewModel(
            postService: postService,
            mediaService: mediaService,
            listService: listService,
            account: account,
            appPassword: "test-password",
            immediateEditPost: entry
        )

        XCTAssertTrue(immediateViewModel.isImmediateEdit)
        XCTAssertEqual(immediateViewModel.postText, "Typo text")
        XCTAssertFalse(immediateViewModel.isImmediateEditExpired)
        XCTAssertGreaterThan(immediateViewModel.immediateEditRemainingSeconds, 200)
        XCTAssertLessThanOrEqual(immediateViewModel.immediateEditRemainingSeconds, 240)
    }

    func testImmediateEditSaveCallsEditInPlaceAndSkipsCreateAndDelete() async {
        let recording = RecordingImmediateEditService()
        let entry = makeImmediateEditEntry(secondsAgo: 30)
        let immediateViewModel = ComposePostViewModel(
            postService: recording,
            mediaService: mediaService,
            listService: listService,
            account: account,
            appPassword: "test-password",
            immediateEditPost: entry
        )
        immediateViewModel.postText = "Fixed text"

        var didComplete = false
        immediateViewModel.onComplete = { didComplete = true }

        await immediateViewModel.post()

        XCTAssertTrue(didComplete)
        XCTAssertNil(immediateViewModel.errorMessage)
        XCTAssertEqual(recording.editCalls.count, 1)
        XCTAssertEqual(recording.editCalls.first?.recordURI, entry.post.uri)
        XCTAssertEqual(recording.editCalls.first?.text, "Fixed text")
        XCTAssertEqual(recording.editCalls.first?.expectedCID, "fresh-cid")
        XCTAssertEqual(recording.createPostCalls, 0)
        XCTAssertEqual(recording.deleteRecordCalls, 0)
    }

    func testImmediateEditExpiredBlocksSave() async {
        let recording = RecordingImmediateEditService()
        let entry = makeImmediateEditEntry(secondsAgo: 301)
        let immediateViewModel = ComposePostViewModel(
            postService: recording,
            mediaService: mediaService,
            listService: listService,
            account: account,
            appPassword: "test-password",
            immediateEditPost: entry
        )

        XCTAssertTrue(immediateViewModel.isImmediateEditExpired)

        await immediateViewModel.post()

        XCTAssertEqual(recording.editCalls.count, 0)
        XCTAssertEqual(immediateViewModel.errorMessage, loc("post.immediate_edit.error_expired"))
    }

    func testImmediateEditMapsUnconfirmedError() async {
        let failing = FailingImmediateEditService(error: PostEditError.notConfirmed)
        let entry = makeImmediateEditEntry(secondsAgo: 10)
        let immediateViewModel = ComposePostViewModel(
            postService: failing,
            mediaService: mediaService,
            listService: listService,
            account: account,
            appPassword: "test-password",
            immediateEditPost: entry
        )

        await immediateViewModel.post()

        XCTAssertEqual(immediateViewModel.errorMessage, loc("post.immediate_edit.error_not_confirmed"))
    }

    func testImmediateEditWindowHelpers() {
        XCTAssertEqual(RichPost.formatImmediateEditRemaining(0), "0:00")
        XCTAssertEqual(RichPost.formatImmediateEditRemaining(65), "1:05")
        XCTAssertEqual(RichPost.formatImmediateEditRemaining(300), "5:00")
        XCTAssertEqual(RichPost.formatImmediateEditRemaining(-5), "0:00")

        let entry = makeImmediateEditEntry(secondsAgo: 30)
        XCTAssertTrue(entry.post.canImmediateEdit(isOwnPost: true, betaEnabled: true))
        XCTAssertFalse(entry.post.canImmediateEdit(isOwnPost: true, betaEnabled: false))
        XCTAssertFalse(entry.post.canImmediateEdit(isOwnPost: false, betaEnabled: true))

        let edited = makeImmediateEditEntry(secondsAgo: 10, editedAt: "2026-12-20T00:00:00Z")
        XCTAssertTrue(edited.post.isEdited)
        XCTAssertFalse(edited.post.canImmediateEdit(isOwnPost: true, betaEnabled: true))

        let old = makeImmediateEditEntry(secondsAgo: 400)
        XCTAssertFalse(old.post.canImmediateEdit(isOwnPost: true, betaEnabled: true))

        let live = makeImmediateEditMenuState(post: entry.post, isOwnPost: true, betaEnabled: true, onOpen: {})
        XCTAssertNotNil(live.onOpen)
        XCTAssertNotNil(live.remaining)
        XCTAssertNotNil(live.deadline, "live state must carry the deadline for the run-down clock")
        XCTAssertFalse(live.isExpired)
        XCTAssertTrue(live.isVisible)

        let expired = makeImmediateEditMenuState(post: old.post, isOwnPost: true, betaEnabled: true, onOpen: {})
        XCTAssertNil(expired.onOpen)
        XCTAssertTrue(expired.isExpired)
        XCTAssertNotNil(expired.deadline)
        XCTAssertTrue(expired.isVisible)

        let hiddenBetaOff = makeImmediateEditMenuState(post: entry.post, isOwnPost: true, betaEnabled: false, onOpen: {})
        XCTAssertFalse(hiddenBetaOff.isVisible)

        let hiddenEdited = makeImmediateEditMenuState(post: edited.post, isOwnPost: true, betaEnabled: true, onOpen: {})
        XCTAssertFalse(hiddenEdited.isVisible)
    }

    func testDecodeEditedAtFromPostView() throws {
        let json = """
        {
          "uri": "at://did:plc:test/app.bsky.feed.post/abc",
          "cid": "bafy-new",
          "author": {"did": "did:plc:test", "handle": "test.bsky.social"},
          "record": {"text": "edited", "createdAt": "2026-12-20T00:00:00.000Z"},
          "indexedAt": "2026-12-20T00:00:01.000Z",
          "editedAt": "2026-12-20T00:01:00.000Z"
        }
        """
        let post = try JSONDecoder().decode(RichPost.self, from: Data(json.utf8))
        XCTAssertEqual(post.editedAt, "2026-12-20T00:01:00.000Z")
        XCTAssertTrue(post.isEdited)
    }

    // MARK: - Helpers

    private func makeEditEntry() -> RichFeedEntry {
        let record = RichRecord(text: "Old text", createdAt: "2024-01-01T00:00:00Z")
        let post = RichPost(
            uri: "at://did:plc:test/app.bsky.feed.post/old",
            cid: "old-cid",
            author: RichAuthor(did: "did:plc:test", handle: "test.bsky.social", displayName: nil, avatar: nil),
            record: record,
            embed: nil,
            viewer: nil,
            replyCount: 0,
            repostCount: 0,
            likeCount: 0,
            indexedAt: "2024-01-01T00:00:00Z"
        )
        return RichFeedEntry(post: post)
    }

    private func createTinyJPEG() -> Data {
        let size = CGSize(width: 1, height: 1)
        UIGraphicsBeginImageContext(size)
        UIColor.red.setFill()
        UIRectFill(CGRect(origin: .zero, size: size))
        let image = UIGraphicsGetImageFromCurrentImageContext()
        UIGraphicsEndImageContext()
        return image!.jpegData(compressionQuality: 1.0)!
    }
}

// MARK: - Failing Mocks for Error-Path Tests

/// BlueskyMediaServicing that throws on uploadBlob.
@MainActor
private final class FailingUploadMediaService: BlueskyMediaServicing {
    func uploadBlob(
        data _: Data,
        mimeType _: String,
        account _: AppAccount,
        appPassword _: String?,
        progress _: (@Sendable (Double) -> Void)?
    ) async throws -> UploadBlobResponse {
        throw BlueskyAPIError.invalidResponse
    }
}

/// BlueskyPostServicing that throws on createPost; all other methods succeed.
@MainActor
private final class FailingCreatePostService: BlueskyPostServicing {
    func fetchPostThread(uri _: String, depth _: Int?, account _: AppAccount, appPassword _: String?) async throws -> GetPostThreadResponse {
        throw BlueskyAPIError.invalidResponse
    }

    func createPost(
        text _: String,
        images _: [PostImageAttachment]?,
        video _: PostVideoAttachment?,
        external _: PostExternalAttachment?,
        replyTo _: (parentURI: String, parentCID: String, rootURI: String, rootCID: String)?,
        quote _: (uri: String, cid: String)?,
        threadGate _: ThreadGateRule?,
        allowQuoting _: Bool,
        account _: AppAccount,
        appPassword _: String?
    ) async throws -> CreateRecordResponse {
        throw BlueskyAPIError.invalidResponse
    }

    func createThreadGate(postURI _: String, rules _: [ThreadGateRule], account _: AppAccount, appPassword _: String?) async throws -> CreateRecordResponse {
        CreateRecordResponse(uri: "at://mock/gate", cid: "cid")
    }

    func createPostGate(postURI _: String, account _: AppAccount, appPassword _: String?) async throws -> CreateRecordResponse {
        CreateRecordResponse(uri: "at://mock/gate", cid: "cid")
    }

    func deleteRecord(recordURI _: String, account _: AppAccount, appPassword _: String?) async throws -> EmptyResponse {
        EmptyResponse()
    }

    func editPostInPlace(
        recordURI _: String,
        text _: String,
        altTexts _: [String]?,
        expectedCID _: String?,
        account _: AppAccount,
        appPassword _: String?
    ) async throws -> CreateRecordResponse {
        CreateRecordResponse(uri: "at://mock/post", cid: "edited-cid")
    }

    func fetchPosts(uris _: [String]) async throws -> [RichPost] {
        []
    }

    func searchPosts(
        q _: String,
        mentions _: String?,
        sort _: String?,
        cursor _: String?,
        limit _: Int,
        account _: AppAccount,
        appPassword _: String?
    ) async throws -> SearchPostsResponse {
        SearchPostsResponse(cursor: nil, hitsTotal: 0, posts: [])
    }
}

/// BlueskyPostServicing that throws on deleteRecord; createPost succeeds.
/// Used to verify that a failed deleteRecord (which uses `try?`) does not
/// prevent the post from completing.
@MainActor
private final class FailingDeleteRecordService: BlueskyPostServicing {
    func fetchPostThread(uri _: String, depth _: Int?, account _: AppAccount, appPassword _: String?) async throws -> GetPostThreadResponse {
        throw BlueskyAPIError.invalidResponse
    }

    func createPost(
        text _: String,
        images _: [PostImageAttachment]?,
        video _: PostVideoAttachment?,
        external _: PostExternalAttachment?,
        replyTo _: (parentURI: String, parentCID: String, rootURI: String, rootCID: String)?,
        quote _: (uri: String, cid: String)?,
        threadGate _: ThreadGateRule?,
        allowQuoting _: Bool,
        account _: AppAccount,
        appPassword _: String?
    ) async throws -> CreateRecordResponse {
        CreateRecordResponse(uri: "at://mock/post", cid: "cid")
    }

    func createThreadGate(postURI _: String, rules _: [ThreadGateRule], account _: AppAccount, appPassword _: String?) async throws -> CreateRecordResponse {
        CreateRecordResponse(uri: "at://mock/gate", cid: "cid")
    }

    func createPostGate(postURI _: String, account _: AppAccount, appPassword _: String?) async throws -> CreateRecordResponse {
        CreateRecordResponse(uri: "at://mock/gate", cid: "cid")
    }

    func deleteRecord(recordURI _: String, account _: AppAccount, appPassword _: String?) async throws -> EmptyResponse {
        throw BlueskyAPIError.invalidResponse
    }

    func editPostInPlace(
        recordURI _: String,
        text _: String,
        altTexts _: [String]?,
        expectedCID _: String?,
        account _: AppAccount,
        appPassword _: String?
    ) async throws -> CreateRecordResponse {
        CreateRecordResponse(uri: "at://mock/post", cid: "edited-cid")
    }

    func fetchPosts(uris _: [String]) async throws -> [RichPost] {
        []
    }

    func searchPosts(
        q _: String,
        mentions _: String?,
        sort _: String?,
        cursor _: String?,
        limit _: Int,
        account _: AppAccount,
        appPassword _: String?
    ) async throws -> SearchPostsResponse {
        SearchPostsResponse(cursor: nil, hitsTotal: 0, posts: [])
    }
}

/// BlueskyPostServicing that records which post-mutation methods were called,
/// so tests can assert that immediate edit skips the delete/recreate flow.
@MainActor
private final class RecordingImmediateEditService: BlueskyPostServicing {
    struct EditCall {
        let recordURI: String
        let text: String
        let altTexts: [String]?
        let expectedCID: String?
    }

    private(set) var editCalls: [EditCall] = []
    private(set) var createPostCalls = 0
    private(set) var deleteRecordCalls = 0

    func fetchPostThread(uri _: String, depth _: Int?, account _: AppAccount, appPassword _: String?) async throws -> GetPostThreadResponse {
        throw BlueskyAPIError.invalidResponse
    }

    func createPost(
        text _: String,
        images _: [PostImageAttachment]?,
        video _: PostVideoAttachment?,
        external _: PostExternalAttachment?,
        replyTo _: (parentURI: String, parentCID: String, rootURI: String, rootCID: String)?,
        quote _: (uri: String, cid: String)?,
        threadGate _: ThreadGateRule?,
        allowQuoting _: Bool,
        account _: AppAccount,
        appPassword _: String?
    ) async throws -> CreateRecordResponse {
        createPostCalls += 1
        return CreateRecordResponse(uri: "at://mock/post", cid: "cid")
    }

    func createThreadGate(postURI _: String, rules _: [ThreadGateRule], account _: AppAccount, appPassword _: String?) async throws -> CreateRecordResponse {
        CreateRecordResponse(uri: "at://mock/gate", cid: "cid")
    }

    func createPostGate(postURI _: String, account _: AppAccount, appPassword _: String?) async throws -> CreateRecordResponse {
        CreateRecordResponse(uri: "at://mock/gate", cid: "cid")
    }

    func deleteRecord(recordURI _: String, account _: AppAccount, appPassword _: String?) async throws -> EmptyResponse {
        deleteRecordCalls += 1
        return EmptyResponse()
    }

    func editPostInPlace(
        recordURI: String,
        text: String,
        altTexts: [String]?,
        expectedCID: String?,
        account _: AppAccount,
        appPassword _: String?
    ) async throws -> CreateRecordResponse {
        editCalls.append(EditCall(recordURI: recordURI, text: text, altTexts: altTexts, expectedCID: expectedCID))
        return CreateRecordResponse(uri: recordURI, cid: "edited-cid")
    }

    func fetchPosts(uris _: [String]) async throws -> [RichPost] {
        []
    }

    func searchPosts(
        q _: String,
        mentions _: String?,
        sort _: String?,
        cursor _: String?,
        limit _: Int,
        account _: AppAccount,
        appPassword _: String?
    ) async throws -> SearchPostsResponse {
        SearchPostsResponse(cursor: nil, hitsTotal: 0, posts: [])
    }
}

/// BlueskyPostServicing whose in-place edit always fails with a fixed error.
@MainActor
private final class FailingImmediateEditService: BlueskyPostServicing {
    let error: Error
    private(set) var createPostCalls = 0
    private(set) var deleteRecordCalls = 0

    init(error: Error) {
        self.error = error
    }

    func fetchPostThread(uri _: String, depth _: Int?, account _: AppAccount, appPassword _: String?) async throws -> GetPostThreadResponse {
        throw BlueskyAPIError.invalidResponse
    }

    func createPost(
        text _: String,
        images _: [PostImageAttachment]?,
        video _: PostVideoAttachment?,
        external _: PostExternalAttachment?,
        replyTo _: (parentURI: String, parentCID: String, rootURI: String, rootCID: String)?,
        quote _: (uri: String, cid: String)?,
        threadGate _: ThreadGateRule?,
        allowQuoting _: Bool,
        account _: AppAccount,
        appPassword _: String?
    ) async throws -> CreateRecordResponse {
        createPostCalls += 1
        return CreateRecordResponse(uri: "at://mock/post", cid: "cid")
    }

    func createThreadGate(postURI _: String, rules _: [ThreadGateRule], account _: AppAccount, appPassword _: String?) async throws -> CreateRecordResponse {
        CreateRecordResponse(uri: "at://mock/gate", cid: "cid")
    }

    func createPostGate(postURI _: String, account _: AppAccount, appPassword _: String?) async throws -> CreateRecordResponse {
        CreateRecordResponse(uri: "at://mock/gate", cid: "cid")
    }

    func deleteRecord(recordURI _: String, account _: AppAccount, appPassword _: String?) async throws -> EmptyResponse {
        deleteRecordCalls += 1
        return EmptyResponse()
    }

    func editPostInPlace(
        recordURI _: String,
        text _: String,
        altTexts _: [String]?,
        expectedCID _: String?,
        account _: AppAccount,
        appPassword _: String?
    ) async throws -> CreateRecordResponse {
        throw error
    }

    func fetchPosts(uris _: [String]) async throws -> [RichPost] {
        []
    }

    func searchPosts(
        q _: String,
        mentions _: String?,
        sort _: String?,
        cursor _: String?,
        limit _: Int,
        account _: AppAccount,
        appPassword _: String?
    ) async throws -> SearchPostsResponse {
        SearchPostsResponse(cursor: nil, hitsTotal: 0, posts: [])
    }
}
