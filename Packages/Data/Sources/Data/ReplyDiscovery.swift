import Foundation

public struct ReplyCursor: Sendable {
    var threads: Int?
    var submissions: Int?
    var stories: [Int] = []
    var page = 0
    public init() { submissions = 0 }
    public var hasMore: Bool { threads != nil || submissions != nil || !stories.isEmpty }
}

public struct ReplyIndex: Codable, Sendable {
    var comments = [Int: OwnComment]()
    var submissions = Set<Int>()
    var rotation = 0
    var storyRotation = 0
    var nextThread: Int?
    var nextSubmission: Int?
    var lastSweep: Date?

    /// Always check recent submissions and cycle through older ones without
    /// growing the request URL with the size of the account.
    mutating func storyBatch() -> [Int] {
        let sorted = submissions.sorted(by: >)
        guard sorted.count > 40 else { return sorted }
        let older = sorted.dropFirst(20)
        let start = storyRotation % older.count
        storyRotation += 20
        return Array(sorted.prefix(20)) + Array(older.dropFirst(start).prefix(20))
    }

    var checked = [Int: Set<Int>]()
    public init() {}

    public func owns(_ id: Int) -> Bool { submissions.contains(id) }
    public mutating func track(_ id: Int) { submissions.insert(id) }
}

public struct ReplyBatch: Sendable {
    public var index: ReplyIndex
    public var cursor: ReplyCursor
    public var replies = [InboxReply]()
    public var incomplete = false

    mutating func include(_ page: ReplyThreads) {
        for comment in page.comments { index.comments[comment.id] = comment }
        for reply in page.replies { index.checked[reply.parentID, default: []].insert(reply.id) }
        replies += page.replies
    }
}

extension ProfileRepository {
    public func replies(
        for username: String, index: ReplyIndex, after cursor: ReplyCursor?
    ) async throws -> ReplyBatch {
        guard Self.valid(username) else { throw URLError(.badURL) }
        var batch = ReplyBatch(index: index, cursor: cursor ?? ReplyCursor())
        let sweep = cursor == nil && Date().timeIntervalSince(index.lastSweep ?? .distantPast) >= 900
        if cursor == nil || cursor?.threads != nil {
            do {
                let threads = try await threadPage(username, after: cursor?.threads)
                batch.cursor.threads = threads.next == cursor?.threads ? nil : threads.next
                batch.include(threads)
                if sweep { try await checkOlderThreads(username, recent: threads, batch: &batch) }
            } catch { batch.incomplete = true }
        }
        try Task.checkCancellation()
        do {
            try await loadSubmissions(username, first: cursor == nil, sweep: sweep, batch: &batch)
        } catch { batch.incomplete = true }
        try Task.checkCancellation()
        if sweep, !batch.incomplete { batch.index.lastSweep = Date() }
        return batch
    }

    // Progress through history even if the user never scrolls beyond the newest page.
    private func checkOlderThreads(
        _ username: String, recent: ReplyThreads, batch: inout ReplyBatch
    ) async throws {
        if let next = batch.index.nextThread {
            let older = try await threadPage(username, after: next)
            batch.include(older)
            batch.index.nextThread = older.next == next ? nil : older.next
        } else {
            batch.index.nextThread = recent.next
        }
        try await reconcile(index: &batch.index, replies: &batch.replies, user: username,
                            excluding: Set(recent.comments.map(\.id)))
    }

    private func loadSubmissions(
        _ username: String, first: Bool, sweep: Bool, batch: inout ReplyBatch
    ) async throws {
        if batch.cursor.stories.isEmpty, let page = batch.cursor.submissions {
            let posts = try await history(for: username, kind: .posts, sort: .recent, page: page)
            for post in posts.items { batch.index.track(post.id) }
            batch.cursor.submissions = posts.nextPage
            if sweep {
                if let next = batch.index.nextSubmission {
                    let older = try await history(for: username, kind: .posts, sort: .recent, page: next)
                    for post in older.items { batch.index.track(post.id) }
                    batch.index.nextSubmission = older.nextPage
                } else {
                    batch.index.nextSubmission = posts.nextPage
                }
            }
            batch.cursor.stories = first ? batch.index.storyBatch() : posts.items.map(\.id)
        }
        guard !batch.cursor.stories.isEmpty else { return }
        let result = try await storyComments(batch.cursor)
        for hit in result.hits {
            guard let reply = hit.reply(for: username, index: batch.index) else { continue }
            batch.replies.append(reply)
        }
        batch.cursor.page += 1
        if batch.cursor.page >= result.nbPages {
            batch.cursor.page = 0
            batch.cursor.stories = []
        }
    }

    private func threadPage(_ username: String, after cursor: Int?) async throws -> ReplyThreads {
        let suffix = cursor.map { "&next=\($0)" } ?? ""
        guard let url = URL(string: "https://news.ycombinator.com/threads?id=\(username)\(suffix)")
        else { throw URLError(.badURL) }
        return try await ReplyThreads(html: fetch(url), username: username)
    }

    private func storyComments(_ cursor: ReplyCursor) async throws -> StoryComments {
        var url = URLComponents(string: "https://hn.algolia.com/api/v1/search_by_date")
        let tags = cursor.stories.map { "story_\($0)" }.joined(separator: ",")
        url?.queryItems = [
            URLQueryItem(name: "tags", value: "comment,(\(tags))"),
            URLQueryItem(name: "page", value: String(cursor.page)),
            URLQueryItem(name: "hitsPerPage", value: "100")
        ]
        guard let url = url?.url else { throw URLError(.badURL) }
        return try await decode(url)
    }

    private struct StoryComments: Decodable {
        let hits: [ReplyHit]
        let nbPages: Int
    }

    private struct ReplyHit: Decodable {
        let objectID: String
        let parentId: Int?
        let storyId: Int?
        let storyTitle: String?
        let commentText: String?
        let author: String?
        let createdAtI: TimeInterval

        func reply(for user: String, index: ReplyIndex) -> InboxReply? {
            guard let id = Int(objectID), let parentId, let storyId, index.owns(storyId),
                  let author, author != user, author != "[deleted]", let commentText else { return nil }
            let body = ProfileRepository.text(commentText)
            guard !body.isEmpty, body != "[deleted]", body != "[dead]" else { return nil }
            return InboxReply(id: id, storyID: storyId, title: storyTitle ?? "Discussion", author: author,
                              date: Date(timeIntervalSince1970: createdAtI), text: body,
                              parentID: parentId, original: index.comments[parentId]?.snippet)
        }
    }

    private struct Item: Decodable {
        let id: Int
        let by: String?
        let text: String?
        let time: TimeInterval?
        let kids: [Int]?
        let parent: Int?
        let deleted: Bool?
        let dead: Bool?
    }

    private func decode<T: Decodable>(_ url: URL) async throws -> T {
        let body = try await fetch(url)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(T.self, from: Data(body.utf8))
    }

    private func item(_ id: Int) async throws -> Item? {
        guard let url = URL(string: "https://hacker-news.firebaseio.com/v0/item/\(id).json") else { return nil }
        return try await decode(url)
    }

    /// Rotate older parents off the threads front page. Bound both parent probes
    /// and new child lookups, including when one comment gets hundreds of replies.
    private func reconcile(index: inout ReplyIndex, replies: inout [InboxReply],
                           user: String, excluding recent: Set<Int>) async throws {
        let older = index.comments.keys.filter { !recent.contains($0) }.sorted()
        var budget = 6
        for _ in 0 ..< min(older.count, 3) {
            try Task.checkCancellation()
            let id = older[index.rotation % older.count]
            index.rotation += 1
            guard let parent = index.comments[id], let root = try await item(id), root.by == user else { continue }
            let unknown = Set(root.kids ?? []).subtracting(index.checked[id] ?? [])
            for child in unknown.sorted(by: >).prefix(budget) {
                budget -= 1
                let result = try await item(child)
                index.checked[id, default: []].insert(child)
                guard let result, result.parent == id, result.deleted != true, result.dead != true,
                      let author = result.by, author != user, let date = result.time,
                      let html = result.text else { continue }
                replies.append(InboxReply(id: child, storyID: parent.storyID, title: parent.title, author: author,
                                          date: Date(timeIntervalSince1970: date), text: Self.text(html),
                                          parentID: id, original: parent.snippet))
            }
            if budget == 0 { break }
        }
    }
}
