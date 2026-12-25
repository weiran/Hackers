import Data
import Domain
import Foundation
@testable import Hackers
import Testing

@Suite("ProfileModel Tests")
@MainActor
struct ProfileModelTests {
    @Test("loadProfile populates user, handles missing user, and surfaces failures")
    func loadProfileStates() async {
        let model = ProfileModel()

        let validRepo = ProfileRepository { _ in
            #"{"id":"alice","created":1700000000,"karma":500,"about":"Builder"}"#
        }
        await model.loadProfile("alice", repository: validRepo)
        #expect(model.profile?.user.username == "alice")
        #expect(!model.missing)
        #expect(!model.failed)

        let missingRepo = ProfileRepository { _ in "null" }
        await model.loadProfile("ghost", repository: missingRepo)
        #expect(model.profile == nil)
        #expect(model.missing)
        #expect(!model.failed)

        let failingRepo = ProfileRepository { _ in throw URLError(.timedOut) }
        await model.loadProfile("alice", repository: failingRepo)
        #expect(model.failed)
    }

    @Test("ProfileHistoryModel paginates, deduplicates, refreshes, and records failed page")
    func historyPaginationDeduplicationAndErrors() async {
        let history = ProfileHistoryModel(kind: .posts, sort: .recent)

        let pagedRepo = ProfileRepository { url in
            if url.absoluteString.contains("page=0") {
                return """
                {"nbPages":2,"hits":[
                  {"objectID":"10","title":"First","url":"https://example.com/10","author":"alice","points":10,"num_comments":1,"created_at_i":1797724800},
                  {"objectID":"11","title":"Second","url":"https://example.com/11","author":"alice","points":20,"num_comments":2,"created_at_i":1797724700}
                ]}
                """
            }
            return """
            {"nbPages":2,"hits":[
              {"objectID":"11","title":"Second","url":"https://example.com/11","author":"alice","points":20,"num_comments":2,"created_at_i":1797724700},
              {"objectID":"12","title":"Third","url":"https://example.com/12","author":"alice","points":30,"num_comments":3,"created_at_i":1797724600}
            ]}
            """
        }

        await history.load("alice", repository: pagedRepo)
        #expect(history.items.map(\.id) == [10, 11])
        #expect(history.nextPage == 1)

        await history.load("alice", repository: pagedRepo)
        #expect(history.items.map(\.id) == [10, 11, 12], "Duplicate IDs across pages should be skipped")
        #expect(history.nextPage == nil)

        // Refreshing resets back to page 0.
        await history.load("alice", repository: pagedRepo, refreshing: true)
        #expect(history.items.map(\.id) == [10, 11])
        #expect(history.nextPage == 1)

        // Next page failure records failedPage without losing loaded items.
        let failingRepo = ProfileRepository { _ in throw URLError(.networkConnectionLost) }
        await history.load("alice", repository: failingRepo)
        #expect(history.failedPage == 1)
        #expect(history.items.map(\.id) == [10, 11])
    }
}
