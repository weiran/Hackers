import Data
import Foundation
@testable import Hackers
import Testing

@Suite("ReplyInbox Tests")
@MainActor
struct ReplyInboxTests {
    private actor StubReplyServer {
        var threadsResponses: [String] = []
        var algoliaStoryComments: [String] = []
        var delayFirstRefresh = false
        var firstRefreshGate: CheckedContinuation<Void, Never>?

        func enqueueThreads(_ html: String) {
            threadsResponses.append(html)
        }

        func enqueueStoryComments(_ json: String) {
            algoliaStoryComments.append(json)
        }

        func holdFirstRefresh() {
            delayFirstRefresh = true
        }

        func releaseHeldRefresh() {
            firstRefreshGate?.resume()
            firstRefreshGate = nil
        }

        func waitUntilRefreshHeld(timeout: Duration = .seconds(2)) async -> Bool {
            let deadline = ContinuousClock.now + timeout
            while firstRefreshGate == nil {
                if ContinuousClock.now >= deadline || Task.isCancelled {
                    return false
                }
                try? await Task.sleep(for: .milliseconds(5))
            }
            return true
        }

        func fetch(_ url: URL) async throws -> String {
            if url.path == "/threads" {
                if delayFirstRefresh {
                    delayFirstRefresh = false
                    await withCheckedContinuation { continuation in
                        firstRefreshGate = continuation
                    }
                }
                guard !threadsResponses.isEmpty else {
                    throw URLError(.cannotFindHost)
                }
                return threadsResponses.removeFirst()
            }
            if url.absoluteString.contains("story_") {
                return algoliaStoryComments.isEmpty
                    ? #"{"nbPages":1,"hits":[]}"#
                    : algoliaStoryComments.removeFirst()
            }
            if url.path.contains("/item/") {
                return "null"
            }
            // Algolia authored-stories lookup
            return #"{"nbPages":1,"hits":[{"objectID":"500","title":"My Story","url":"https://example.com","author":"alice","points":10,"num_comments":2,"created_at_i":1797720000}]}"#
        }
    }

    private func threadsHTML(rows: [(id: Int, depth: Int, author: String, date: String, text: String)]) -> String {
        let body = rows.map { row in
            """
            <tr class="athing comtr" id="\(row.id)"><td class="ind" indent="\(row.depth)"></td><td>
            <span class="comhead"><a href="user?id=\(row.author)">\(row.author)</a>
            <span class="age" title="\(row.date)"></span>
            <span class="onstory"><a href="item?id=500">My Story</a></span></span>
            <div class="commtext">\(row.text)</div></td></tr>
            """
        }.joined()
        return "<table id=\"hnmain\">\(body)</table>"
    }

    @Test("First sync stays quiet, later replies arrive unread, and markRead / markAllRead clear them")
    func firstSyncCutoffAndReadMarking() async {
        let server = StubReplyServer()
        let t0 = Date(timeIntervalSince1970: 1_797_724_800) // 2026-12-20T00:00:00Z
        var currentTime = t0

        // First refresh has only an older reply (before t0).
        await server.enqueueThreads(threadsHTML(rows: [
            (1, 0, "alice", "2026-12-19T10:00:00", "My original comment"),
            (2, 1, "bob", "2026-12-19T11:00:00", "Older reply")
        ]))
        // Second refresh adds two replies after t0.
        await server.enqueueThreads(threadsHTML(rows: [
            (1, 0, "alice", "2026-12-19T10:00:00", "My original comment"),
            (2, 1, "bob", "2026-12-19T11:00:00", "Older reply"),
            (3, 1, "carol", "2026-12-20T01:00:00", "New reply 1"),
            (4, 1, "dave", "2026-12-20T02:00:00", "New reply 2")
        ]))

        let repo = ProfileRepository { try await server.fetch($0) }
        let inbox = ReplyInbox(repository: repo, cloud: nil, now: { currentTime })
        inbox.select("alice")

        await inbox.refresh()
        #expect(inbox.replies.map(\.id) == [2])
        #expect(inbox.unread.isEmpty, "Initial sync establishes cutoff so historical replies stay quiet")

        currentTime = t0.addingTimeInterval(10_800) // +3h
        await inbox.refresh()
        #expect(inbox.unread == [3, 4])

        inbox.markRead(3)
        #expect(inbox.unread == [4])

        inbox.markAllRead()
        #expect(inbox.unread.isEmpty)
    }

    @Test("Story reply mode filters nested comments while always preserving direct replies")
    func storySubscriptionModesPreserveDirectReplies() async {
        let server = StubReplyServer()
        let threads = threadsHTML(rows: [
            (1, 0, "alice", "2026-12-19T10:00:00", "Alice comment"),
            (2, 1, "bob", "2026-12-19T11:00:00", "Direct reply to Alice")
        ])
        await server.enqueueThreads(threads)
        await server.enqueueStoryComments("""
        {"nbPages":1,"hits":[
          {"objectID":"10","story_id":500,"parent_id":500,"story_title":"My Story","author":"top","comment_text":"Top-level comment","created_at_i":1797724800},
          {"objectID":"11","story_id":500,"parent_id":10,"story_title":"My Story","author":"nested","comment_text":"Nested comment","created_at_i":1797724810}
        ]}
        """)

        let repo = ProfileRepository { try await server.fetch($0) }
        let inbox = ReplyInbox(repository: repo, cloud: nil)
        inbox.select("alice")
        await inbox.refresh()

        // Default .topLevel includes direct reply (2) + top-level story comment (10), excludes nested (11).
        #expect(Set(inbox.replies.map(\.id)) == [2, 10])

        inbox.setMode(.all, story: 500)
        #expect(Set(inbox.replies.map(\.id)) == [2, 10, 11])

        inbox.setMode(.muted, story: 500)
        #expect(inbox.replies.map(\.id) == [2], "Muting a story must still keep direct replies to user's own comments")
    }

    @Test("Switching account clears state and ignores stale in-flight refresh")
    func accountSwitchDiscardsStaleRefresh() async {
        let server = StubReplyServer()
        await server.holdFirstRefresh()
        await server.enqueueThreads(threadsHTML(rows: [
            (1, 0, "alice", "2026-12-19T10:00:00", "Alice comment"),
            (2, 1, "bob", "2026-12-19T11:00:00", "Reply for Alice")
        ]))

        let repo = ProfileRepository { try await server.fetch($0) }
        let inbox = ReplyInbox(repository: repo, cloud: nil)
        inbox.select("alice")

        let staleTask = Task { await inbox.refresh() }
        let held = await server.waitUntilRefreshHeld()
        if !held {
            staleTask.cancel()
        }
        #expect(held, "Expected first refresh to suspend on /threads")

        inbox.select("bob")
        await server.releaseHeldRefresh()
        await staleTask.value

        #expect(inbox.username == "bob")
        #expect(inbox.replies.isEmpty)
        #expect(!inbox.loading)
    }
}
