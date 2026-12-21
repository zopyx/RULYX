import Foundation

// MARK: - Feed / Author Feed (for image download)

/// Response from `app.bsky.feed.getAuthorFeed`.
struct GetAuthorFeedResponse: Decodable {
    let cursor: String?
    let feed: [FeedViewPost]
}

struct FeedViewPost: Decodable {
    let post: PostView
}

struct PostView: Decodable {
    let uri: String
    let embed: EmbedView?
}

struct EmbedView: Decodable {
    let images: [EmbedImageItem]?

    enum CodingKeys: String, CodingKey {
        case images
        case items
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        images = try container.decodeIfPresent([EmbedImageItem].self, forKey: .images)
            ?? container.decodeIfPresent([EmbedImageItem].self, forKey: .items)
    }
}

struct EmbedImageItem: Decodable {
    let fullsize: String
    let alt: String?
}

// MARK: - Rich Feed / Author Feed (for post browser)

/// Response from `app.bsky.feed.getTimeline` / `app.bsky.feed.getFeed` / `app.bsky.feed.getAuthorFeed`.
struct RichFeedResponse: Decodable {
    let cursor: String?
    let feed: [RichFeedEntry]
}

/// A single entry in a rich feed, with optional reply context.
struct RichFeedEntry: Decodable, Identifiable {
    let post: RichPost
    let reply: RichFeedReply?

    var id: String {
        post.uri
    }

    init(post: RichPost, reply: RichFeedReply? = nil) {
        self.post = post
        self.reply = reply
    }

    /// Convenience initializer from a thread node (for composing feed entries from thread data).
    init(threadPost: ThreadPostNode) {
        post = RichPost(
            uri: threadPost.uri ?? "",
            cid: threadPost.cid,
            author: threadPost.author,
            record: threadPost.record,
            embed: threadPost.embed,
            viewer: threadPost.viewer,
            replyCount: threadPost.replyCount,
            repostCount: threadPost.repostCount,
            likeCount: threadPost.likeCount,
            indexedAt: threadPost.indexedAt,
            editedAt: threadPost.editedAt
        )
        reply = nil
    }
}

/// Reply context for a feed entry (root and parent posts).
struct RichFeedReply: Decodable {
    let root: RichPost?
    let parent: RichPost?
}

/// Viewer-specific state for a post (like/repost/blocked/muted status).
struct PostViewerState: Decodable {
    let like: String?
    let repost: String?
    let blockedBy: Bool?

    init(like: String? = nil, repost: String? = nil, blockedBy: Bool? = nil) {
        self.like = like
        self.repost = repost
        self.blockedBy = blockedBy
    }
}

/// A post with full content and metadata for display in the timeline/feed browser.
struct RichPost: Decodable {
    let uri: String
    let cid: String?
    let author: RichAuthor?
    let record: RichRecord?
    let embed: RichEmbed?
    let viewer: PostViewerState?
    let replyCount: Int?
    let repostCount: Int?
    let likeCount: Int?
    let indexedAt: String?
    /// Present only when the AppView accepted an in-place edit for this post.
    var editedAt: String? = nil

    /// Returns the author or a fallback with unknown handle.
    var safeAuthor: RichAuthor {
        author ?? RichAuthor(did: "", handle: "unknown", displayName: nil, avatar: nil)
    }

    /// Returns the record or a fallback with empty text.
    var safeRecord: RichRecord {
        record ?? RichRecord(text: "", createdAt: "")
    }

    /// Whether the current viewer has liked this post.
    var isLikedByMe: Bool {
        viewer?.like != nil
    }

    /// Whether the current viewer has reposted this post.
    var isRepostedByMe: Bool {
        viewer?.repost != nil
    }

    /// The AT URI of the viewer's like record, if any.
    var myLikeURI: String? {
        viewer?.like
    }

    /// The AT URI of the viewer's repost record, if any.
    var myRepostURI: String? {
        viewer?.repost
    }
}

/// Author information for a post.
struct RichAuthor: Decodable {
    let did: String?
    let handle: String?
    let displayName: String?
    let avatar: String?
}

/// The record content of a post (text, facets, and creation date).
struct RichRecord: Decodable {
    let text: String?
    let createdAt: String?
    /// Rich-text facets (mentions/links with exact byte ranges and target DIDs/URIs).
    /// `nil` for posts without facets (or when the appview omits them) — callers fall back to regex parsing.
    let facets: [RichFacet]?

    init(text: String?, createdAt: String?, facets: [RichFacet]? = nil) {
        self.text = text
        self.createdAt = createdAt
        self.facets = facets
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        text = try container.decodeIfPresent(String.self, forKey: .text)
        createdAt = try container.decodeIfPresent(String.self, forKey: .createdAt)
        facets = try container.decodeIfPresent([RichFacet].self, forKey: .facets)
    }

    private enum CodingKeys: String, CodingKey {
        case text, createdAt, facets
    }
}

/// A rich-text facet annotation on a post, mirroring `app.bsky.richtext.facet`.
/// `index` gives the UTF-8 byte range of the annotated text; `features` describes the target(s).
struct RichFacet: Decodable {
    let index: RichFacetByteRange
    let features: [RichFacetFeature]
}

/// UTF-8 byte offsets into the post text for a facet.
struct RichFacetByteRange: Decodable {
    let byteStart: Int
    let byteEnd: Int
}

/// A single facet feature. Mention features carry the target `did`; link features carry the `uri`.
/// Other feature types (`#tag`, unknown) decode with both fields `nil` and are ignored by renderers.
struct RichFacetFeature: Decodable {
    let did: String?
    let uri: String?

    init(did: String? = nil, uri: String? = nil) {
        self.did = did
        self.uri = uri
    }
}

/// Embedded content in a post (images, video, external links, or records with media).
/// Uses a custom decoder to discriminate between embed types by `$type`.
struct RichEmbed: Decodable {
    let images: [RichEmbedImage]?
    let video: RichEmbedVideo?
    let external: RichEmbedExternal?

    enum CodingKeys: String, CodingKey {
        case type = "$type"
        case images
        case thumbnail
        case playlist
        case aspectRatio
        case external
        case media
        case items
        case alt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decodeIfPresent(String.self, forKey: .type)
        if type == "app.bsky.embed.recordWithMedia#view" {
            let media = try container.decodeIfPresent(RichEmbed.self, forKey: .media)
            images = media?.images
            video = media?.video
            external = media?.external
        } else if let decodedImages = try? container.decodeIfPresent([RichEmbedImage].self, forKey: .images) {
            // Prefer the payload shape over an exact `$type` match. This keeps
            // image posts readable when the appview introduces a new view type
            // or returns a versioned image embed type.
            images = decodedImages
            video = nil
            external = nil
        } else if let galleryImages = try? container.decodeIfPresent([RichEmbedImage].self, forKey: .items) {
            // Bluesky's gallery embed stores its view images in `items`.
            images = galleryImages
            video = nil
            external = nil
        } else if type == "app.bsky.embed.video#view" {
            images = nil
            video = try RichEmbedVideo(
                thumbnail: container.decodeIfPresent(String.self, forKey: .thumbnail),
                playlist: container.decodeIfPresent(String.self, forKey: .playlist),
                aspectRatio: container.decodeIfPresent(RichAspectRatio.self, forKey: .aspectRatio),
                alt: container.decodeIfPresent(String.self, forKey: .alt)
            )
            external = nil
        } else if type == "app.bsky.embed.external#view" {
            images = nil
            video = nil
            external = try container.decodeIfPresent(RichEmbedExternal.self, forKey: .external)
        } else {
            images = nil
            video = nil
            external = nil
        }
    }
}

/// An image embedded in a post.
struct RichEmbedImage: Decodable {
    let fullsize: String?
    let thumb: String?
    let alt: String?

    enum CodingKeys: String, CodingKey {
        case fullsize
        case thumb
        case thumbnail
        case alt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        fullsize = try container.decodeIfPresent(String.self, forKey: .fullsize)
        thumb = try container.decodeIfPresent(String.self, forKey: .thumb)
            ?? container.decodeIfPresent(String.self, forKey: .thumbnail)
        alt = try container.decodeIfPresent(String.self, forKey: .alt)
    }
}

/// A video embedded in a post.
struct RichEmbedVideo {
    let thumbnail: String?
    let playlist: String?
    let aspectRatio: RichAspectRatio?
    let alt: String?
}

/// An external link embedded in a post (link card).
struct RichEmbedExternal: Decodable {
    let uri: String?
    let title: String?
    let description: String?
    let thumb: String?

    enum CodingKeys: String, CodingKey {
        case uri
        case title
        case description
        case thumb
    }

    /// Custom decoder that handles both string URL and blob object for `thumb`.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        uri = try container.decodeIfPresent(String.self, forKey: .uri)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        description = try container.decodeIfPresent(String.self, forKey: .description)

        // The thumb may be a plain URL string or a blob object with a ref.
        if let thumbURL = try? container.decodeIfPresent(String.self, forKey: .thumb) {
            thumb = thumbURL
        } else if let blob = try container.decodeIfPresent(RichEmbedExternalThumbBlob.self, forKey: .thumb) {
            thumb = blob.urlString
        } else {
            thumb = nil
        }
    }
}

extension RichEmbedExternal {
    /// Whether this external embed is from Tenor (GIF search integration).
    var isTenorEmbed: Bool {
        guard let host = uri.flatMap(URL.init)?.host?.lowercased() else { return false }
        return host == "tenor.com" || host == "www.tenor.com" || host.hasSuffix(".tenor.com")
    }

    /// Whether this external embed is from Klipy (the app's GIF search
    /// integration). GIFs picked in RULYX are posted as external embeds whose
    /// `uri` is the Klipy-hosted MP4 of the GIF.
    var isKlipyEmbed: Bool {
        guard let host = uri.flatMap(URL.init)?.host?.lowercased() else { return false }
        return host.contains("klipy")
    }

    /// Whether this external embed carries a GIF that should render inline
    /// instead of as a plain link card.
    var isInlineGIFEmbed: Bool {
        isTenorEmbed || isKlipyEmbed
    }

    /// Directly playable video URL for an inline GIF. Klipy serves GIFs as MP4,
    /// so the inline card plays them with a muted looping player. `nil` when
    /// neither `uri` nor `thumb` points at a video asset.
    var inlineVideoURL: URL? {
        for candidate in [uri, thumb] {
            guard let candidate, let url = URL(string: candidate), url.isVideoMediaAsset else { continue }
            return url
        }
        return nil
    }

    /// Returns the preferred URL for inline media display.
    /// For Tenor embeds, prefers animated media assets; otherwise prefers thumb over URI.
    var preferredInlineMediaURL: URL? {
        let thumbURL = thumb.flatMap(URL.init)
        let uriURL = uri.flatMap(URL.init)

        if isTenorEmbed {
            if let thumbURL, thumbURL.isAnimatedMediaAsset {
                return thumbURL
            }
            return uriURL ?? thumbURL
        }

        return thumbURL ?? uriURL
    }
}

private extension URL {
    /// Whether the URL's file extension indicates an animated media format.
    var isAnimatedMediaAsset: Bool {
        let ext = pathExtension.lowercased()
        return ["gif", "webp", "mp4", "webm", "mov", "m4v"].contains(ext)
    }

    /// Whether the URL's file extension indicates a video asset playable by AVPlayer.
    var isVideoMediaAsset: Bool {
        ["mp4", "webm", "mov", "m4v"].contains(pathExtension.lowercased())
    }
}

/// Represents a blob object that may appear as a thumb in external embeds.
/// Currently returns `nil` for the URL (unused path).
private struct RichEmbedExternalThumbBlob: Decodable {
    let ref: BlobRef?
    let mimeType: String?
    let size: Int?

    var urlString: String? {
        nil
    }
}

/// Width/height aspect ratio for embedded images and video.
struct RichAspectRatio: Decodable {
    let width: Int?
    let height: Int?
}
