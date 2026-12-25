import Foundation

/// Only reader actions reach this store. Revealing a link or a newly posted
/// reply can change the visible tree without overwriting a saved choice.
public final class CollapsedThreadsStore: Sendable {
    private struct Story: Codable {
        let id: Int
        var choices: [Int: Bool]
    }

    private let file: URL
    private let queue = DispatchQueue(label: "Hackers.CollapsedThreads", qos: .utility)

    public init(file: URL = URL.applicationSupportDirectory.appending(path: "CollapsedThreads.json")) {
        self.file = file
    }

    func choices(for storyID: Int) async -> [Int: Bool] {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                continuation.resume(returning: read().first { $0.id == storyID }?.choices ?? [:])
            }
        }
    }

    // Queue synchronously at the point of the tap. A subsequent load will
    // observe all previous changes, even if the old view model was evicted.
    func setCollapsed(_ collapsed: Bool, commentID: Int, storyID: Int) {
        guard storyID > 0, commentID > 0 else { return }
        queue.async { [self] in
            var history = read()
            let index = history.firstIndex { $0.id == storyID }
            var story = index.map { history.remove(at: $0) } ?? Story(id: storyID, choices: [:])
            story.choices[commentID] = collapsed
            history.append(story)
            do {
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                        withIntermediateDirectories: true)
                try JSONEncoder().encode(history.suffix(200)).write(to: file, options: .atomic)
            } catch {
                // Storage is best effort. A write failure must never interrupt reading.
            }
        }
    }

    private func read() -> [Story] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        return (try? JSONDecoder().decode([Story].self, from: data)) ?? []
    }
}
