@testable import RULYX
import XCTest

final class BlueskyAPIDTOsTests: XCTestCase {
    func testGetListsResponseDecoding() throws {
        let json = Data("""
        {"lists": [{"uri": "at://list/1", "name": "Test", "description": "Desc", "purpose": "app.bsky.graph.defs#modlist", "listItemCount": 5}]}
        """.utf8)
        let result = try JSONDecoder().decode(GetListsResponse.self, from: json)
        XCTAssertEqual(result.lists.count, 1)
        XCTAssertEqual(result.lists[0].name, "Test")
        XCTAssertEqual(result.lists[0].purpose, .mod)
        XCTAssertEqual(result.lists[0].listItemCount, 5)
    }

    func testGetBlocksResponseDecoding() throws {
        let json = Data("""
        {"cursor": "abc", "blocks": [{"did": "did:plc:blocked", "handle": "blocked.bsky.social", "displayName": "Blocked"}]}
        """.utf8)
        let result = try JSONDecoder().decode(GetBlocksResponse.self, from: json)
        XCTAssertEqual(result.cursor, "abc")
        XCTAssertEqual(result.blocks.count, 1)
        XCTAssertEqual(result.blocks[0].did, "did:plc:blocked")
        XCTAssertEqual(result.blocks[0].displayName, "Blocked")
    }

    func testActorViewDecoding() throws {
        let json = Data("""
        {"did": "did:plc:actor", "handle": "user.bsky.social", "displayName": "User", "avatar": "https://example.com/avatar.jpg", "createdAt": "2024-01-15T10:30:00Z"}
        """.utf8)
        let result = try JSONDecoder().decode(ActorView.self, from: json)
        XCTAssertEqual(result.did, "did:plc:actor")
        XCTAssertEqual(result.handle, "user.bsky.social")
        XCTAssertEqual(result.displayName, "User")
        XCTAssertEqual(result.avatar, "https://example.com/avatar.jpg")
    }

    func testActorViewMinimalDecoding() throws {
        let json = Data("""
        {"did": "did:plc:actor", "handle": "user.bsky.social"}
        """.utf8)
        let result = try JSONDecoder().decode(ActorView.self, from: json)
        XCTAssertEqual(result.did, "did:plc:actor")
        XCTAssertNil(result.displayName)
        XCTAssertNil(result.avatar)
    }

    func testProfileViewDetailedDecoding() throws {
        let json = Data("""
        {"did": "did:plc:profile", "handle": "profile.bsky.social", "displayName": "Profile", "description": "A test profile", "followersCount": 100, "followsCount": 50, "postsCount": 25}
        """.utf8)
        let result = try JSONDecoder().decode(ProfileViewDetailed.self, from: json)
        XCTAssertEqual(result.did, "did:plc:profile")
        XCTAssertEqual(result.followersCount, 100)
        XCTAssertEqual(result.followsCount, 50)
        XCTAssertEqual(result.postsCount, 25)
    }

    func testProfileViewerStateDecoding() throws {
        let json = Data("""
        {"muted": true, "blockedBy": false, "blocking": "at://block/1", "following": "at://follow/1", "followedBy": "at://fby/1"}
        """.utf8)
        let result = try JSONDecoder().decode(ProfileViewerState.self, from: json)
        XCTAssertTrue(result.muted ?? false)
        XCTAssertFalse(result.blockedBy ?? true)
        XCTAssertEqual(result.blocking, "at://block/1")
        XCTAssertEqual(result.following, "at://follow/1")
    }

    func testCreateSessionResponseDecoding() throws {
        let json = Data("""
        {"did": "did:plc:test", "handle": "test.bsky.social", "accessJwt": "access-token", "refreshJwt": "refresh-token"}
        """.utf8)
        let result = try JSONDecoder().decode(CreateSessionResponse.self, from: json)
        XCTAssertEqual(result.did, "did:plc:test")
        XCTAssertEqual(result.accessJWT, "access-token")
        XCTAssertEqual(result.refreshJWT, "refresh-token")
    }

    func testCreateSessionResponseNoRefresh() throws {
        let json = Data("""
        {"did": "did:plc:test", "handle": "test.bsky.social", "accessJwt": "access-token"}
        """.utf8)
        let result = try JSONDecoder().decode(CreateSessionResponse.self, from: json)
        XCTAssertEqual(result.accessJWT, "access-token")
        XCTAssertNil(result.refreshJWT)
    }

    func testListsWithMembershipResponseDecoding() throws {
        let jsonData = """
        {"listsWithMembership":[{"list":{"uri":"at://list/1","name":"Test List","purpose":"app.bsky.graph.defs#curatelist","listItemCount":10},"listItem":{"uri":"at://item/1","subject":{"did":"did:plc:sub","handle":"sub.bsky.social"}}}]}
        """
        // swiftlint:disable:previous line_length
        let json = Data(jsonData.utf8)
        let result = try JSONDecoder().decode(ListsWithMembershipResponse.self, from: json)
        XCTAssertEqual(result.listsWithMembership.count, 1)
        XCTAssertEqual(result.listsWithMembership[0].list.name, "Test List")
        XCTAssertNotNil(result.listsWithMembership[0].listItem)
    }

    func testGetFollowersResponseDecoding() throws {
        let json = Data("""
        {"cursor": "next", "followers": [{"did": "did:plc:f1", "handle": "follower.bsky.social"}]}
        """.utf8)
        let result = try JSONDecoder().decode(GetFollowersResponse.self, from: json)
        XCTAssertEqual(result.cursor, "next")
        XCTAssertEqual(result.followers.count, 1)
    }

    func testGetFollowsResponseDecoding() throws {
        let json = Data("""
        {"follows": [{"did": "did:plc:fol", "handle": "follow.bsky.social"}]}
        """.utf8)
        let result = try JSONDecoder().decode(GetFollowsResponse.self, from: json)
        XCTAssertNil(result.cursor)
        XCTAssertEqual(result.follows.count, 1)
    }

    func testListRecordEncoding() throws {
        let record = ListRecord(type: "app.bsky.graph.list", purpose: "app.bsky.graph.defs#modlist", name: "Test", description: "Desc", createdAt: "2024-01-01T00:00:00Z")
        let data = try JSONEncoder().encode(record)
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["$type"] as? String, "app.bsky.graph.list")
        XCTAssertEqual(json["name"] as? String, "Test")
    }

    func testSubjectRecordEncoding() throws {
        let record = SubjectRecord(type: "app.bsky.graph.block", subject: "did:plc:target")
        let data = try JSONEncoder().encode(record)
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["$type"] as? String, "app.bsky.graph.block")
        XCTAssertEqual(json["subject"] as? String, "did:plc:target")
    }

    func testParseATURI() throws {
        let components = try parseATURI("at://did:plc:owner/app.bsky.graph.listitem/rkey123")
        XCTAssertEqual(components.repo, "did:plc:owner")
        XCTAssertEqual(components.collection, "app.bsky.graph.listitem")
        XCTAssertEqual(components.rkey, "rkey123")
    }

    func testParseATURIInvalid() {
        XCTAssertThrowsError(try parseATURI("invalid-uri"))
    }

    func testParseATURIShortSegments() {
        XCTAssertThrowsError(try parseATURI("at://short"))
    }

    func testParseDateWithFractionalSeconds() {
        let date = parseDate("2024-01-15T10:30:00.123Z")
        XCTAssertNotNil(date)
    }

    func testParseDateWithoutFractionalSeconds() {
        let date = parseDate("2024-01-15T10:30:00Z")
        XCTAssertNotNil(date)
    }

    func testParseDateNil() {
        XCTAssertNil(parseDate(nil))
    }

    func testParseDateInvalid() {
        XCTAssertNil(parseDate("not-a-date"))
    }

    func testMapViewerStateNil() {
        XCTAssertNil(mapViewerState(nil))
    }

    func testMapViewerStateMapsCorrectly() {
        let viewer = ProfileViewerState(muted: true, blockedBy: false, blocking: "at://block/1", following: "at://follow/1", followedBy: "at://fby/1", mutedByList: nil, blockingByList: nil)
        let result = mapViewerState(viewer)
        XCTAssertNotNil(result)
        XCTAssertTrue(result?.muted ?? false)
        XCTAssertEqual(result?.blockingRecordURI, "at://block/1")
        XCTAssertTrue(result?.isBlocking ?? false)
        XCTAssertTrue(result?.isFollowing ?? false)
        XCTAssertTrue(result?.followsYou ?? false)
    }

    func testParseHandleChanges() {
        let entries = [
            PLCAuditLogEntry(
                did: "did:plc:test",
                operation: PLCOperation(type: "plc_operation", alsoKnownAs: ["at://old-handle.bsky.social"], services: nil),
                cid: nil, nullified: false, createdAt: "2024-01-01T00:00:00Z"
            ),
            PLCAuditLogEntry(
                did: "did:plc:test",
                operation: PLCOperation(type: "plc_operation", alsoKnownAs: ["at://new-handle.bsky.social"], services: nil),
                cid: nil, nullified: false, createdAt: "2024-06-01T00:00:00Z"
            ),
        ]
        let result = parseHandleChanges(from: entries, currentHandle: "new-handle.bsky.social")
        XCTAssertEqual(result.count, 2)
        XCTAssertTrue(result[0].isCurrent == false || result[1].isCurrent == true)
        XCTAssertEqual(result.first(where: { $0.isCurrent })?.handle, "new-handle.bsky.social")
    }

    func testParseHandleChangesFiltersNullified() {
        let entries = [
            PLCAuditLogEntry(
                did: "did:plc:test",
                operation: PLCOperation(type: "plc_operation", alsoKnownAs: ["at://old.bsky.social"], services: nil),
                cid: nil, nullified: true, createdAt: "2024-01-01T00:00:00Z"
            ),
            PLCAuditLogEntry(
                did: "did:plc:test",
                operation: PLCOperation(type: "plc_operation", alsoKnownAs: ["at://current.bsky.social"], services: nil),
                cid: nil, nullified: false, createdAt: "2024-06-01T00:00:00Z"
            ),
        ]
        let result = parseHandleChanges(from: entries, currentHandle: "current.bsky.social")
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].handle, "current.bsky.social")
    }

    func testParseHandleChangesDeduplicates() {
        let entries = [
            PLCAuditLogEntry(
                did: "did:plc:test",
                operation: PLCOperation(type: "plc_operation", alsoKnownAs: ["at://same.bsky.social"], services: nil),
                cid: nil, nullified: false, createdAt: "2024-01-01T00:00:00Z"
            ),
            PLCAuditLogEntry(
                did: "did:plc:test",
                operation: PLCOperation(type: "plc_operation", alsoKnownAs: ["at://same.bsky.social"], services: nil),
                cid: nil, nullified: false, createdAt: "2024-06-01T00:00:00Z"
            ),
        ]
        let result = parseHandleChanges(from: entries, currentHandle: "same.bsky.social")
        XCTAssertEqual(result.count, 1)
    }

    func testListPurposeKindMapping() {
        XCTAssertEqual(ListPurpose.curate.kind, .regular)
        XCTAssertEqual(ListPurpose.mod.kind, .moderation)
    }

    func testListPurposeDisplayTitle() {
        XCTAssertEqual(ListPurpose.curate.displayTitle, "Curation list")
        XCTAssertEqual(ListPurpose.mod.displayTitle, "Moderation list")
    }

    func testDIDDocumentDecoding() throws {
        let json = Data("""
        {"service": [{"id": "#atproto_pds", "type": "AtprotoPersonalDataServer", "serviceEndpoint": "https://pds.example.com"}]}
        """.utf8)
        let result = try JSONDecoder().decode(DIDDocument.self, from: json)
        XCTAssertEqual(result.services.count, 1)
        XCTAssertEqual(result.services[0].id, "#atproto_pds")
        XCTAssertEqual(result.services[0].serviceEndpoint.absoluteString, "https://pds.example.com")
    }

    func testGetListResponseDecoding() throws {
        let json = Data("""
        {"cursor": "next", "items": [{"uri": "at://item/1", "subject": {"did": "did:plc:sub", "handle": "sub.bsky.social"}}]}
        """.utf8)
        let result = try JSONDecoder().decode(GetListResponse.self, from: json)
        XCTAssertEqual(result.cursor, "next")
        XCTAssertEqual(result.items.count, 1)
        XCTAssertEqual(result.items[0].subject.did, "did:plc:sub")
    }

    func testStarterPacksWithMembershipDecoding() throws {
        let json = Data("""
        {"starterPacksWithMembership": [{"starterPack": {"uri": "at://pack/1", "name": "Test Pack", "listItemCount": 5}, "listItem": null}]}
        """.utf8)
        let result = try JSONDecoder().decode(StarterPacksWithMembershipResponse.self, from: json)
        XCTAssertEqual(result.starterPacksWithMembership.count, 1)
        XCTAssertNil(result.starterPacksWithMembership[0].listItem)
    }

    func testCreateRecordRequestEncoding() throws {
        let request = CreateRecordRequest(repo: "did:plc:repo", collection: "app.bsky.graph.listitem", record: ListItemRecord(createdAt: "now", list: "at://list/1", subject: "did:plc:sub"))
        let data = try JSONEncoder().encode(request)
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["repo"] as? String, "did:plc:repo")
        XCTAssertEqual(json["collection"] as? String, "app.bsky.graph.listitem")
    }

    func testDeleteRecordRequestEncoding() throws {
        let request = DeleteRecordRequest(repo: "did:plc:repo", collection: "app.bsky.graph.listitem", rkey: "rkey123")
        let data = try JSONEncoder().encode(request)
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["rkey"] as? String, "rkey123")
    }

    func testActorReferenceRequestEncoding() throws {
        let request = ActorReferenceRequest(actor: "did:plc:target")
        let data = try JSONEncoder().encode(request)
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["actor"] as? String, "did:plc:target")
    }

    func testEmptyResponseDecoding() throws {
        let json = Data("{}".utf8)
        let result = try JSONDecoder().decode(EmptyResponse.self, from: json)
        XCTAssertNotNil(result)
    }

    func testAPIErrorPayloadDecoding() throws {
        let json = Data("""
        {"error": "InvalidRequest", "message": "Bad request"}
        """.utf8)
        let result = try JSONDecoder().decode(APIErrorPayload.self, from: json)
        XCTAssertEqual(result.error, "InvalidRequest")
        XCTAssertEqual(result.message, "Bad request")
    }

    func testPLCOperationDecoding() throws {
        let json = Data("""
        {"type": "plc_operation", "alsoKnownAs": ["at://handle.bsky.social"], "services": {"atproto_pds": {"type": "AtprotoPersonalDataServer", "endpoint": "https://pds.example.com"}}}
        """.utf8)
        let result = try JSONDecoder().decode(PLCOperation.self, from: json)
        XCTAssertEqual(result.type, "plc_operation")
        XCTAssertEqual(result.alsoKnownAs?.count, 1)
        XCTAssertEqual(result.services?.count, 1)
    }

    func testRichEmbedDecodesExternalView() throws {
        let json = Data("""
        {
          "$type": "app.bsky.embed.external#view",
          "external": {
            "uri": "https://giphy.com/gifs/example",
            "title": "GIPHY Clip",
            "description": "Animated preview",
            "thumb": "https://cdn.example/thumb.jpg"
          }
        }
        """.utf8)

        let embed = try JSONDecoder().decode(RichEmbed.self, from: json)

        XCTAssertNil(embed.images)
        XCTAssertNil(embed.video)
        XCTAssertEqual(embed.external?.uri, "https://giphy.com/gifs/example")
        XCTAssertEqual(embed.external?.title, "GIPHY Clip")
        XCTAssertEqual(embed.external?.thumb, "https://cdn.example/thumb.jpg")
    }

    func testRichEmbedDecodesTenImages() throws {
        let imageJSON = (1 ... 10).map { index in
            "{\"fullsize\":\"https://cdn.example/full-\(index).jpg\",\"thumb\":\"https://cdn.example/thumb-\(index).jpg\",\"alt\":\"Image \(index)\"}"
        }.joined(separator: ",")
        let json = Data("""
        {
          "$type": "app.bsky.embed.images#view",
          "images": [\(imageJSON)]
        }
        """.utf8)

        let embed = try JSONDecoder().decode(RichEmbed.self, from: json)

        XCTAssertEqual(embed.images?.count, 10)
        XCTAssertEqual(embed.images?.last?.fullsize, "https://cdn.example/full-10.jpg")
    }

    func testRichEmbedDecodesGalleryViewWithTenItems() throws {
        let itemJSON = (1 ... 10).map { index in
            "{\"fullsize\":\"https://cdn.example/full-\(index).jpg\",\"thumbnail\":\"https://cdn.example/thumbnail-\(index).jpg\",\"alt\":\"Image \(index)\"}"
        }.joined(separator: ",")
        let json = Data("""
        {
          "$type": "app.bsky.embed.gallery#view",
          "items": [\(itemJSON)]
        }
        """.utf8)

        let embed = try JSONDecoder().decode(RichEmbed.self, from: json)

        XCTAssertEqual(embed.images?.count, 10)
        XCTAssertEqual(embed.images?.first?.thumb, "https://cdn.example/thumbnail-1.jpg")
        XCTAssertNil(embed.video)
        XCTAssertNil(embed.external)
    }

    func testEmbedViewDecodesGalleryItemsForImageDownloads() throws {
        let json = Data("""
        {
          "$type": "app.bsky.embed.gallery#view",
          "items": [
            {
              "fullsize": "https://cdn.example/full.jpg",
              "thumbnail": "https://cdn.example/thumbnail.jpg",
              "alt": "Image"
            }
          ]
        }
        """.utf8)

        let embed = try JSONDecoder().decode(EmbedView.self, from: json)

        XCTAssertEqual(embed.images?.count, 1)
        XCTAssertEqual(embed.images?.first?.fullsize, "https://cdn.example/full.jpg")
    }

    func testRichEmbedDecodesImagesFromUnknownImageViewType() throws {
        let json = Data("""
        {
          "$type": "app.bsky.embed.images#viewV2",
          "images": [
            {
              "fullsize": "https://cdn.example/full.jpg",
              "thumb": "https://cdn.example/thumb.jpg",
              "alt": "Image"
            }
          ]
        }
        """.utf8)

        let embed = try JSONDecoder().decode(RichEmbed.self, from: json)

        XCTAssertEqual(embed.images?.count, 1)
        XCTAssertNil(embed.video)
        XCTAssertNil(embed.external)
    }

    func testRichEmbedDecodesRecordWithMediaExternalView() throws {
        let json = Data("""
        {
          "$type": "app.bsky.embed.recordWithMedia#view",
          "record": {
            "$type": "app.bsky.embed.record#view"
          },
          "media": {
            "$type": "app.bsky.embed.external#view",
            "external": {
              "uri": "https://giphy.com/gifs/example",
              "title": "Wrapped GIPHY Clip",
              "description": "Wrapped external media",
              "thumb": "https://cdn.example/wrapped-thumb.jpg"
            }
          }
        }
        """.utf8)

        let embed = try JSONDecoder().decode(RichEmbed.self, from: json)

        XCTAssertNil(embed.images)
        XCTAssertNil(embed.video)
        XCTAssertEqual(embed.external?.uri, "https://giphy.com/gifs/example")
        XCTAssertEqual(embed.external?.title, "Wrapped GIPHY Clip")
    }

    func testRichEmbedDecodesExternalViewWhenThumbIsObject() throws {
        let json = Data("""
        {
          "$type": "app.bsky.embed.external#view",
          "external": {
            "uri": "https://giphy.com/gifs/example",
            "title": "GIPHY Clip",
            "description": "Animated preview",
            "thumb": {
              "$type": "blob",
              "ref": {
                "$link": "bafkreiabc123"
              },
              "mimeType": "image/jpeg",
              "size": 1024
            }
          }
        }
        """.utf8)

        let embed = try JSONDecoder().decode(RichEmbed.self, from: json)

        XCTAssertEqual(embed.external?.uri, "https://giphy.com/gifs/example")
        XCTAssertEqual(embed.external?.title, "GIPHY Clip")
        XCTAssertNil(embed.external?.thumb)
    }

    func testRichEmbedExternalRecognizesTenorAndProvidesInlineMediaURL() throws {
        let json = Data("""
        {"uri": "https://tenor.com/view/dance-cat-gif-12345", "title": "Tenor", "description": "Animated preview", "thumb": "https://media.tenor.com/example.gif"}
        """.utf8)
        let external = try JSONDecoder().decode(RichEmbedExternal.self, from: json)

        XCTAssertTrue(external.isTenorEmbed)
        XCTAssertTrue(external.isInlineGIFEmbed)
        XCTAssertFalse(external.isKlipyEmbed)
        XCTAssertNil(external.inlineVideoURL)
        XCTAssertEqual(external.preferredInlineMediaURL?.absoluteString, "https://media.tenor.com/example.gif")
    }

    func testRichEmbedExternalRecognizesKlipyGIFAsInlineVideo() throws {
        let json = Data("""
        {"uri": "https://static.klipy.com/ii/abc/gif.mp4", "title": "Dancing cat", "description": "GIF"}
        """.utf8)
        let external = try JSONDecoder().decode(RichEmbedExternal.self, from: json)

        XCTAssertTrue(external.isKlipyEmbed)
        XCTAssertTrue(external.isInlineGIFEmbed)
        XCTAssertFalse(external.isTenorEmbed)
        XCTAssertEqual(external.inlineVideoURL?.absoluteString, "https://static.klipy.com/ii/abc/gif.mp4")
        XCTAssertEqual(external.preferredInlineMediaURL?.absoluteString, "https://static.klipy.com/ii/abc/gif.mp4")
    }

    func testRichEmbedExternalKlipyWithoutVideoURLIsNotInlineVideo() throws {
        let json = Data("""
        {"uri": "https://klipy.com/gifs/dancing-cat", "title": "Dancing cat", "description": "GIF"}
        """.utf8)
        let external = try JSONDecoder().decode(RichEmbedExternal.self, from: json)

        XCTAssertTrue(external.isKlipyEmbed)
        XCTAssertTrue(external.isInlineGIFEmbed)
        XCTAssertNil(external.inlineVideoURL)
    }

    func testRichRecordDecodesMentionAndLinkFacets() throws {
        let json = Data("""
        {
          "text": "Hi @alice.bsky.social, check https://example.com!",
          "createdAt": "2024-01-01T00:00:00Z",
          "facets": [
            {"index": {"byteStart": 3, "byteEnd": 20}, "features": [{"$type": "app.bsky.richtext.facet#mention", "did": "did:plc:alice"}]},
            {"index": {"byteStart": 28, "byteEnd": 47}, "features": [{"$type": "app.bsky.richtext.facet#link", "uri": "https://example.com"}]}
          ]
        }
        """.utf8)
        let record = try JSONDecoder().decode(RichRecord.self, from: json)

        XCTAssertEqual(record.text, "Hi @alice.bsky.social, check https://example.com!")
        XCTAssertEqual(record.facets?.count, 2)
        XCTAssertEqual(record.facets?[0].index.byteStart, 3)
        XCTAssertEqual(record.facets?[0].index.byteEnd, 20)
        XCTAssertEqual(record.facets?[0].features.first?.did, "did:plc:alice")
        XCTAssertNil(record.facets?[0].features.first?.uri)
        XCTAssertEqual(record.facets?[1].features.first?.uri, "https://example.com")
        XCTAssertNil(record.facets?[1].features.first?.did)
    }

    func testRichRecordMissingFacetsDecodesAsNil() throws {
        let json = Data("""
        {"text": "plain post", "createdAt": "2024-01-01T00:00:00Z"}
        """.utf8)
        let record = try JSONDecoder().decode(RichRecord.self, from: json)

        XCTAssertEqual(record.text, "plain post")
        XCTAssertNil(record.facets)
    }

    func testRichRecordConvenienceInitDefaultsFacetsToNil() {
        let record = RichRecord(text: "constructed", createdAt: "2024-01-01T00:00:00Z")

        XCTAssertEqual(record.text, "constructed")
        XCTAssertNil(record.facets)
    }
}
