//
//  PostRepositoryTests.swift
//  DataTests
//
//  Copyright © 2025 Weiran Zhang. All rights reserved.
//

// swiftlint:disable force_cast

@testable import Data
@testable import Domain
import Foundation
@testable import Networking
import Testing

// swiftlint:disable type_body_length
@Suite("PostRepository Tests")
struct PostRepositoryTests {
    let mockNetworkManager = MockNetworkManager()
    var postRepository: PostRepository {
        PostRepository(networkManager: mockNetworkManager)
    }

    // MARK: - Mock NetworkManager

    final class MockNetworkManager: NetworkManagerProtocol, @unchecked Sendable {
        private enum PendingResponse {
            case success(String, redirectedTo: URL?)
            case status(Int)
            case failure(Error)
        }

        var stubbedGetResponse: String = ""
        var stubbedPostResponse: String = ""
        private var getResponses: [PendingResponse] = []
        private var postResponses: [PendingResponse] = []
        var getCallCount = 0
        var postCallCount = 0
        var requestedGetURLs: [URL] = []
        var lastGetURL: URL?
        var lastPostURL: URL?
        var lastPostBody: String?

        func getResponse(url: URL) async throws -> NetworkResponse {
            getCallCount += 1
            requestedGetURLs.append(url)
            lastGetURL = url
            if !getResponses.isEmpty {
                let response = getResponses.removeFirst()
                switch response {
                case let .success(html, redirect):
                    // Mirrors URLSession redirect handling: a nil redirect means HN
                    // served this response at the requested URL itself.
                    return NetworkResponse(body: html, statusCode: 200, finalURL: redirect ?? url)
                case let .failure(error):
                    throw error
                case let .status(statusCode):
                    return NetworkResponse(body: "", statusCode: statusCode, finalURL: url)
                }
            }
            return NetworkResponse(body: stubbedGetResponse, statusCode: 200, finalURL: url)
        }

        func postResponse(url: URL, body: String) async throws -> NetworkResponse {
            postCallCount += 1
            lastPostURL = url
            lastPostBody = body
            if !postResponses.isEmpty {
                let response = postResponses.removeFirst()
                switch response {
                case let .success(html, _):
                    return NetworkResponse(body: html, statusCode: 200, finalURL: url)
                case let .status(statusCode):
                    return NetworkResponse(body: "", statusCode: statusCode, finalURL: url)
                case let .failure(error):
                    throw error
                }
            }
            return NetworkResponse(body: stubbedPostResponse, statusCode: 200, finalURL: url)
        }

        func get(url: URL) async throws -> String {
            try await getResponse(url: url).body
        }

        func post(url: URL, body: String) async throws -> String {
            try await postResponse(url: url, body: body).body
        }

        func clearCookies() {
            // No-op for testing
        }

        func containsCookie(for _: URL) -> Bool {
            false // Return false for testing simplicity
        }

        func containsCookie(named _: String, for _: URL) -> Bool {
            false
        }

        // MARK: - Helpers

        func enqueueGetResponse(_ html: String) {
            getResponses.append(.success(html, redirectedTo: nil))
        }

        /// Enqueues a success response whose final URL differs from the request, modelling
        /// HN's redirect to the whence/goto page after an accepted vote.
        func enqueueGetResponse(_ html: String, redirectedTo finalURL: URL) {
            getResponses.append(.success(html, redirectedTo: finalURL))
        }

        func enqueueGetError(_ error: Error) {
            getResponses.append(.failure(error))
        }

        func enqueueGetStatus(_ statusCode: Int) {
            getResponses.append(.status(statusCode))
        }

        func enqueuePostResponse(_ html: String) {
            postResponses.append(.success(html, redirectedTo: nil))
        }

        func enqueuePostError(_ error: Error) {
            postResponses.append(.failure(error))
        }
    }

    // MARK: - GetPosts Tests

    @Test("Get posts with news type")
    func getPostsNewsType() async throws {
        mockNetworkManager.stubbedGetResponse = createMockPostsHTML()

        let posts = try await postRepository.getPosts(type: .news, page: 1, nextId: nil)

        #expect(mockNetworkManager.getCallCount == 1, "Should make one network call")
        #expect(mockNetworkManager.lastGetURL != nil, "Should have a URL")
        #expect(mockNetworkManager.lastGetURL!.absoluteString.contains("news"), "URL should contain 'news'")
        #expect(mockNetworkManager.lastGetURL!.absoluteString.contains("p=1"), "URL should contain page parameter")
        #expect(posts.count == 1, "Should parse a single post from fixture")

        guard let post = posts.first else {
            Issue.record("Expected parsed post")
            return
        }

        #expect(post.id == 123)
        #expect(post.title == "Test Article Title")
        #expect(post.url.absoluteString == "https://example.com/article")
        #expect(post.by == "testuser")
        #expect(post.commentsCount == 5)
        #expect(post.score == 10)
        #expect(post.age == "2023-01-01T10:00:00")
        #expect(post.voteLinks?.upvote != nil)
    }

    @Test("Parses current classless post author links")
    func parsesClasslessPostAuthor() async throws {
        mockNetworkManager.stubbedGetResponse = createMockPostsHTML()
            .replacingOccurrences(of: "class=\"hnuser\" href=\"user?id=testuser\"", with: "href=\"user?id=testuser\"")
        let posts = try await postRepository.getPosts(type: .news, page: 1, nextId: nil)
        #expect(posts.first?.by == "testuser")
    }

    @Test("Parses current classless comment author links without using links in the comment")
    func parsesClasslessCommentAuthor() throws {
        let html = commentTreeRowsHTML(storyID: 123, commentIDs: [456])
            .replacingOccurrences(of: "href=\"user?id=commenter\" class=\"hnuser\"", with: "href=\"user?id=commenter\"")
            .replacingOccurrences(of: "Comment 456", with: "<a href=\"user?id=other\">other</a>")
        let comments = try postRepository.comments(from: "<table>\(html)</table>")
        #expect(comments.first?.by == "commenter")
    }

    @Test("Get posts with newest type")
    func getPostsNewestType() async throws {
        mockNetworkManager.stubbedGetResponse = createMockPostsHTML()

        let posts = try await postRepository.getPosts(type: .newest, page: 1, nextId: 12345)

        #expect(mockNetworkManager.getCallCount == 1)
        #expect(mockNetworkManager.lastGetURL != nil)
        #expect(mockNetworkManager.lastGetURL!.absoluteString.contains("newest"))
        #expect(mockNetworkManager.lastGetURL!.absoluteString.contains("next=12345"))
        if let upvote = posts.first?.voteLinks?.upvote?.absoluteString {
            #expect(upvote.contains("vote?id=123&how=up"))
        } else {
            Issue.record("Expected upvote URL for newest post fixture")
        }
    }

    @Test("Pool uses the last story ID instead of a page number")
    func poolPagination() async throws {
        mockNetworkManager.stubbedGetResponse = createMockPostsHTML()
        let posts = try await postRepository.getPosts(type: .pool, page: 1, nextId: nil)
        #expect(mockNetworkManager.lastGetURL?.absoluteString == "https://news.ycombinator.com/pool?next=0")
        #expect(posts.first?.postType == .pool)
        _ = try await postRepository.getPosts(type: .pool, page: 2, nextId: posts.last?.id)
        #expect(mockNetworkManager.lastGetURL?.absoluteString == "https://news.ycombinator.com/pool?next=123")
    }

    @Test("Get posts with active type")
    func getPostsActiveType() async throws {
        mockNetworkManager.stubbedGetResponse = createMockPostsHTML()

        let posts = try await postRepository.getPosts(type: .active, page: 2, nextId: nil)

        #expect(mockNetworkManager.getCallCount == 1)
        #expect(mockNetworkManager.lastGetURL != nil)
        #expect(mockNetworkManager.lastGetURL!.absoluteString.contains("active"))
        #expect(mockNetworkManager.lastGetURL!.absoluteString.contains("p=2"))
        #expect(posts.first?.commentsCount == 5)
    }

    @Test("Best day and week use hours and page numbers")
    func getBestPostsRanges() async throws {
        mockNetworkManager.stubbedGetResponse = createMockPostsHTML()

        let day = try await postRepository.getBestPosts(range: .day, page: 1)
        #expect(mockNetworkManager.lastGetURL?.absoluteString == "https://news.ycombinator.com/best?h=24")
        #expect(day.first?.postType == .best)
        #expect(day.first?.title == "Test Article Title")

        _ = try await postRepository.getBestPosts(range: .day, page: 2)
        #expect(mockNetworkManager.lastGetURL?.absoluteString == "https://news.ycombinator.com/best?h=24&p=2")

        _ = try await postRepository.getBestPosts(range: .week, page: 1)
        #expect(mockNetworkManager.lastGetURL?.absoluteString == "https://news.ycombinator.com/best?h=168")

        _ = try await postRepository.getBestPosts(range: .week, page: 3)
        #expect(mockNetworkManager.lastGetURL?.absoluteString == "https://news.ycombinator.com/best?h=168&p=3")
    }

    @Test("Best default keeps the existing endpoint and widget callback")
    func getBestPostsDefault() async throws {
        let callbackRecorder = FirstPageRecorder()
        let repository = PostRepository(
            networkManager: mockNetworkManager,
            onFirstPage: { type, posts in callbackRecorder.record(type: type, posts: posts) }
        )
        mockNetworkManager.stubbedGetResponse = createMockPostsHTML()

        let posts = try await repository.getBestPosts(range: .default, page: 1)

        #expect(mockNetworkManager.lastGetURL?.absoluteString == "https://news.ycombinator.com/best?p=1")
        #expect(posts.map(\.id) == [123])
        #expect(callbackRecorder.calls == [.init(type: .best, postIDs: [123])])

        mockNetworkManager.stubbedGetResponse = createMockPostsHTML()
        _ = try await repository.getBestPosts(range: .day, page: 1)
        #expect(callbackRecorder.calls.count == 1, "Ranged Best must not overwrite the default Best widget snapshot")
    }

    @Test("Best month and year are rejected by the HTML repository")
    func getBestPostsRejectsAlgoliaRanges() async {
        await #expect(throws: HackersKitError.self) {
            _ = try await postRepository.getBestPosts(range: .month, page: 1)
        }
        await #expect(throws: HackersKitError.self) {
            _ = try await postRepository.getBestPosts(range: .year, page: 1)
        }
        #expect(mockNetworkManager.getCallCount == 0)
    }

    @Test("Malformed feed HTML surfaces scraper error")
    func malformedFeedHTMLThrows() async {
        mockNetworkManager.stubbedGetResponse = "<html><body><p>No table</p></body></html>"

        await #expect(throws: HackersKitError.self) {
            _ = try await postRepository.getPosts(type: .news, page: 1, nextId: nil)
        }
    }

    // MARK: - GetPost Tests

    @Test("Get post")
    func getPost() async throws {
        mockNetworkManager.stubbedGetResponse =
            createMockSinglePostWithCommentsHTML(storyID: 123, commentIDs: [201, 202])

        let post = try await postRepository.getPost(id: 123)

        #expect(mockNetworkManager.getCallCount == 1)
        #expect(mockNetworkManager.lastGetURL != nil)
        #expect(mockNetworkManager.lastGetURL!.absoluteString.contains("id=123"))
        #expect(post.id == 123)
        #expect(post.title == "Test Article Title")
        #expect(post.score == 10)
        #expect(post.by == "testuser")
        #expect(post.comments?.count == 2)
        #expect(post.comments?.first?.id == 201)
        if let commentUpvote = post.comments?.first?.voteLinks?.upvote?.absoluteString {
            #expect(commentUpvote.contains("vote?id=201"))
        } else {
            Issue.record("Expected comment upvote link")
        }
    }

    @Test("Flagged comments are parsed as collapsed placeholders")
    func flaggedCommentPlaceholder() async throws {
        mockNetworkManager.stubbedGetResponse = createMockPostWithFlaggedCommentHTML()

        let post = try await postRepository.getPost(id: 123)
        let comments = try #require(post.comments)

        #expect(comments.count == 2)
        #expect(comments[0].id == 201)
        #expect(comments[0].text == "[flagged]")
        #expect(comments[0].isFlagged)
        #expect(comments[0].level == 1)
        #expect(comments[0].visibility == .compact)
        #expect(comments[1].id == 202)
        #expect(comments[1].level == 2)
    }

    @Test("Get Ask HN post includes top text")
    func getAskPostIncludesTopText() async throws {
        mockNetworkManager.stubbedGetResponse = createMockAskPostHTML(id: 456)

        let post = try await postRepository.getPost(id: 456)

        let topComment = post.comments?.first

        #expect(post.text?.contains("Intro text") == true)
        #expect(topComment != nil)
        #expect(topComment?.id == -456)
        #expect(topComment?.level == 0)
        #expect(topComment?.age == "4 hours ago")
        #expect(topComment?.text.contains("Intro text") == true)
        #expect(topComment?.text.contains("<p>First paragraph</p>") == true)
        #expect(topComment?.text.contains("<p>Second paragraph</p>") == true)
    }

    @Test("Get post from comment id resolves parent story")
    func getPostFromCommentID() async throws {
        let commentID = 999
        let parentCommentID = 998
        let storyID = 321

        mockNetworkManager.enqueueGetResponse(
            createMockCommentPermalinkHTML(commentID: commentID, parentCommentID: parentCommentID, storyID: storyID)
        )
        mockNetworkManager.enqueueGetResponse(
            createMockSinglePostWithCommentsHTML(storyID: storyID, commentIDs: [commentID])
        )

        let post = try await postRepository.getPost(id: commentID)

        #expect(mockNetworkManager.getCallCount == 2)
        #expect(post.id == storyID)
        #expect(post.comments?.contains(where: { $0.id == commentID }) == true)
    }

    @Test("Unresolvable permalink chain is bounded and throws")
    func unresolvablePermalinkChainThrows() async {
        // Enqueue a chain of permalinks longer than maxParentResolutionDepth, each pointing
        // at the next, none of which ever contain a story fatitem. The depth guard must
        // stop the recursion and throw rather than looping indefinitely.
        for index in 0..<8 {
            let current = 2000 + index
            let parent = 2000 + index + 1
            let story = 2000 + index + 2
            mockNetworkManager.enqueueGetResponse(
                createMockCommentPermalinkHTML(commentID: current, parentCommentID: parent, storyID: story)
            )
        }

        await #expect(throws: HackersKitError.self) {
            _ = try await postRepository.getPost(id: 2000)
        }

        // The depth guard must bound the recursion: with maxParentResolutionDepth = 5,
        // resolution stops after exactly 6 fetches (depth 0..5 attempt, guard trips at 6).
        // Asserting the count proves bounding — "throws" alone would also pass if some
        // other error fired early or the mock queue simply ran dry.
        #expect(
            mockNetworkManager.getCallCount <= 6,
            "Depth guard must bound fetches, got \(mockNetworkManager.getCallCount)"
        )
    }

    @Test("Parent id resolves even with extra query parameters")
    func parentIDWithExtraQueryParams() async throws {
        let commentID = 888
        let storyID = 777
        mockNetworkManager.enqueueGetResponse(
            createMockCommentPermalinkWithExtraParamsHTML(commentID: commentID, storyID: storyID)
        )
        mockNetworkManager.enqueueGetResponse(
            createMockSinglePostWithCommentsHTML(storyID: storyID, commentIDs: [commentID])
        )

        let post = try await postRepository.getPost(id: commentID)

        #expect(post.id == storyID)
    }

    // MARK: - Vote Tests

    @Test("Upvote post")
    func upvotePost() async throws {
        let voteLinks = VoteLinks(upvote: URL(string: "/vote?id=123&how=up")!, unvote: nil)
        let post = createTestPost(voteLinks: voteLinks)

        try await postRepository.upvote(post: post)

        #expect(mockNetworkManager.getCallCount == 1)
        #expect(mockNetworkManager.lastGetURL != nil)
        #expect(mockNetworkManager.lastGetURL!.absoluteString.contains("news.ycombinator.com"))
        #expect(mockNetworkManager.lastGetURL!.absoluteString.contains("vote"))
    }

    // Unvote post test removed

    @Test("Unvote accepted when response shows the vote removed")
    func unvotePostAcceptedFromVoteResponse() async throws {
        let voteLinks = VoteLinks(
            upvote: URL(string: "/vote?id=123&how=up")!,
            unvote: URL(string: "/vote?id=123&how=un&goto=news")!
        )
        let post = createTestPost(voteLinks: voteLinks)
        // HN redirects to the rewritten goto target (the item page), which shows a
        // plain (not hidden) upvote arrow — proof the vote is gone.
        mockNetworkManager.enqueueGetResponse(upvotedItemPageHTML(id: 123, upvoted: false))

        try await postRepository.unvote(post: post)

        #expect(mockNetworkManager.getCallCount == 1, "Unvote must be a single request")
        #expect(
            mockNetworkManager.lastGetURL?.absoluteString.contains("goto=item%3Fid%3D123") == true,
            "goto must be rewritten to the item page so the response carries the vote state"
        )
        #expect(mockNetworkManager.lastGetURL?.absoluteString.contains("how=un") == true)
    }

    @Test("Unvote refused when response still shows the vote standing")
    func unvoteRefusedWhenVoteResponseStillShowsVote() async throws {
        let voteLinks = VoteLinks(
            upvote: URL(string: "/vote?id=123&how=up")!,
            unvote: URL(string: "/vote?id=123&how=un&goto=item%3Fid%3D123")!
        )
        let post = createTestPost(voteLinks: voteLinks)
        // A months-old unvote: HN answers with a normal-looking redirect page, but
        // the unvote link is still there — the vote was silently kept.
        mockNetworkManager.enqueueGetResponse(upvotedItemPageHTML(id: 123, upvoted: true))

        do {
            try await postRepository.unvote(post: post)
            Issue.record("Expected voteRejected when the vote is still shown after unvoting")
        } catch let error as HackersKitError {
            guard case HackersKitError.voteRejected = error else {
                Issue.record("Expected voteRejected, got \(error)")
                return
            }
        }
        #expect(mockNetworkManager.getCallCount == 1)
    }

    @Test("Unvote with no recognizable item in response counts as applied")
    func unvoteInconclusiveResponseCountsAsApplied() async throws {
        let voteLinks = VoteLinks(
            upvote: URL(string: "/vote?id=123&how=up")!,
            unvote: URL(string: "/vote?id=123&how=un&goto=news")!
        )
        let post = createTestPost(voteLinks: voteLinks)
        // HN silently ignores refused unvotes with a success-looking redirect; when
        // the response doesn't contain the item at all there is nothing more to
        // learn, and no extra request may be made.
        mockNetworkManager.enqueueGetResponse(
            "<html><body><table class=\"itemlist\"><tr><td>feed</td></tr></table></body></html>"
        )

        try await postRepository.unvote(post: post)

        #expect(mockNetworkManager.getCallCount == 1, "No verification refetch may be issued")
    }

    @Test("Unvote refused with vote-too-old error page throws voteRejected")
    func unvotePostRejectedTooOld() async throws {
        let voteLinks = VoteLinks(
            upvote: URL(string: "/vote?id=123&how=up")!,
            unvote: URL(string: "/vote?id=123&how=un&goto=news")!
        )
        let post = createTestPost(voteLinks: voteLinks)
        mockNetworkManager.enqueueGetResponse(
            "<html><body>Vote too old to be modified.</body></html>"
        )

        do {
            try await postRepository.unvote(post: post)
            Issue.record("Expected voteRejected for an out-of-window unvote")
        } catch let error as HackersKitError {
            guard case HackersKitError.voteRejected = error else {
                Issue.record("Expected voteRejected, got \(error)")
                return
            }
        }
        #expect(mockNetworkManager.getCallCount == 1, "Bare refusal should not trigger a refetch")
    }

    @Test("Unknown bare error page served at /vote also throws voteRejected")
    func unvotePostRejectedUnknownErrorPage() async throws {
        let voteLinks = VoteLinks(
            upvote: URL(string: "/vote?id=123&how=up")!,
            unvote: URL(string: "/vote?id=123&how=un&goto=news")!
        )
        let post = createTestPost(voteLinks: voteLinks)
        // No redirect away from /vote and no page structure — must not count as success.
        mockNetworkManager.enqueueGetResponse("<html><body>Some future refusal text.</body></html>")

        do {
            try await postRepository.unvote(post: post)
            Issue.record("Expected voteRejected for a refusal served at /vote")
        } catch let error as HackersKitError {
            guard case HackersKitError.voteRejected = error else {
                Issue.record("Expected voteRejected, got \(error)")
                return
            }
        }
    }

    @Test("Rejected comment unvote throws voteRejected")
    func unvoteCommentRejected() async throws {
        let voteLinks = VoteLinks(
            upvote: URL(string: "/vote?id=456&how=up")!,
            unvote: URL(string: "/vote?id=456&how=un&goto=item%3Fid%3D123")!
        )
        let comment = createTestComment(voteLinks: voteLinks, upvoted: true)
        let post = createTestPost()
        mockNetworkManager.enqueueGetResponse(
            "<html><body>Can't make that vote.</body></html>"
        )

        do {
            try await postRepository.unvote(comment: comment, for: post)
            Issue.record("Expected voteRejected for a refused comment unvote")
        } catch let error as HackersKitError {
            guard case HackersKitError.voteRejected = error else {
                Issue.record("Expected voteRejected, got \(error)")
                return
            }
        }
    }

    @Test("Comment unvote verifies the comment's own state")
    func unvoteCommentRefusedByState() async throws {
        let voteLinks = VoteLinks(
            upvote: URL(string: "/vote?id=456&how=up")!,
            unvote: URL(string: "/vote?id=456&how=un&goto=item%3Fid%3D123")!
        )
        let comment = createTestComment(voteLinks: voteLinks, upvoted: true)
        let post = createTestPost()
        // Response still shows comment 456 as upvoted: unvote silently ignored.
        mockNetworkManager.enqueueGetResponse(upvotedItemPageHTML(id: 456, upvoted: true))

        do {
            try await postRepository.unvote(comment: comment, for: post)
            Issue.record("Expected voteRejected when the comment is still shown upvoted")
        } catch let error as HackersKitError {
            guard case HackersKitError.voteRejected = error else {
                Issue.record("Expected voteRejected, got \(error)")
                return
            }
        }
        #expect(
            mockNetworkManager.lastGetURL?.absoluteString.contains("goto=item%3Fid%3D456") == true,
            "goto must point at the comment so its own vote state comes back"
        )
    }

    @Test("Upvote post without vote links")
    func upvotePostWithoutVoteLinks() async {
        let post = createTestPost(voteLinks: nil)

        do {
            try await postRepository.upvote(post: post)
            Issue.record("Expected error for post without vote links")
        } catch {
            #expect(error is HackersKitError)
        }
    }

    @Test("Upvote comment")
    func upvoteComment() async throws {
        let voteLinks = VoteLinks(upvote: URL(string: "/vote?id=456&how=up")!, unvote: nil)
        let comment = createTestComment(voteLinks: voteLinks)
        let post = createTestPost()

        try await postRepository.upvote(comment: comment, for: post)

        #expect(mockNetworkManager.getCallCount == 1)
        #expect(mockNetworkManager.lastGetURL != nil)
        #expect(mockNetworkManager.lastGetURL!.absoluteString.contains("news.ycombinator.com"))
        #expect(mockNetworkManager.lastGetURL!.absoluteString.contains("vote"))
        // The repository performs the vote and reports success/failure; it does not mutate
        // the caller's comment. Optimistic upvoted state is owned by the view model.
    }

    // Unvote comment test removed

    // MARK: - Post Feed Upvoted State Tests

    @Test("Parse upvoted post from feed HTML (nosee + explicit unvote)")
    func parseUpvotedPostFromFeed() async throws {
        mockNetworkManager.stubbedGetResponse = createMockFeedHTMLWithUpvotedPost()

        let posts = try await postRepository.getPosts(type: .news, page: 1, nextId: nil)

        #expect(posts.count == 2, "Should parse two posts")

        let upvotedPost = posts.first { $0.id == 45_237_717 }
        let alsoUpvotedHiddenArrow = posts.first { $0.id == 45_238_055 }

        #expect(upvotedPost != nil, "Should find upvoted post")
        #expect(alsoUpvotedHiddenArrow != nil, "Should find post with hidden upvote arrow (nosee)")

        #expect(upvotedPost?.upvoted == true, "Post with explicit unvote link should be marked as upvoted")
        #expect(alsoUpvotedHiddenArrow?.upvoted == true, "Post with 'nosee' upvote link should be marked as upvoted")

        #expect(upvotedPost?.voteLinks?.unvote != nil, "Upvoted post should have unvote link")
        #expect(upvotedPost?.voteLinks?.upvote != nil, "Upvoted post should still have upvote link available")

        // For the 'nosee' case without explicit unvote, we derive the unvote URL
        #expect(alsoUpvotedHiddenArrow?.voteLinks?.unvote != nil, "Hidden upvote arrow should yield a derived unvote link")
        #expect(alsoUpvotedHiddenArrow?.voteLinks?.unvote?.absoluteString.contains("how=un") == true,
                "Derived unvote link should use how=un")
    }

    // Derived unvote link test removed

    // Unvote after optimistic upvote test removed

    // MARK: - Comments Tests

    @Test("Get comments")
    func getComments() async throws {
        mockNetworkManager.stubbedGetResponse =
            createMockSinglePostWithCommentsHTML(storyID: 123, commentIDs: [456, 789, 790])
        let post = createTestPost()

        let comments = try await postRepository.getComments(for: post)

        #expect(mockNetworkManager.getCallCount == 1)
        #expect(mockNetworkManager.lastGetURL != nil)
        #expect(mockNetworkManager.lastGetURL!.absoluteString.contains("item"))
        #expect(mockNetworkManager.lastGetURL!.absoluteString.contains("id=123"))
        #expect(comments.count == 3)
        #expect(comments[0].id == 456)
        #expect(comments[0].level == 0)
        #expect(comments[1].level == 1)
        #expect(comments[2].level == 2)
        #expect(comments[0].text.contains("Comment 456"))
    }

    @Test("Follows comment pagination (morelink) across pages")
    func getCommentsFollowsPagination() async throws {
        let storyID = 555
        // Page 1: the story plus the first two comments and a "More" link.
        mockNetworkManager.enqueueGetResponse(
            createMockSinglePostWithCommentsHTML(
                storyID: storyID, commentIDs: [601, 602], morelink: true
            )
        )
        // Page 2: two further comments and no more link (last page).
        mockNetworkManager.enqueueGetResponse(
            createMockCommentsPageHTML(storyID: storyID, commentIDs: [603, 604], morelink: false)
        )
        let post = createTestPostWithId(storyID)

        let comments = try await postRepository.getComments(for: post)

        #expect(mockNetworkManager.getCallCount == 2, "Should fetch both comment pages")
        #expect(comments.count == 4, "Should merge comments across pages")
        #expect(comments.map(\.id) == [601, 602, 603, 604])
    }

    @Test("Interrupted second comment page retries only page 2 and merges without error")
    func getCommentsRetriesInterruptedSecondPage() async throws {
        let storyID = 556
        mockNetworkManager.enqueueGetResponse(
            createMockSinglePostWithCommentsHTML(
                storyID: storyID, commentIDs: [611, 612], morelink: true
            )
        )
        mockNetworkManager.enqueueGetError(URLError(.networkConnectionLost))
        mockNetworkManager.enqueueGetResponse(
            createMockCommentsPageHTML(storyID: storyID, commentIDs: [613, 614], morelink: false)
        )

        let post = try await postRepository.getPost(id: storyID)
        let comments = try #require(post.comments)

        #expect(
            mockNetworkManager.requestedGetURLs.map(\.absoluteString) == [
                "https://news.ycombinator.com/item?id=556",
                "https://news.ycombinator.com/item?id=556&p=2",
                "https://news.ycombinator.com/item?id=556&p=2"
            ],
            "Should fetch page 1 once and retry only the interrupted page 2"
        )
        #expect(comments.map(\.id) == [611, 612, 613, 614])
    }

    @Test("Does not fetch additional pages when there is no morelink")
    func getCommentsSinglePage() async throws {
        mockNetworkManager.stubbedGetResponse =
            createMockSinglePostWithCommentsHTML(storyID: 999, commentIDs: [700, 701], morelink: false)
        let post = createTestPostWithId(999)

        _ = try await postRepository.getComments(for: post)

        #expect(mockNetworkManager.getCallCount == 1, "Should fetch only the first page")
    }

    // MARK: - Error Handling Tests

    @Test("A missing thread does not trigger repeat requests")
    func missingThreadIsNotRetried() async {
        mockNetworkManager.enqueueGetStatus(404)

        await #expect(throws: URLError.self) {
            _ = try await postRepository.getPost(id: 123)
        }
        #expect(mockNetworkManager.getCallCount == 1)
    }

    @Test("A server outage ends after the third attempt")
    func transientServerFailureIsBounded() async {
        for _ in 0..<3 {
            mockNetworkManager.enqueueGetStatus(503)
        }

        await #expect(throws: URLError.self) {
            _ = try await postRepository.getPost(id: 123)
        }
        #expect(mockNetworkManager.getCallCount == 3)
    }

    @Test("Network error handling")
    func networkError() async {
        mockNetworkManager.enqueueGetError(URLError(.notConnectedToInternet))
        let post = createTestPost()

        await #expect(throws: URLError.self) {
            _ = try await postRepository.getComments(for: post)
        }
    }

    // MARK: - Helper Methods

    private func createTestPost(voteLinks: VoteLinks? = nil) -> Post {
        Post(
            id: 123,
            url: URL(string: "https://example.com/post")!,
            title: "Test Post",
            age: "2 hours ago",
            commentsCount: 5,
            by: "testuser",
            score: 10,
            postType: .news,
            upvoted: false,
            voteLinks: voteLinks,
        )
    }

    private func createTestPostWithId(_ id: Int, voteLinks: VoteLinks? = nil, upvoted: Bool = false) -> Post {
        Post(
            id: id,
            url: URL(string: "https://example.com/post")!,
            title: "Test Post",
            age: "2 hours ago",
            commentsCount: 5,
            by: "testuser",
            score: 10,
            postType: .news,
            upvoted: upvoted,
            voteLinks: voteLinks,
        )
    }

    private func createTestComment(voteLinks: VoteLinks? = nil, upvoted: Bool = false) -> Domain.Comment {
        Domain.Comment(
            id: 456,
            age: "1 hour ago",
            text: "Test comment",
            by: "commenter",
            level: 0,
            upvoted: upvoted,
            voteLinks: voteLinks,
        )
    }

    /// Minimal item page showing the item's vote area the way HN renders it for a
    /// logged-in user: an upvoted item has a hidden (`nosee`) arrow plus an unvote
    /// link, an un-upvoted item a plain arrow.
    private func upvotedItemPageHTML(id: Int, upvoted: Bool) -> String {
        let voteArea: String
        if upvoted {
            voteArea = """
                <a id='up_\(id)' class='clicky nosee' href='vote?id=\(id)&how=up&auth=t'>
                    <div class='votearrow' title='upvote'></div>
                </a>
                """
        } else {
            voteArea = """
                <a id='up_\(id)' href='vote?id=\(id)&how=up'>
                    <div class='votearrow' title='upvote'></div>
                </a>
                """
        }
        let unvoteArea = upvoted
            ? "\n<span id='unv_\(id)'> | <a id='un_\(id)' class='clicky' href='vote?id=\(id)&how=un&auth=t'>unvote</a></span>"
            : ""

        return """
        <html>
        <body>
        <table class="fatitem">
            <tr class="athing" id="\(id)">
                <td valign="top" class="votelinks">
                    <center>
                        \(voteArea)
                    </center>
                </td>
                <td class="title"><span class="titleline"><a href="https://example.com/a">Title</a></span></td>
            </tr>
            <tr>
                <td colspan="2"></td>
                <td class="subtext">
                    <span class="score" id="score_\(id)">10 points</span>
                    <span class="age">2 hours ago</span>\(unvoteArea)
                </td>
            </tr>
        </table>
        </body>
        </html>
        """
    }

    private func createMockPostsHTML() -> String {
        """
        <html>
        <body>
        <table class="itemlist">
            <tr class="athing submission" id="123">
                <td align="right" valign="top" class="title"><span class="rank">1.</span></td>
                <td valign="top" class="votelinks">
                    <center>
                        <a id='up_123' href='vote?id=123&how=up'>
                            <div class='votearrow' title='upvote'></div>
                        </a>
                    </center>
                </td>
                <td class="title">
                    <span class="titleline">
                        <a href="https://example.com/article">Test Article Title</a>
                    </span>
                </td>
            </tr>
            <tr>
                <td colspan="2"></td>
                <td class="subtext">
                    <span class="score">10 points</span>
                    <span class="age" title="2023-01-01T10:00:00">2 hours ago</span>
                    <a class="hnuser" href="user?id=testuser">testuser</a>
                    <a href="item?id=123">5&nbsp;comments</a>
                </td>
            </tr>
        </table>
        </body>
        </html>
        """
    }

    private func createMockSinglePostHTML(id: Int = 123) -> String {
        """
        <html>
        <body>
        <table class="fatitem">
            <tr class="athing" id="\(id)">
                <td>
                    <span class="titleline">
                        <a href="https://example.com/article">Test Article Title</a>
                    </span>
                </td>
            </tr>
            <tr>
                <td>
                    <span class="score">10 points</span>
                    <span class="age" title="2023-01-01T10:00:00">2 hours ago</span>
                    <a class="hnuser" href="user?id=testuser">testuser</a>
                    <a href="item?id=\(id)">5 comments</a>
                </td>
            </tr>
        </table>
        </body>
        </html>
        """
    }

    private func createMockAskPostHTML(id: Int) -> String {
        """
        <html>
        <body>
        <table class="fatitem">
            <tr class="athing submission" id="\(id)">
                <td align="right" valign="top" class="title"><span class="rank"></span></td>
                <td valign="top" class="votelinks"></td>
                <td class="title">
                    <span class="titleline">
                        <a href="item?id=\(id)">Ask HN Example</a>
                    </span>
                </td>
            </tr>
            <tr>
                <td colspan="2"></td>
                <td class="subtext">
                    <span class="subline">
                        <span class="score">12 points</span>
                        by <a href="user?id=asker" class="hnuser">asker</a>
                        <span class="age" title="2023-01-01T12:00:00"><a href="item?id=\(id)">4 hours ago</a></span>
                        <a href="item?id=\(id)">3&nbsp;comments</a>
                    </span>
                </td>
            </tr>
            <tr>
                <td colspan="2"></td>
                <td>
                    <div class="toptext">Intro text<p>First paragraph</p><p>Second paragraph</p></div>
                </td>
            </tr>
        </table>
        </body>
        </html>
        """
    }

    private func createMockSinglePostWithCommentsHTML(
        storyID: Int, commentIDs: [Int], morelink: Bool = false
    ) -> String {
        let commentsHTML = commentTreeRowsHTML(storyID: storyID, commentIDs: commentIDs)
        let moreLinkHTML = morelink ? """
        <a href="item?id=\(storyID)&p=2" class="morelink">More</a>
        """ : ""

        return """
        <html>
        <body>
        <table class=\"fatitem\">
            <tr class=\"athing\" id=\"\(storyID)\">
                <td>
                    <span class=\"titleline\">
                        <a href=\"https://example.com/article\">Test Article Title</a>
                    </span>
                </td>
            </tr>
            <tr>
                <td>
                    <span class=\"score\">10 points</span>
                    <span class=\"age\" title=\"2023-01-01T10:00:00\">2 hours ago</span>
                    <a class=\"hnuser\" href=\"user?id=testuser\">testuser</a>
                    <a href=\"item?id=\(storyID)\">5 comments</a>
                </td>
            </tr>
        </table>
        <table class=\"comment-tree\">
            \(commentsHTML)
            \(moreLinkHTML)
        </table>
        </body>
        </html>
        """
    }

    /// Renders a standalone comment page (no fatitem story header) used to model HN's
    /// paginated comment threads, optionally including a "More" link to the next page.
    private func createMockCommentsPageHTML(
        storyID: Int, commentIDs: [Int], morelink: Bool
    ) -> String {
        let commentsHTML = commentTreeRowsHTML(storyID: storyID, commentIDs: commentIDs)
        let moreLinkHTML = morelink ? """
        <a href="item?id=\(storyID)&p=2" class="morelink">More</a>
        """ : ""

        return """
        <html>
        <body>
        <table class=\"comment-tree\">
            \(commentsHTML)
            \(moreLinkHTML)
        </table>
        </body>
        </html>
        """
    }

    /// Shared builder for `<tr class="comtr">` rows used by both the story fixture and the
    /// standalone comment-page fixture.
    private func commentTreeRowsHTML(storyID: Int, commentIDs: [Int]) -> String {
        commentIDs.enumerated().map { index, id -> String in
            let indentWidth = index * 40
            return """
            <tr class=\"athing comtr\" id=\"\(id)\">
                <td>
                    <table>
                        <tr>
                            <td class=\"ind\" indent=\"\(indentWidth)\"><img src=\"s.gif\" height=\"1\" width=\"\(indentWidth)\"></td>
                            <td valign=\"top\" class=\"votelinks\"><center><a id='up_\(id)' href='vote?id=\(id)&how=up&goto=item%3Fid%3D\(storyID)'><div class='votearrow' title='upvote'></div></a></center></td>
                            <td class=\"default\">
                                <div style=\"margin-top:2px; margin-bottom:-10px;\">
                                    <span class=\"comhead\">
                                        <a href=\"user?id=commenter\" class=\"hnuser\">commenter</a>
                                        <span class=\"age\" title=\"2023-01-01T10:00:00\"><a href=\"item?id=\(id)\">1 hour ago</a></span>
                                        <span id=\"unv_\(id)\"></span>
                                        <span class=\"navs\"></span>
                                    </span>
                                </div>
                                <br>
                                <div class=\"comment\">
                                    <div class=\"commtext c00\">Comment \(id)</div>
                                </div>
                            </td>
                        </tr>
                    </table>
                </td>
            </tr>
            """
        }.joined(separator: "\n")
    }

    private func createMockPostWithFlaggedCommentHTML() -> String {
        """
        <html>
        <body>
        <table class="fatitem">
            <tr class="athing" id="123">
                <td><span class="titleline"><a href="https://example.com/article">Test Article Title</a></span></td>
            </tr>
            <tr><td>
                <span class="score">10 points</span>
                <span class="age">2 hours ago</span>
                <a class="hnuser">testuser</a>
                <a href="item?id=123">2 comments</a>
            </td></tr>
        </table>
        <table class="comment-tree">
            <tr class="athing comtr coll" id="201"><td><table><tr>
                <td class="ind" indent="1"><img src="s.gif" width="40"></td>
                <td class="votelinks nosee"></td>
                <td class="default">
                    <span class="comhead">
                        <a class="hnuser">flagged-user</a>
                        <span class="age">1 hour ago</span>
                    </span>
                    <div class="comment noshow">[flagged]<div class="reply"></div></div>
                </td>
            </tr></table></td></tr>
            <tr class="athing comtr noshow" id="202"><td><table><tr>
                <td class="ind" indent="2"><img src="s.gif" width="80"></td>
                <td class="votelinks"></td>
                <td class="default">
                    <span class="comhead">
                        <a class="hnuser">reply-user</a>
                        <span class="age">30 minutes ago</span>
                    </span>
                    <div class="comment"><div class="commtext c00">Visible reply</div></div>
                </td>
            </tr></table></td></tr>
        </table>
        </body>
        </html>
        """
    }

    private func createMockCommentPermalinkHTML(commentID: Int, parentCommentID: Int, storyID: Int) -> String {
        """
        <html>
        <body>
        <table class=\"fatitem\">
            <tr class=\"athing\" id=\"\(commentID)\"></tr>
        </table>
        <span class=\"navs\">
            | <a href=\"item?id=\(parentCommentID)\">parent</a>
            <span class=\"onstory\"> | on: <a href=\"item?id=\(storyID)\">Story Title</a></span>
        </span>
        </body>
        </html>
        """
    }

    private func createMockCommentsHTML() -> String {
        """
        <html>
        <body>
        <table class="comment-tree">
            <tr class="athing comtr" id="456">
                <td>
                    <div class="comment">
                        <span class="age">1 hour ago</span>
                        <a class="hnuser" href="user?id=commenter">commenter</a>
                        <div class="comment-body">This is a test comment</div>
                    </div>
                </td>
            </tr>
        </table>
        </body>
        </html>
        """
    }

    /// Permalink fixture whose on-story link carries extra query parameters, exercising the
    /// URLComponents-based parent-id parser (the old `components(separatedBy:)` approach
    /// would have returned "777&foo=bar" and failed to parse an int).
    private func createMockCommentPermalinkWithExtraParamsHTML(commentID: Int, storyID: Int) -> String {
        """
        <html>
        <body>
        <table class=\"fatitem\">
            <tr class=\"athing\" id=\"\(commentID)\"></tr>
        </table>
        <span class=\"navs\">
            <span class=\"onstory\"> | on: <a href=\"item?id=\(storyID)&foo=bar\">Story Title</a></span>
        </span>
        </body>
        </html>
        """
    }

    private func createMockFeedHTMLWithUpvotedPost() -> String {
        """
        <html>
        <body>
        <table id="hnmain">
            <tr class="athing submission" id="45238055">
                <td align="right" valign="top" class="title">
                    <span class="rank">1.</span>
                </td>
                <td valign="top" class="votelinks">
                    <center>
                        <a id='up_45238055' class='clicky nosee' href='vote?id=45238055&amp;how=up&amp;auth=test&amp;goto=news'>
                            <div class='votearrow' title='upvote'></div>
                        </a>
                    </center>
                </td>
                <td class="title">
                    <span class="titleline">
                        <a href="http://example.com/article1">Not Upvoted Article</a>
                    </span>
                </td>
            </tr>
            <tr>
                <td colspan="2"></td>
                <td class="subtext">
                    <span class="subline">
                        <span class="score" id="score_45238055">241 points</span>
                         by 
                        <a href="user?id=testuser" class="hnuser">testuser</a>
                        <span class="age" title="2025-09-14T07:00:44">
                            <a href="item?id=45238055">3 hours ago</a>
                        </span>
                        <span id="unv_45238055"></span>
                         | 
                        <a href="item?id=45238055">45&nbsp;comments</a>
                    </span>
                </td>
            </tr>
            <tr class="spacer" style="height:5px"></tr>
            <tr class="athing submission" id="45237717">
                <td align="right" valign="top" class="title">
                    <span class="rank">2.</span>
                </td>
                <td valign="top" class="votelinks">
                    <center>
                        <a id='up_45237717' class='clicky nosee' href='vote?id=45237717&amp;how=up&amp;auth=test&amp;goto=news'>
                            <div class='votearrow' title='upvote'></div>
                        </a>
                    </center>
                </td>
                <td class="title">
                    <span class="titleline">
                        <a href="http://example.com/article2">Upvoted Article</a>
                    </span>
                </td>
            </tr>
            <tr>
                <td colspan="2"></td>
                <td class="subtext">
                    <span class="subline">
                        <span class="score" id="score_45237717">72 points</span>
                         by 
                        <a href="user?id=testuser2" class="hnuser">testuser2</a>
                        <span class="age" title="2025-09-14T05:42:38">
                            <a href="item?id=45237717">4 hours ago</a>
                        </span>
                        <span id="unv_45237717">
                             |
                            <a id='un_45237717' class='clicky' href='vote?id=45237717&amp;how=un&amp;auth=test&amp;goto=news'>unvote</a>
                        </span>
                         |
                        <a href="item?id=45237717">13&nbsp;comments</a>
                    </span>
                </td>
            </tr>
        </table>
        </body>
        </html>
        """
    }
}

private final class FirstPageRecorder: @unchecked Sendable {
    struct Call: Equatable {
        let type: PostType
        let postIDs: [Int]
    }

    private let lock = NSLock()
    private var stored: [Call] = []

    var calls: [Call] {
        lock.withLock { stored }
    }

    func record(type: PostType, posts: [Post]) {
        lock.withLock {
            stored.append(Call(type: type, postIDs: posts.map(\.id)))
        }
    }
}

@Suite("PostRepository Number Parsing")
struct PostRepositoryNumberParsingTests {
    let repository = PostRepository(networkManager: PostRepositoryTests.MockNetworkManager())

    @Test("Parses plain plural counts")
    func plainPlural() {
        #expect(repository.leadingInt(from: "10 points") == 10)
        #expect(repository.leadingInt(from: "5 comments") == 5)
    }

    @Test("Parses singular 'point' form without dropping to zero")
    func singularPoint() {
        #expect(repository.leadingInt(from: "1 point") == 1)
    }

    @Test("Parses 'Discuss' as zero comments")
    func discuss() {
        #expect(repository.leadingInt(from: "Discuss") == 0)
    }

    @Test("Parses NBSP thousands-separated scores")
    func nbspThousands() {
        #expect(repository.leadingInt(from: "1\u{00A0}234\u{00A0}points") == 1234)
        #expect(repository.leadingInt(from: "1\u{00A0}234\u{00A0}comments") == 1234)
    }

    @Test("Parses narrow no-break space (U+202F) separators")
    func narrowNbsp() {
        #expect(repository.leadingInt(from: "1\u{202F}234\u{202F}points") == 1234)
    }

    @Test("Returns zero for nil and empty input")
    func nilAndEmpty() {
        #expect(repository.leadingInt(from: nil) == 0)
        #expect(repository.leadingInt(from: "") == 0)
    }

    @Test("Regular space separator merges digit groups but stops at the trailing noun")
    func regularSpaceBoundary() {
        // A regular space is included in the separator set because SwiftSoup's text() can
        // collapse NBSP into a space. These pin the assumptions that keep that safe: the
        // separator only bridges digits, and a non-digit after the space ends the number.
        #expect(repository.leadingInt(from: "1 234 points") == 1234, "space-bridged digits merge")
        #expect(repository.leadingInt(from: "5 3 hidden") == 53, "two leading digit groups merge")
        #expect(repository.leadingInt(from: "5 comments 3 hidden") == 5, "trailing noun ends the number")
    }

    @Test("Stops at non-digit suffix")
    func suffix() {
        #expect(repository.leadingInt(from: "42 points by alice") == 42)
    }
}

@Suite("PostRepository NBSP Score Parsing")
struct PostRepositoryNBSPParsingTests {
    let network = PostRepositoryTests.MockNetworkManager()
    var postRepository: PostRepository {
        PostRepository(networkManager: network)
    }

    @Test("Parses NBSP-formatted score and singular score from feed HTML")
    func nbspAndSingularScoreFromFeed() async throws {
        network.enqueueGetResponse("""
        <html><body><table class="itemlist">
            <tr class="athing submission" id="1">
                <td valign="top" class="votelinks"><center><a id='up_1' href='vote?id=1&how=up'><div class='votearrow'></div></a></center></td>
                <td class="title"><span class="titleline"><a href="https://example.com/a">A</a></span></td>
            </tr>
            <tr><td colspan="2"></td><td class="subtext">
                <span class="score">1\u{00A0}234\u{00A0}points</span>
                <span class="age" title="t">2 hours ago</span>
                <a class="hnuser" href="user?id=u">u</a>
                <a href="item?id=1">1 comment</a>
            </td></tr>
            <tr class="athing submission" id="2">
                <td valign="top" class="votelinks"><center><a id='up_2' href='vote?id=2&how=up'><div class='votearrow'></div></a></center></td>
                <td class="title"><span class="titleline"><a href="https://example.com/b">B</a></span></td>
            </tr>
            <tr><td colspan="2"></td><td class="subtext">
                <span class="score">1 point</span>
                <span class="age" title="t">2 hours ago</span>
                <a class="hnuser" href="user?id=u">u</a>
                <a href="item?id=2">Discuss</a>
            </td></tr>
        </table></body></html>
        """)

        let posts = try await postRepository.getPosts(type: .news, page: 1, nextId: nil)

        #expect(posts.count == 2)
        #expect(posts[0].score == 1234, "NBSP-separated score should parse to 1234")
        #expect(posts[0].commentsCount == 1, "Singular '1 point' comment count should parse to 1")
        #expect(posts[1].score == 1, "Singular '1 point' score should parse to 1")
        #expect(posts[1].commentsCount == 0, "'Discuss' should parse to 0 comments")
    }
}

// swiftlint:enable type_body_length

extension PostRepositoryTests {
    @Test("Comment upvote rejects unauthenticated message without a login form")
    func upvoteCommentRejectsUnauthenticatedMessage() async {
        let voteLinks = VoteLinks(upvote: URL(string: "/vote?id=456&how=up")!, unvote: nil)
        let comment = createTestComment(voteLinks: voteLinks)
        let post = createTestPost()
        mockNetworkManager.stubbedGetResponse = "You have to be logged in to vote."

        do {
            try await postRepository.upvote(comment: comment, for: post)
            Issue.record("Expected unauthenticated comment vote response")
        } catch let error as HackersKitError {
            guard case .unauthenticated = error else {
                Issue.record("Expected HackersKitError.unauthenticated, got \(error)")
                return
            }
        } catch {
            Issue.record("Expected HackersKitError.unauthenticated, got \(error)")
        }
    }

}
