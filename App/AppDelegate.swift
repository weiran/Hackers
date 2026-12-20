//
//  AppDelegate.swift
//  Hackers
//
//  Copyright © 2025 Weiran Zhang. All rights reserved.
//

import Data
import Shared
import UIKit
import UserNotifications

class AppDelegate: NSObject, UIApplicationDelegate, ObservableObject, UNUserNotificationCenterDelegate {
    @Published var replyRoute: ReplyRoute?

    nonisolated func userNotificationCenter(
        _: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        let info = response.notification.request.content.userInfo
        guard let account = info["account"] as? String, let story = info["story"] as? Int,
              let reply = info["reply"] as? Int else { return }
        await MainActor.run { replyRoute = ReplyRoute(account: account, story: story, reply: reply) }
    }

    func application(
        _: UIApplication,
        didFinishLaunchingWithOptions _: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        // Configure a modest shared URL cache to limit on-disk growth from image/HTTP caching
        // This affects system components like AsyncImage that use URLSession.shared
        let memoryCapacity = 64 * 1024 * 1024 // 64 MB
        let diskCapacity = 128 * 1024 * 1024 // 128 MB
        URLCache.shared = URLCache(memoryCapacity: memoryCapacity, diskCapacity: diskCapacity)

        // process args for testing
        #if DEBUG
        let runtimePolicy = UITestingBootstrap.runtimePolicy
        #else
        let runtimePolicy = AppRuntimePolicy.standard
        #endif
        let disableReviewPrompts = ProcessInfo.processInfo.arguments.contains("disableReviewPrompts")
            || !runtimePolicy.allowsReviewPrompts
        ReviewPromptController.disablePrompts = disableReviewPrompts
        if ProcessInfo.processInfo.arguments.contains("skipAnimations") {
            UIView.setAnimationsEnabled(false)
        }

        // setup review prompt
        if !disableReviewPrompts {
            ReviewPromptController.incrementLaunchCounter()
            ReviewPromptController.requestReview()
        }

        // init default settings
        UserDefaults.standard.registerDefaults()

        return true
    }
}
