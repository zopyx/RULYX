import Foundation
import Observation

/// ViewModel that scans the user's recent feed posts and their threads to
/// collect direct replies from other accounts.
@MainActor
@Observable
final class DirectRepliesViewModel {
    // MARK: - Properties

    /// All discovered replies to the user's posts, deduplicated and sorted newest-first.
    private(set) var entries: [RichFeedEntry] = []
    /// True while the initial load is in progress.
    private(set) var isLoading = false
    /// True while loading more replies.
    private(set) var isLoadingMore = false
    /// False when no more user posts are available to scan.
    private(set) var hasMore = true
    /// User-facing error message.
    var errorMessage: String?
    /// True when the last failure was caused by the search account having blocked the inspected
    /// profile ("Requester has blocked actor") — the view uses this to fall back to the active
    /// account or to explain the situation.
    private(set) var requesterBlockedError = false
    /// Localized progress label shown during scanning.
    private(set) var progressLabel: String?

    // MARK: - Private Properties

    /// Cursor for paginating through the user's author feed.
    private var feedCursor: String?
    /// The DID of the user whose direct replies are being found.
    private let did: String
    /// Maximum number of user posts to scan for replies.
    private let maxPosts = 100

    // MARK: - Init

    init(did: String) {
        self.did = did
    }

    // MARK: - Public Methods

    /// Resets all state back to initial values.
    func reset() {
        entries = []
        feedCursor = nil
        hasMore = true
        errorMessage = nil
        requesterBlockedError = false
    }

    /// Loads replies by scanning the user's author feed and overlapping thread
    /// fetches with subsequent feed-page fetches.
    func load(account: AppAccount, appPassword: String, using client: LiveBlueskyClient) async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        requesterBlockedError = false
        progressLabel = loc("directreplies.scanning_posts")
        defer {
            isLoading = false
            progressLabel = nil
        }
        do {
            guard !Task.isCancelled else { return }
            entries = []
            feedCursor = nil
            hasMore = true
            let (myPosts, replies, finalCursor) = try await fetchPostsAndRepliesPipelined(
                account: account,
                appPassword: appPassword,
                using: client
            )
            feedCursor = finalCursor
            entries = deduplicateAndSort(replies)
            hasMore = !myPosts.isEmpty
        } catch {
            guard !AppError.isCancellation(error) else { return }
            feedCursor = nil
            hasMore = false
            recordFailure(error)
            AppLogger.moderation.error("Failed to load direct replies: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Loads the next batch of replies from additional user posts.
    func loadMore(account: AppAccount, appPassword: String, using client: LiveBlueskyClient) async {
        guard !isLoadingMore, feedCursor != nil else { return }
        isLoadingMore = true
        requesterBlockedError = false
        progressLabel = loc("directreplies.scanning_posts")
        defer {
            isLoadingMore = false
            progressLabel = nil
        }
        do {
            guard !Task.isCancelled else { return }
            let (morePosts, moreReplies, finalCursor) = try await fetchPostsAndRepliesPipelined(
                account: account,
                appPassword: appPassword,
                using: client
            )
            feedCursor = finalCursor
            let existingURIs = Set(entries.map(\.post.uri))
            let newEntries = moreReplies.filter { !existingURIs.contains($0.post.uri) }
            entries = deduplicateAndSort(entries + newEntries)
            hasMore = !morePosts.isEmpty
        } catch {
            guard !AppError.isCancellation(error) else { return }
            recordFailure(error)
            AppLogger.moderation.error("Failed to load more direct replies: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Pull-to-refresh: reloads all replies from scratch, preserving cursor on failure.
    func refresh(account: AppAccount, appPassword: String, using client: LiveBlueskyClient) async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        requesterBlockedError = false
        let oldCursor = feedCursor
        feedCursor = nil
        hasMore = true
        progressLabel = loc("directreplies.scanning_posts")
        defer {
            isLoading = false
            progressLabel = nil
        }
        do {
            guard !Task.isCancelled else { return }
            entries = []
            let (myPosts, replies, finalCursor) = try await fetchPostsAndRepliesPipelined(
                account: account,
                appPassword: appPassword,
                using: client
            )
            feedCursor = finalCursor
            entries = deduplicateAndSort(replies)
            hasMore = !myPosts.isEmpty
        } catch {
            guard !AppError.isCancellation(error) else { return }
            feedCursor = oldCursor
            recordFailure(error)
            AppLogger.moderation.error("Failed to refresh direct replies: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Private Helpers

    /// Maps a failure to the user-facing message. When the AppView rejects the request because
    /// the search account has blocked the inspected profile ("Requester has blocked actor"),
    /// show an actionable hint instead of the raw XRPC text and flag it for the view so it can
    /// fall back to the active account.
    private func recordFailure(_ error: Error) {
        let raw = AppError.userMessage(from: error)
        let blocked = raw.localizedCaseInsensitiveContains("Requester has blocked actor")
            || error.localizedDescription.localizedCaseInsensitiveContains("Requester has blocked actor")
        requesterBlockedError = blocked
        errorMessage = blocked ? loc("directreplies.error.search_blocked") : raw
    }

    /// Removes duplicate URIs and sorts newest-first by post creation date.
    private func deduplicateAndSort(_ entries: [RichFeedEntry]) -> [RichFeedEntry] {
        var seen = Set<String>()
        let deduped = entries.filter { seen.insert($0.post.uri).inserted }
        return deduped.sorted { a, b in
            let dateA = parseDate(a.post.safeRecord.createdAt) ?? .distantPast
            let dateB = parseDate(b.post.safeRecord.createdAt) ?? .distantPast
            return dateA > dateB
        }
    }

    /// Phase 1 + 2 pipelined: collect the user's posts page-by-page and overlap
    /// fetching replies for each page with loading the next author-feed page.
    /// Returns the collected posts, the collected replies, and the final cursor.
    private func fetchPostsAndRepliesPipelined(
        account: AppAccount,
        appPassword: String,
        using client: LiveBlueskyClient
    ) async throws -> ([RichFeedEntry], [RichFeedEntry], String?) {
        var allPosts: [RichFeedEntry] = []
        var allReplies: [RichFeedEntry] = []
        var pagesChecked = 0
        var localCursor = feedCursor
        var previousRepliesTask: Task<[RichFeedEntry], Error>?

        while pagesChecked < 5, !Task.isCancelled, allPosts.count < maxPosts {
            progressLabel = loc("directreplies.fetching_page")
                .replacingOccurrences(of: "{n}", with: "\(pagesChecked + 1)")
            let response = try await client.fetchRichFeed(
                did: did,
                cursor: localCursor,
                account: account,
                appPassword: appPassword
            )

            let myPosts = response.feed.filter { $0.post.author?.did == did }
            allPosts += myPosts
            pagesChecked += 1

            // Await replies fetched for the previous page while this page is fresh.
            if let task = previousRepliesTask {
                allReplies += try await task.value
                previousRepliesTask = nil
            }

            // Start fetching replies for the current page in parallel with the
            // next author-feed page fetch.
            if !myPosts.isEmpty {
                let postsToFetch = myPosts
                previousRepliesTask = Task {
                    try await self.fetchReplies(for: postsToFetch, account: account, appPassword: appPassword, using: client)
                }
            }

            guard let next = response.cursor, !next.isEmpty else {
                localCursor = nil
                break
            }
            localCursor = next
        }

        // Await the final batch of replies.
        if let task = previousRepliesTask {
            allReplies += try await task.value
        }

        return (Array(allPosts.prefix(maxPosts)), allReplies, localCursor)
    }

    /// Phase 2: For each user post, fetch the thread (depth 3) and collect replies by other accounts.
    /// Processes posts in batches of 5 using a task group for parallelism.
    private func fetchReplies(for myPosts: [RichFeedEntry], account: AppAccount, appPassword: String, using client: LiveBlueskyClient) async throws -> [RichFeedEntry] {
        let uris = myPosts.map(\.post.uri)
        var allReplies: [RichFeedEntry] = []
        let batchSize = 5

        for batchStart in stride(from: 0, to: uris.count, by: batchSize) {
            guard !Task.isCancelled else { return allReplies }
            let batchEnd = min(batchStart + batchSize, uris.count)
            let batch = Array(uris[batchStart ..< batchEnd])

            var batchResults: [RichFeedEntry] = []

            try await withThrowingTaskGroup(of: [RichFeedEntry].self) { group in
                for uri in batch {
                    group.addTask {
                        try await self.fetchRepliesForPost(uri: uri, account: account, appPassword: appPassword, using: client)
                    }
                }

                for try await result in group {
                    batchResults += result
                }
            }

            allReplies += batchResults

            let fetchedSoFar = min(batchEnd, uris.count)
            progressLabel = loc("directreplies.scanning_progress")
                .replacingOccurrences(of: "{n}", with: "\(fetchedSoFar)")
                .replacingOccurrences(of: "{total}", with: "\(uris.count)")
        }

        return allReplies
    }

    /// Fetches a single post thread (depth 3) and extracts replies not authored by the user.
    private func fetchRepliesForPost(uri: String, account: AppAccount, appPassword: String, using client: LiveBlueskyClient) async throws -> [RichFeedEntry] {
        let response: GetPostThreadResponse
        do {
            response = try await client.fetchPostThread(uri: uri, depth: 3, account: account, appPassword: appPassword)
        } catch {
            AppLogger.moderation.error("Thread fetch failed for \(uri): \(error.localizedDescription, privacy: .public)")
            return []
        }

        var results: [RichFeedEntry] = []
        collectReplies(from: response.thread, myDID: did, into: &results)
        return results
    }

    /// Recursively collects reply posts whose author is different from the user.
    private func collectReplies(from node: ThreadNode, myDID: String, into results: inout [RichFeedEntry]) {
        guard let replies = node.replies else { return }
        for replyNode in replies {
            guard !Task.isCancelled else { return }
            let authorDID = replyNode.post.author?.did
            if authorDID != nil, authorDID != myDID {
                let entry = RichFeedEntry(threadPost: replyNode.post)
                results.append(entry)
            }
            collectReplies(from: replyNode, myDID: myDID, into: &results)
        }
    }
}
