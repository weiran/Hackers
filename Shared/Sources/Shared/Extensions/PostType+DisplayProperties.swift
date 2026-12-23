//
//  PostType+DisplayProperties.swift
//  Shared
//
//  Provides display metadata for Hacker News post categories.
//

import Domain

public extension PostType {
    var displayName: String { title }

    var iconName: String {
        switch self {
        case .news: "flame"
        case .ask: "bubble.left.and.bubble.right"
        case .show: "eye"
        case .jobs: "briefcase"
        case .newest: "clock"
        case .best: "star"
        case .active: "bolt"
        case .pool: "water.waves"
        case .bookmarks: "bookmark"
        }
    }
}
