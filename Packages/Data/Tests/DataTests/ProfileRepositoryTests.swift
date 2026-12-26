@testable import Data
import Domain
import Foundation
import Testing

@Suite("ProfileRepository Tests")
struct ProfileRepositoryTests {
    @Test("Loads valid public profile and returns nil for missing user")
    func loadsProfileAndHandlesMissingUser() async throws {
        let repository = ProfileRepository { url in
            if url.lastPathComponent == "pg.json" {
                return #"{"id":"pg","created":1160418092,"karma":157000,"about":"Essays &amp; Lisp"}"#
            }
            return "null"
        }

        let profile = try #require(await repository.profile(for: "pg"))
        #expect(profile.user.username == "pg")
        #expect(profile.user.karma == 157_000)
        #expect(String(profile.about.characters).contains("Essays & Lisp"))

        let missing = try await repository.profile(for: "nobody")
        #expect(missing == nil)

        await #expect(throws: URLError.self) {
            _ = try await repository.profile(for: "bad/user")
        }
    }

    @Test("Parses Algolia post and comment history pages")
    func parsesHistoryPages() async throws {
        let repository = ProfileRepository { url in
            if url.absoluteString.contains("story,author_alice") {
                return """
                {"nbPages":2,"hits":[
                  {"objectID":"101","title":"Swift 6.4","url":"https://swift.org","author":"alice","points":42,"num_comments":9,"created_at_i":1797724800}
                ]}
                """
            }
            return """
            {"nbPages":1,"hits":[
              {"objectID":"202","story_id":101,"story_title":"Swift 6.4","author":"alice","comment_text":"Great release","created_at_i":1797724900}
            ]}
            """
        }

        let postsPage = try await repository.history(for: "alice", kind: .posts, sort: .recent, page: 0)
        #expect(postsPage.items.count == 1)
        #expect(postsPage.nextPage == 1)
        let firstPostItem = try #require(postsPage.items.first)
        if case let .post(post) = firstPostItem {
            #expect(post.id == 101)
            #expect(post.title == "Swift 6.4")
            #expect(post.score == 42)
        } else {
            Issue.record("Expected post item")
        }

        let commentsPage = try await repository.history(for: "alice", kind: .comments, sort: .recent, page: 0)
        #expect(commentsPage.items.count == 1)
        #expect(commentsPage.nextPage == nil)
        let firstCommentItem = try #require(commentsPage.items.first)
        if case let .comment(id, storyID, title, _, text) = firstCommentItem {
            #expect(id == 202)
            #expect(storyID == 101)
            #expect(title == "Swift 6.4")
            #expect(text == "Great release")
        } else {
            Issue.record("Expected comment item")
        }
    }

    @Test("Parses HN threads replies without leaking grandchildren past deleted parents")
    func parsesThreadsAndRespectsDeletedParentBoundary() throws {
        let html = """
        <table id="hnmain">
          <tr class="athing comtr" id="1"><td class="ind" indent="0"></td><td>
            <span class="comhead"><a href="user?id=alice">alice</a><span class="age" title="2026-12-19T10:00:00"></span>
            <span class="onstory"><a href="item?id=500">Story Title</a></span></span>
            <div class="commtext">Alice parent</div></td></tr>
          <tr class="athing comtr" id="2"><td class="ind" indent="1"></td><td>
            <span class="comhead"><a href="user?id=bob">bob</a><span class="age" title="2026-12-19T10:05:00"></span></span>
            <div class="commtext">Direct reply to Alice</div></td></tr>
          <tr class="athing comtr" id="3"><td class="ind" indent="1"></td><td>
            <span class="comhead"><a href="user?id=carol">carol</a><span class="age" title="2026-12-19T10:06:00"></span></span>
            <div class="commtext">[deleted]</div></td></tr>
          <tr class="athing comtr" id="4"><td class="ind" indent="2"></td><td>
            <span class="comhead"><a href="user?id=dave">dave</a><span class="age" title="2026-12-19T10:07:00"></span></span>
            <div class="commtext">Reply to deleted comment</div></td></tr>
        </table>
        <a class="morelink" href="threads?id=alice&amp;next=99">More</a>
        """

        let parsed = try ReplyThreads(html: html, username: "alice")
        #expect(parsed.comments.map(\.id) == [1])
        #expect(parsed.replies.map(\.id) == [2])
        #expect(parsed.replies.first?.author == "bob")
        #expect(parsed.replies.first?.original == "Alice parent")
        #expect(parsed.next == 99)
    }
}
