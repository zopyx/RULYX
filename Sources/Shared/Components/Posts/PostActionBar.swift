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
        HStack(spacing: 24) {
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
            || callbacks.onImmediateEditPost != nil
            || callbacks.isImmediateEditExpired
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
                || callbacks.onImmediateEditPost != nil || callbacks.isImmediateEditExpired
            {
                Divider()
            }
            if callbacks.onImmediateEditPost != nil || callbacks.isImmediateEditExpired {
                Button {
                    callbacks.onImmediateEditPost?()
                } label: {
                    Label {
                        immediateEditMenuLabel
                    } icon: {
                        Image(systemName: "clock.arrow.circlepath")
                    }
                }
                .disabled(callbacks.onImmediateEditPost == nil || callbacks.isImmediateEditExpired)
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

    /// "Immediate edit" menu label with the remaining edit-window time, e.g.
    /// "Immediate edit · 4:32", or the expired label when the window has closed.
    private var immediateEditMenuLabel: Text {
        let title = loc("post.immediate_edit")
        if callbacks.isImmediateEditExpired {
            return Text(verbatim: "\(title) · \(loc("post.immediate_edit.expired"))")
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
