import Foundation

/// JSON file-based cache for relationship data (followers/following lists),
/// keyed by account identifier and relationship type. Stores data in the
/// app's caches directory.
///
/// File operations are serialised on a dedicated utility queue. The async
/// entry points (`loadAsync`, `saveAsync`, `saveInBackground`) decode/encode
/// and read/write off the main actor — relationship lists can hold thousands
/// of actors, so doing this on the main thread visibly stalled the UI.
/// `clear`/`clearAll` synchronise on the same queue so a queued write cannot
/// resurrect a cache entry that was just cleared (e.g. on account switch).
enum RelationshipCache {
    private static let queue = DispatchQueue(label: "com.ajung.RULYX.RelationshipCache", qos: .utility)

    /// Dedicated subdirectory so `clearAll()` cannot delete sibling cache files.
    private static var cachesDirectory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("com.ajung.RULYX/relationships")
    }

    private static func fileURL(forKey key: String) -> URL {
        cachesDirectory.appendingPathComponent("\(key).json")
    }

    // MARK: - Synchronous API (tests, ordering-sensitive callers)

    static func load(forKey key: String) -> [BlueskyActor] {
        queue.sync { loadSync(forKey: key) }
    }

    static func save(_ actors: [BlueskyActor], forKey key: String) {
        queue.sync { saveSync(actors, forKey: key) }
    }

    static func clear(forKey key: String) {
        queue.sync {
            let url = fileURL(forKey: key)
            do {
                try FileManager.default.removeItem(at: url)
            } catch {
                AppLogger.persistence.error("RelationshipCache clear failed for key \(key, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    static func clearAll() {
        queue.sync {
            guard FileManager.default.fileExists(atPath: cachesDirectory.path) else { return }
            do {
                try FileManager.default.removeItem(at: cachesDirectory)
            } catch {
                AppLogger.persistence.error("RelationshipCache clearAll failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    // MARK: - Async API (off-main IO)

    /// Async variant — runs file IO off the main actor.
    static func loadAsync(forKey key: String) async -> [BlueskyActor] {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: loadSync(forKey: key))
            }
        }
    }

    /// Async variant — runs file IO off the main actor.
    static func saveAsync(_ actors: [BlueskyActor], forKey key: String) async {
        await withCheckedContinuation { continuation in
            queue.async {
                saveSync(actors, forKey: key)
                continuation.resume()
            }
        }
    }

    /// Enqueues the write without awaiting it. The block is queued
    /// synchronously, so a following `clear`/`clearAll` always runs after it.
    nonisolated static func saveInBackground(_ actors: [BlueskyActor], forKey key: String) {
        queue.async {
            saveSync(actors, forKey: key)
        }
    }

    // MARK: - Private

    private static func loadSync(forKey key: String) -> [BlueskyActor] {
        let url = fileURL(forKey: key)
        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode([BlueskyActor].self, from: data)
        } catch {
            let nsError = error as NSError
            if nsError.domain != NSCocoaErrorDomain || nsError.code != NSFileReadNoSuchFileError {
                AppLogger.persistence.error("RelationshipCache load failed for key \(key, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
            return []
        }
    }

    private static func saveSync(_ actors: [BlueskyActor], forKey key: String) {
        let url = fileURL(forKey: key)
        do {
            try FileManager.default.createDirectory(at: cachesDirectory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(actors)
            try data.write(to: url, options: .atomic)
        } catch {
            AppLogger.persistence.error("RelationshipCache save failed for key \(key, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }
}
