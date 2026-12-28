//
//  HistoryUseCase.swift
//  Domain
//

import Foundation

public struct HistoryItem: Sendable, Identifiable, Hashable {
    public let post: Post
    public let openedAt: Date

    public var id: Int { post.id }

    public init(post: Post, openedAt: Date) {
        self.post = post
        self.openedAt = openedAt
    }
}

public protocol HistoryUseCase: Sendable {
    func historyItems() async -> [HistoryItem]
    func recordVisit(post: Post) async
    func removeHistory(id: Int) async
    func clearHistory() async
}
