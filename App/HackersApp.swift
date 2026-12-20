//
//  HackersApp.swift
//  Hackers
//
//  Copyright © 2025 Weiran Zhang. All rights reserved.
//

import Shared
import SwiftUI

@main
struct HackersApp: App {
    @Environment(\.scenePhase) private var phase
    @State private var wasBackgrounded = false
    @State private var inbox = ReplyInbox()
    @State private var navigationStore: NavigationStore
    @State private var sessionService: SessionService
    @State private var toastPresenter: ToastPresenter
    @State private var handledInitialUITestingRoute = false

    // Keep AppDelegate for legacy services and setup
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    private var runtimePolicy: AppRuntimePolicy {
        #if DEBUG
        if UITestingBootstrap.isEnabled {
            return UITestingBootstrap.runtimePolicy
        }
        let commentingEnabled = !ProcessInfo.processInfo.arguments.contains("disableCommenting")
        return AppRuntimePolicy.standard.withCommenting(commentingEnabled)
        #else
        .standard
        #endif
    }

    init() {
        #if DEBUG
        UITestingBootstrap.configureIfNeeded()
        #endif
        _navigationStore = State(initialValue: NavigationStore())
        _sessionService = State(initialValue: DependencyContainer.shared.makeSessionService())
        _toastPresenter = State(initialValue: DependencyContainer.shared.makeToastPresenter())
    }

    var body: some Scene {
        WindowGroup {
            MainContentView(navigationStore: navigationStore)
                .modifier(WidgetSync())
                .environment(sessionService)
                .environment(inbox)
                .task(id: sessionService.username) {
                    guard let name = await sessionService.restoredUsername(), !Task.isCancelled else {
                        if !Task.isCancelled { inbox.select(nil) }
                        return
                    }
                    inbox.select(name)
                    if phase != .background { await inbox.refresh() }
                }
                .onChange(of: phase) { _, new in
                    if new == .background {
                        wasBackgrounded = true
                        scheduleRefresh()
                    } else if new == .active && wasBackgrounded {
                        wasBackgrounded = false
                        Task { await inbox.refresh() }
                    }
                }
                .onReceive(NotificationCenter.default.publisher(
                    for: NSUbiquitousKeyValueStore.didChangeExternallyNotification
                )) { _ in inbox.update() }
                .onReceive(appDelegate.$replyRoute) { route in
                    guard let route else { return }
                    Task {
                        let name = await sessionService.restoredUsername()
                        guard appDelegate.replyRoute == route else { return }
                        appDelegate.replyRoute = nil
                        guard name == route.account else { return }
                        inbox.select(name)
                        inbox.markRead(route.reply)
                        navigationStore.showReply(route)
                    }
                }
                .environment(toastPresenter)
                .environment(\.appRuntimePolicy, runtimePolicy)
                .onAppear {
                    setupAppearance()
                    #if DEBUG
                    UITestSizeClassOverride.shared.startListeningIfNeeded()
                    #endif
                    handleInitialUITestingRouteIfNeeded()
                }
                .onOpenURL { url in
                    handleOpenURL(url)
                }
        }
        .backgroundTask(.appRefresh(ReplyAlerts.taskID)) {
            await backgroundRefresh()
        }
    }

    private func scheduleRefresh() {
        #if DEBUG
        if UITestingBootstrap.isEnabled { return }
        #endif
        ReplyAlerts.schedule(for: sessionService.username)
    }

    private func backgroundRefresh() async {
        guard let name = await sessionService.restoredUsername() else { return }
        scheduleRefresh()
        inbox.select(name)
        await inbox.refresh()
    }

    private func setupAppearance() {
        // Apply app-wide appearance settings
        if let appTintColor = UIColor(named: "appTintColor") {
            UIView.appearance().tintColor = appTintColor
        }
    }

    private func handleOpenURL(_ url: URL) {
        navigationStore.handleOpenURL(url)
    }

    private func handleInitialUITestingRouteIfNeeded() {
        #if DEBUG
        guard !handledInitialUITestingRoute,
              let route = UITestingBootstrap.configuration?.route,
              let fixtures = UITestingBootstrap.fixtures else { return }
        handledInitialUITestingRoute = true

        switch route {
        case .feed:
            break
        case let .story(postID, presentation):
            do {
                let post = try fixtures.feedPost(id: postID)
                navigationStore.showPostLinkForUITesting(post, presentation: presentation)
            } catch {
                preconditionFailure("Validated UI-test story route failed to load post \(postID): \(error)")
            }
        case let .comments(postID):
            navigationStore.showPost(withId: postID)
        }
        #endif
    }
}
