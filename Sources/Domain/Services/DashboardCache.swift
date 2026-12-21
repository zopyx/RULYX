import Foundation

/// Data persisted by the dashboard cache, containing lists, profile, and
/// blocking/blocked-by counts.
struct DashboardCacheData: Codable, Sendable {
    /// Cached moderation lists.
    let lists: [BlueskyList]
    /// Cached profile data.
    let profile: BlueskyProfile?
    /// Cached blocking count.
    let blockingCount: Int?
    /// Cached blocked-by count.
    let blockedByCount: Int?
}

/// JSON file-based cache for dashboard data, keyed by account identifier.
/// Stores/loads data from the app's caches directory.
///
/// All file operations are serialised on a dedicated utility queue. The async
/// entry points (`loadAsync`, `saveAsync`, `saveInBackground`) keep JSON
/// encoding/decoding and disk IO off the main actor so opening the Lists
/// dashboard never stalls the UI; `clear`/`clearAll` synchronise with that
/// queue so a queued write can never resurrect a cleared cache.
enum DashboardCache {
    private static let queue = DispatchQueue(label: "com.ajung.RULYX.DashboardCache", qos: .utility)

    /// Dedicated subdirectory so `clearAll()` cannot delete sibling cache files.
    private static var cachesDirectory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("com.ajung.RULYX/dashboard")
    }

    private static func fileURL(forKey key: String) -> URL {
        cachesDirectory.appendingPathComponent("dashboard_\(key).json")
    }

    // MARK: - Synchronous API (tests, ordering-sensitive callers)

    static func load(forKey key: String) -> DashboardCacheData? {
        queue.sync { loadSync(forKey: key) }
    }

    static func save(_ data: DashboardCacheData, forKey key: String) {
        queue.sync { saveSync(data, forKey: key) }
    }

    static func clear(forKey key: String) {
        queue.sync {
            let url = fileURL(forKey: key)
            do {
                try FileManager.default.removeItem(at: url)
            } catch {
                AppLogger.persistence.error("DashboardCache clear failed for key \(key, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    static func clearAll() {
        queue.sync {
            guard FileManager.default.fileExists(atPath: cachesDirectory.path) else { return }
            do {
                try FileManager.default.removeItem(at: cachesDirectory)
            } catch {
                AppLogger.persistence.error("DashboardCache clearAll failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    // MARK: - Async API (off-main IO)

    /// Async variant — runs file IO off the main actor to avoid UI jank.
    static func loadAsync(forKey key: String) async -> DashboardCacheData? {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: loadSync(forKey: key))
            }
        }
    }

    /// Async variant — runs file IO off the main actor.
    static func saveAsync(_ data: DashboardCacheData, forKey key: String) async {
        await withCheckedContinuation { continuation in
            queue.async {
                saveSync(data, forKey: key)
                continuation.resume()
            }
        }
    }

    /// Enqueues the write without awaiting it. Unlike `Task { await saveAsync }`
    /// the block is queued synchronously, so a following `clear`/`clearAll`
    /// (which synchronises on the same queue) always runs after it.
    nonisolated static func saveInBackground(_ data: DashboardCacheData, forKey key: String) {
        queue.async {
            saveSync(data, forKey: key)
        }
    }

    // MARK: - Private

    private static func loadSync(forKey key: String) -> DashboardCacheData? {
        let url = fileURL(forKey: key)
        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode(DashboardCacheData.self, from: data)
        } catch {
            // Missing file is expected on first launch — don't log as error
            let nsError = error as NSError
            if nsError.domain != NSCocoaErrorDomain || nsError.code != NSFileReadNoSuchFileError {
                AppLogger.persistence.error("DashboardCache load failed for key \(key, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
            return nil
        }
    }

    private static func saveSync(_ data: DashboardCacheData, forKey key: String) {
        let url = fileURL(forKey: key)
        do {
            try FileManager.default.createDirectory(at: cachesDirectory, withIntermediateDirectories: true)
            let encoded = try JSONEncoder().encode(data)
            try encoded.write(to: url, options: .atomic)
        } catch {
            AppLogger.persistence.error("DashboardCache save failed for key \(key, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }
}
