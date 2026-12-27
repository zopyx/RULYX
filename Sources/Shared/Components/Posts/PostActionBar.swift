import SwiftUI

/// The interactive bottom bar for a post row: reply, repost, like, quote buttons
/// plus a gear menu with advanced actions (block likers, add to list, classify, copy, translate, report, edit, delete).
///
/// Each button/action is conditionally shown based on whether its callback is non-nil in `PostRowCallbacks`.
/// Like and repost buttons show filled icons when active, with spring animation on like toggle.
struct PostActionBar: View {
    let replyCount: Int?
    let repostCount: Int?
    let likeCount: Int?
    var isLiked: Bool
    var isReposted: Bool
    let callbacks: PostRowCallbacks
    /// Horizontal spacing between action buttons. Timeline rows use a tighter value.
    var spacing: CGFloat = 24

    /// Per-second clock driving the "Immediate edit" run-down in the gear menu.
    /// Only rows whose five-minute edit window is still open tick, and only
    /// until the deadline, so idle rows stay cheap.
    @State private var immediateEditClock = Date()

    // MARK: - Computed Properties

    private var effectiveLikeCount: Int? {
        callbacks.overrideLikeCount ?? likeCount
    }

    private var effectiveRepostCount: Int? {
        callbacks.overrideRepostCount ?? repostCount
    }

    private var moderationLikerTargetLists: [BlueskyList] {
        callbacks.availableLikerTargetLists.filter { $0.kind == .moderation }
    }

    private var internalLikerTargetLists: [BlueskyList] {
        callbacks.availableLikerTargetLists.filter { $0.kind == .internal }
    }

    private var regularLikerTargetLists: [BlueskyList] {
        callbacks.availableLikerTargetLists.filter { $0.kind == .regular }
    }

    var body: some View {
        HStack(spacing: spacing) {
            if let onReply = callbacks.onReply {
                actionButton(icon: "bubble.left", count: replyCount, action: onReply)
            }
            if let onRepost = callbacks.onRepost {
                Button(action: { onRepost() }) {
                    HStack(spacing: 4) {
                        Image(systemName: isReposted ? "repeat.circle.fill" : "repeat")
                            .font(.body.weight(.medium))
                        if let count = effectiveRepostCount {
                            Text("\(count)")
                                .font(.callout)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                    .foregroundStyle(isReposted ? Color.green : Color(.secondaryLabel))
                }
                .buttonStyle(.plain)
            }
            // Heart icon – always toggles like
            if callbacks.onLike != nil {
                Button(action: { callbacks.onLike?() }) {
                    Image(systemName: isLiked ? "heart.fill" : "heart")
                        .font(.body.weight(.medium))
                        .foregroundStyle(isLiked ? Color.red : Color(.secondaryLabel))
                        .scaleEffect(isLiked ? 1.1 : 1.0)
                        .animation(.spring(response: 0.3, dampingFraction: 0.5), value: isLiked)
                }
                .buttonStyle(.plain)
            }

            // Like count – opens likes list
            if let count = effectiveLikeCount, callbacks.onShowLikes != nil {
                Button(action: { callbacks.onShowLikes?() }) {
                    Text("\(count)")
                        .font(.callout)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
            if let onQuote = callbacks.onQuote {
                actionButton(icon: "quote.bubble", count: nil, action: onQuote)
            }
            Spacer()
            if hasGearMenuItems {
                gearMenu
            }
        }
        .foregroundStyle(.secondary)
        .task(id: callbacks.immediateEditDeadline) {
            guard let deadline = callbacks.immediateEditDeadline else { return }
            immediateEditClock = .now
            while !Task.isCancelled {
                if deadline.timeIntervalSinceNow <= 0 { break }
                try? await Task.sleep(for: .seconds(1))
                immediateEditClock = .now
            }
            immediateEditClock = .now
        }
    }

    // MARK: - Immediate Edit Run-Down

    /// Whole seconds left in the post's edit window, recomputed against the
    /// per-second clock. `nil` when the post has no edit window.
    private var immediateEditRemainingSeconds: Int? {
        guard let deadline = callbacks.immediateEditDeadline else { return nil }
        return max(0, Int(ceil(deadline.timeIntervalSince(immediateEditClock))))
    }

    /// Whether the "Immediate edit" entry is shown (live window, expired, or
    /// statically flagged expired by the caller).
    private var showsImmediateEditEntry: Bool {
        callbacks.onImmediateEditPost != nil
            || callbacks.isImmediateEditExpired
            || callbacks.immediateEditDeadline != nil
    }

    /// Whether the edit window has closed, judged by the live clock when a
    /// deadline is known.
    private var isImmediateEditExpiredNow: Bool {
        if let remaining = immediateEditRemainingSeconds {
            return remaining <= 0
        }
        return callbacks.isImmediateEditExpired
    }

    // MARK: - Gear Menu

    private var hasGearMenuItems: Bool {
        callbacks.onBlockAuthor != nil
            || callbacks.onAddAuthorToList != nil
            || callbacks.onBlockAllLikers != nil
            || (!callbacks.availableLikerTargetLists.isEmpty && callbacks.onAddAllLikersToList != nil)
            || callbacks.onClassify != nil
            || callbacks.onCopy != nil
            || callbacks.onTranslate != nil
            || callbacks.onReportPost != nil
            || callbacks.onEditPost != nil
            || showsImmediateEditEntry
            || callbacks.onDeletePost != nil
    }

    /// Context menu with advanced actions, nested by list kind for "add likers to list".
    private var gearMenu: some View {
        Menu {
            if let onBlockAuthor = callbacks.onBlockAuthor {
                Button {
                    onBlockAuthor()
                } label: {
                    Label {
                        Text(loc: "actions.block")
                    } icon: {
                        Image(systemName: "hand.raised.slash")
                    }
                }
            }
            if let onAddAuthorToList = callbacks.onAddAuthorToList, !callbacks.availableLikerTargetLists.isEmpty {
                Menu {
                    if !moderationLikerTargetLists.isEmpty {
                        Menu {
                            ForEach(moderationLikerTargetLists) { list in
                                Button {
                                    onAddAuthorToList(list)
                                } label: {
                                    Label(list.name, systemImage: list.kind.symbolName)
                                }
                            }
                        } label: {
                            Text(loc: "lists.moderation_lists")
                        }
                    }
                    if !internalLikerTargetLists.isEmpty {
                        Menu {
                            ForEach(internalLikerTargetLists) { list in
                                Button {
                                    onAddAuthorToList(list)
                                } label: {
                                    Label(list.name, systemImage: list.kind.symbolName)
                                }
                            }
                        } label: {
                            Text(loc: "lists.internal_lists")
                        }
                    }
                    if !regularLikerTargetLists.isEmpty {
                        Menu {
                            ForEach(regularLikerTargetLists) { list in
                                Button {
                                    onAddAuthorToList(list)
                                } label: {
                                    Label(list.name, systemImage: list.kind.symbolName)
                                }
                            }
                        } label: {
                            Text(loc: "lists.lists")
                        }
                    }
                } label: {
                    Label {
                        Text(loc: "actions.add_to_list")
                    } icon: {
                        Image(systemName: "text.badge.plus")
                    }
                }
            }
            if let onBlockAllLikers = callbacks.onBlockAllLikers {
                Button {
                    onBlockAllLikers()
                } label: {
                    Label {
                        Text(loc: "post.block_likers")
                    } icon: {
                        Image(systemName: "hand.raised.slash")
                    }
                }
            }
            if let onAddAllLikersToList = callbacks.onAddAllLikersToList, !callbacks.availableLikerTargetLists.isEmpty {
                Menu {
                    if !moderationLikerTargetLists.isEmpty {
                        Menu {
                            ForEach(moderationLikerTargetLists) { list in
                                Button {
                                    onAddAllLikersToList(list)
                                } label: {
                                    Label(list.name, systemImage: list.kind.symbolName)
                                }
                            }
                        } label: {
                            Text(loc: "lists.moderation_lists")
                        }
                    }
                    if !internalLikerTargetLists.isEmpty {
                        Menu {
                            ForEach(internalLikerTargetLists) { list in
                                Button {
                                    onAddAllLikersToList(list)
                                } label: {
                                    Label(list.name, systemImage: list.kind.symbolName)
                                }
                            }
                        } label: {
                            Text(loc: "lists.internal_lists")
                        }
                    }
                    if !regularLikerTargetLists.isEmpty {
                        Menu {
                            ForEach(regularLikerTargetLists) { list in
                                Button {
                                    onAddAllLikersToList(list)
                                } label: {
                                    Label(list.name, systemImage: list.kind.symbolName)
                                }
                            }
                        } label: {
                            Text(loc: "lists.lists")
                        }
                    }
                } label: {
                    Label {
                        Text(loc: "post.add_likers_to_list")
                    } icon: {
                        Image(systemName: "text.badge.plus")
                    }
                }
            }
            if let onClassify = callbacks.onClassify {
                Button(action: onClassify) {
                    Label {
                        Text(loc: "post.classify")
                    } icon: {
                        Image(systemName: "sparkles")
                    }
                }
            }
            if let onCopy = callbacks.onCopy {
                Button(action: onCopy) {
                    Label {
                        Text(loc: "post.copy")
                    } icon: {
                        Image(systemName: "doc.on.doc")
                    }
                }
            }
            if let onTranslate = callbacks.onTranslate {
                Button(action: onTranslate) {
                    Label {
                        Text(loc: "post.translate")
                    } icon: {
                        Image(systemName: "globe")
                    }
                }
            }
            if let onReportPost = callbacks.onReportPost {
                Button(action: onReportPost) {
                    Label {
                        Text(loc: "post.report")
                    } icon: {
                        Image(systemName: "exclamationmark.shield")
                    }
                }
            }
            if callbacks.onEditPost != nil || callbacks.onDeletePost != nil
                || showsImmediateEditEntry
            {
                Divider()
            }
            if showsImmediateEditEntry {
                Button {
                    callbacks.onImmediateEditPost?()
                } label: {
                    Label {
                        immediateEditMenuLabel
                    } icon: {
                        Image(systemName: "clock.arrow.circlepath")
                    }
                }
                .disabled(callbacks.onImmediateEditPost == nil || isImmediateEditExpiredNow)
            }
            if let onEditPost = callbacks.onEditPost {
                Button(action: onEditPost) {
                    Label {
                        Text(loc: "post.edit")
                    } icon: {
                        Image(systemName: "pencil")
                    }
                }
            }
            if let onDeletePost = callbacks.onDeletePost {
                Button(role: .destructive, action: onDeletePost) {
                    Label {
                        Text(loc: "post.delete")
                    } icon: {
                        Image(systemName: "trash")
                    }
                }
            }
        } label: {
            Image(systemName: "gearshape")
                .font(.body.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .accessibilityLabel(loc("post.gear_menu"))
    }

    // MARK: - Private Helpers

    /// "Immediate edit" menu label with the live run-down, e.g.
    /// "Immediate edit · 4:32", or the expired label once the window closed.
    private var immediateEditMenuLabel: Text {
        let title = loc("post.immediate_edit")
        if isImmediateEditExpiredNow {
            return Text(verbatim: "\(title) · \(loc("post.immediate_edit.expired"))")
        }
        if let seconds = immediateEditRemainingSeconds {
            return Text(verbatim: "\(title) · \(RichPost.formatImmediateEditRemaining(seconds))")
        }
        if let remaining = callbacks.immediateEditTimeRemaining {
            return Text(verbatim: "\(title) · \(remaining)")
        }
        return Text(verbatim: title)
    }

    /// An action button with an SF Symbol icon and optional count label.
    /// If no action is provided, only the icon+count are shown (no tappable area).
    @ViewBuilder
    private func actionButton(icon: String, count: Int?, action: (() -> Void)?) -> some View {
        if let action {
            Button(action: action) {
                HStack(spacing: 4) {
                    Image(systemName: icon)
                        .font(.body.weight(.medium))
                    if let count {
                        Text("\(count)")
                            .font(.callout)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }
            .buttonStyle(.plain)
        } else {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.body.weight(.medium))
                if let count {
                    Text("\(count)")
                        .font(.callout)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
        }
    }
}
