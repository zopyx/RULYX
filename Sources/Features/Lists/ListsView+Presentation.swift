import SwiftUI

// MARK: - Presentation state

extension ListsView {
    /// Groups all sheet-presentation and navigation-destination state for ListsView
    /// into a single struct, replacing ten individual @State properties.
    struct PresentationState {
        var isShowingAccountPicker = false // Account switcher sheet
        var isShowingCreateList = false // Create-list metadata sheet
        var createListKind: BlueskyList.Kind = .moderation // Kind being created
        var showProfile = false // Navigation to own BlueskyProfileView
        var showFollowers = false // Navigation to followers RelationshipsView
        var showFollowing = false // Navigation to following RelationshipsView
        var showBlocking = false // Navigation to blocking RelationshipsView
        var showBlockedBy = false // Navigation to blocked-by RelationshipsView
        var isShowingBulkLookup = false // Bulk profile lookup sheet
        var isShowingAccountManagement = false // Account management sheet
        var showMentionsSearch = false // Navigation to MentionsSearchView
        var showCustomSearch = false // Navigation to CustomSearchView
        var showDirectReplies = false // Navigation to DirectRepliesView
        var isShowingCreateInternalList = false // Internal list creation sheet
    }

    /// One resolved entry of the "Recent lists" section.
    struct RecentListEntry: Identifiable {
        enum Target {
            case bluesky(BlueskyList)
            case internalList(InternalList)
        }

        let id: String
        let target: Target
    }

    /// Recently opened lists resolved against the currently loaded Bluesky and internal lists.
    /// Unknown or deleted IDs are skipped so the section only shows reachable lists.
    var recentListEntries: [RecentListEntry] {
        let ids = RecentListsStorage.decode(recentListIDsRaw)
        guard !ids.isEmpty else { return [] }

        var blueskyByID: [String: BlueskyList] = [:]
        for list in viewModel.listsByKind.values.flatMap(\.self) {
            blueskyByID[list.id] = list
        }
        var internalByID: [String: InternalList] = [:]
        for list in internalListStore.lists {
            internalByID["internal:\(list.id.uuidString)"] = list
        }

        return ids.compactMap { id in
            if let list = blueskyByID[id] {
                return RecentListEntry(id: id, target: .bluesky(list))
            }
            if let list = internalByID[id] {
                return RecentListEntry(id: id, target: .internalList(list))
            }
            return nil
        }
    }
}
