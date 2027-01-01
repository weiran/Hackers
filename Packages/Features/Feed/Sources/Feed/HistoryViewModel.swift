//
//  HistoryViewModel.swift
//  Feed
//

import Combine
import Domain
import Foundation
import Observation
import Shared

public struct HistoryDaySection: Identifiable, Equatable, Sendable {
    public let day: Date
    public let title: String
    public let items: [HistoryItem]

    public var id: Date { day }

    public init(day: Date, title: String, items: [HistoryItem]) {
        self.day = day
        self.title = title
        self.items = items
    }
}

@MainActor
@Observable
public final class HistoryViewModel: @unchecked Sendable {
    public private(set) var items: [HistoryItem] = []
    public private(set) var isLoading = false

    private let historyController: HistoryController
    private let bookmarksController: BookmarksController
    private var historyObservation: AnyCancellable?
    private var bookmarksObservation: AnyCancellable?
    private var loadGeneration = 0

    public init(
        historyController: HistoryController? = nil,
        bookmarksController: BookmarksController? = nil
    ) {
        self.historyController = historyController ?? DependencyContainer.shared.makeHistoryController()
        self.bookmarksController = bookmarksController ?? DependencyContainer.shared.makeBookmarksController()
        historyObservation = NotificationCenter.default.publisher(for: .historyDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    await self?.loadHistory()
                }
            }
        bookmarksObservation = NotificationCenter.default.publisher(for: .bookmarksDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] notification in
                guard let self else { return }
                if let postID = notification.userInfo?["postId"] as? Int,
                   let isBookmarked = notification.userInfo?["isBookmarked"] as? Bool {
                    self.updateBookmark(postID: postID, isBookmarked: isBookmarked)
                } else {
                    Task { @MainActor [weak self] in
                        await self?.refreshBookmarkAnnotations()
                    }
                }
            }
    }

    public func loadHistory() async {
        loadGeneration += 1
        let generation = loadGeneration
        isLoading = true
        defer {
            if generation == loadGeneration {
                isLoading = false
            }
        }

        let entries = await historyController.refreshHistory()
        let bookmarkedIDs = await bookmarksController.refreshBookmarks()
        guard generation == loadGeneration, !Task.isCancelled else { return }
        items = entries.map { entry in
            var post = entry.post
            post.isBookmarked = bookmarkedIDs.contains(post.id)
            post.isRead = true
            return HistoryItem(post: post, openedAt: entry.openedAt)
        }
    }

    public func remove(postID: Int) async {
        items.removeAll { $0.post.id == postID }
        await historyController.remove(id: postID)
        await loadHistory()
    }

    public func replacePost(_ post: Domain.Post) {
        guard let index = items.firstIndex(where: { $0.post.id == post.id }) else { return }
        var updated = post
        updated.isBookmarked = bookmarksController.isBookmarked(post.id)
        updated.isRead = true
        items[index] = HistoryItem(post: updated, openedAt: items[index].openedAt)
    }

    public func sections(
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [HistoryDaySection] {
        let today = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)

        var itemsByDay: [Date: [HistoryItem]] = [:]
        var dayOrder: [Date] = []
        for item in items {
            let day = calendar.startOfDay(for: item.openedAt)
            if itemsByDay[day] == nil {
                dayOrder.append(day)
            }
            itemsByDay[day, default: []].append(item)
        }

        return dayOrder.sorted(by: >).map { day in
            HistoryDaySection(
                day: day,
                title: title(for: day, today: today, yesterday: yesterday, now: now, calendar: calendar),
                items: itemsByDay[day] ?? []
            )
        }
    }

    private func updateBookmark(postID: Int, isBookmarked: Bool) {
        guard let index = items.firstIndex(where: { $0.post.id == postID }) else { return }
        var post = items[index].post
        post.isBookmarked = isBookmarked
        items[index] = HistoryItem(post: post, openedAt: items[index].openedAt)
    }

    private func refreshBookmarkAnnotations() async {
        let bookmarkedIDs = await bookmarksController.refreshBookmarks()
        guard !Task.isCancelled else { return }
        items = items.map { entry in
            var post = entry.post
            post.isBookmarked = bookmarkedIDs.contains(post.id)
            post.isRead = true
            return HistoryItem(post: post, openedAt: entry.openedAt)
        }
    }

    private func title(
        for day: Date,
        today: Date,
        yesterday: Date?,
        now: Date,
        calendar: Calendar
    ) -> String {
        if day == today { return "Today" }
        if let yesterday, day == yesterday { return "Yesterday" }

        let formatter = DateFormatter()
        formatter.calendar = calendar
        let template: String
        if calendar.isDate(day, equalTo: now, toGranularity: .year) {
            template = "EEEEMMMMd"
        } else {
            template = "EEEEMMMMdyyyy"
        }
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: day)
    }
}
