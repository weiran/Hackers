import Data
import Foundation
import Observation

nonisolated enum StoryReplies: String, Codable, CaseIterable {
    case all = "All Comments"
    case topLevel = "Top-Level Comments"
    case muted = "Muted"
}

nonisolated private struct ReplyReads: Codable, Equatable {
    var through = Date.distantPast
    var ids = Set<Int>()

    mutating func merge(_ other: Self) {
        through = max(through, other.through)
        ids.formUnion(other.ids)
        if ids.count > 4000 { ids = Set(ids.sorted(by: >).prefix(4000)) }
    }
}

nonisolated private struct ReplyCache: Codable {
    var index = ReplyIndex()
    var items = [Int: InboxReply]()
    var modes = [Int: StoryReplies]()
    var reads = ReplyReads()
    var started: Date?
    var alerts = false

    /// Keep the active account's recent history on disk. A serial queue
    /// preserves write order when several replies are opened in quick succession.
    private static let queue = DispatchQueue(label: "Hackers.ReplyCache", qos: .utility)

    private static func file(_ name: String) -> URL {
        let account = name.utf8.map { String(format: "%02x", $0) }.joined()
        return URL.applicationSupportDirectory.appending(path: "replies-\(account).json")
    }

    static func load(_ name: String) -> Self {
        queue.sync {
            guard let data = try? Data(contentsOf: file(name)),
                  let cache = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
            return cache
        }
    }

    func save(_ name: String, unread: Set<Int>) {
        Self.queue.async {
            var snapshot = self
            if items.count > 1000 {
                let keep = Set(items.keys.sorted(by: >).prefix(1000)).union(unread)
                snapshot.items = items.filter { keep.contains($0.key) }
            }
            let url = Self.file(name)
            let directory = url.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? JSONEncoder().encode(snapshot).write(to: url, options: .atomic)
        }
    }

    func includes(_ reply: InboxReply) -> Bool {
        if reply.original != nil { return true }
        switch modes[reply.storyID] ?? .topLevel {
        case .all: return true
        case .topLevel: return reply.parentID == reply.storyID
        case .muted: return false
        }
    }
}

@MainActor
@Observable
final class ReplyInbox {
    private let repository: ProfileRepository
    private let cloud: NSUbiquitousKeyValueStore?
    private var cache = ReplyCache()
    private var cursor: ReplyCursor?
    private var generation = 0
    private(set) var username: String?
    private(set) var replies = [InboxReply]()
    private(set) var unread = Set<Int>()
    private(set) var loading = false
    private(set) var failed = false
    private(set) var page = 0
    private(set) var emptyPages = 0
    private(set) var denied = false
    var hasMore: Bool { cursor?.hasMore == true }
    var alerts: Bool { cache.alerts }

    init() {
        #if DEBUG
        if UITestingBootstrap.isEnabled {
            let fixture = ReplyFixture()
            repository = ProfileRepository { try await fixture.fetch($0) }
            cloud = nil
            return
        }
        #endif
        repository = ProfileRepository()
        cloud = .default
        cloud?.synchronize()
    }

    func select(_ name: String?) {
        guard username != name else { return }
        generation += 1
        if let username, cloud != nil { ReplyAlerts.clear(for: username) }
        username = name
        cache = ReplyCache()
        cursor = nil
        loading = false
        failed = false
        denied = false
        page = 0
        emptyPages = 0
        if let name, cloud != nil { cache = ReplyCache.load(name) }
        update()
    }

    func refresh(more: Bool = false) async {
        guard let username, !loading, !more || hasMore else { return }
        let request = generation
        loading = true
        failed = false
        defer { if request == generation { loading = false } }
        do {
            let batch = try await repository.replies(for: username, index: cache.index, after: more ? cursor : nil)
            guard generation == request, !Task.isCancelled else { return }
            let firstSync = cache.started == nil
            let known = Set(replies.map(\.id))
            apply(batch, more: more)
            if alerts, !more, !firstSync, cloud != nil {
                for reply in replies.filter({ unread.contains($0.id) && !known.contains($0.id) }).prefix(5) {
                    guard generation == request, alerts, !Task.isCancelled else { return }
                    await ReplyAlerts.send(reply, username: username)
                }
            }
        } catch {
            if generation == request, !Task.isCancelled { failed = true }
        }
    }

    private func apply(_ batch: ReplyBatch, more: Bool) {
        cache.index = batch.index
        for story in cache.modes.keys { cache.index.track(story) }
        cursor = batch.cursor
        failed = batch.incomplete
        for var reply in batch.replies {
            if let original = cache.items[reply.id]?.original { reply.original = original }
            cache.items[reply.id] = reply
        }
        if cache.started == nil, !batch.incomplete || !batch.replies.isEmpty {
            cache.started = Date()
        }
        let previousCount = replies.count
        update()
        emptyPages = more && previousCount == replies.count ? emptyPages + 1 : 0
        page += 1
    }

    func markRead(_ id: Int) {
        cache.reads.ids.insert(id)
        update(sync: true)
    }

    func markAllRead() {
        cache.reads.through = Date()
        cache.reads.ids.formUnion(unread)
        update(sync: true)
    }

    func mode(_ story: Int) -> StoryReplies { cache.modes[story] ?? .topLevel }
    func owns(_ story: Int) -> Bool { cache.index.owns(story) }

    func setMode(_ mode: StoryReplies, story: Int) {
        cache.modes[story] = mode
        cache.index.track(story)
        update()
    }

    func setAlerts(_ enabled: Bool) async {
        guard let username, cloud != nil else { return }
        let request = generation
        let accepted = enabled ? await ReplyAlerts.request() : false
        guard generation == request else { return }
        denied = enabled && !accepted
        cache.alerts = accepted
        if !accepted { ReplyAlerts.clear(for: username) }
        update()
    }

    func update(sync: Bool = false) {
        if let username, let cloud {
            let key = "Replies.read." + username
            let remote = cloud.data(forKey: key).flatMap { try? JSONDecoder().decode(ReplyReads.self, from: $0) }
            cache.reads.merge(remote ?? ReplyReads())
            if sync || (remote != nil && remote != cache.reads) {
                cloud.set(try? JSONEncoder().encode(cache.reads), forKey: key)
            }
        }
        replies = cache.items.values.filter(cache.includes).sorted {
            $0.date == $1.date ? $0.id > $1.id : $0.date > $1.date
        }
        let cutoff = max(cache.started ?? .distantFuture, cache.reads.through)
        unread = Set(replies.compactMap {
            $0.date > cutoff && !cache.reads.ids.contains($0.id) ? $0.id : nil
        })
        if let username, cloud != nil { cache.save(username, unread: unread) }
    }
}
