//
//  NotificationName+AppEvents.swift
//  Shared
//
//  Defines app-specific notification names.
//

import Foundation

public extension Notification.Name {
    static let refreshRequired = NSNotification.Name(rawValue: "RefreshRequiredNotification")
    static let userDidLogout = NSNotification.Name(rawValue: "UserDidLogoutNotification")
    static let bookmarksDidChange = NSNotification.Name(rawValue: "BookmarksDidChangeNotification")
    static let readStatusDidChange = NSNotification.Name(rawValue: "ReadStatusDidChangeNotification")
    static let storyFiltersDidChange = NSNotification.Name(rawValue: "StoryFiltersDidChangeNotification")
    static let historyDidChange = NSNotification.Name(rawValue: "HistoryDidChangeNotification")
}
