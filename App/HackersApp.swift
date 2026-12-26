//
//  HackersApp.swift
//  Hackers
//
//  Copyright © 2025 Weiran Zhang. All rights reserved.
//

import Data
import Shared
import SwiftUI

@main
struct HackersApp: App {
    @Environment(\.scenePhase) private var phase
    @State private var wasBackgrounded = false
    @State private var inbox: ReplyInbox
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

    static var isRunningUnitTests: Bool {
        #if DEBUG
        !UITestingBootstrap.isEnabled
            && ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        #else
        false
        #endif
    }

    init() {
        #if DEBUG
        UITestingBootstrap.configureIfNeeded()
        #endif
        if Self.isRunningUnitTests {
            _inbox = State(initialValue: ReplyInbox(repository: ProfileRepository { _ in "" }, cloud: nil))
        } else {
            _inbox = State(initialValue: ReplyInbox())
        }
        _navigationStore = State(initialValue: NavigationStore())
        _sessionService = State(initialValue: DependencyContainer.shared.makeSessionService())
        _toastPresenter = State(initialValue: DependencyContainer.shared.makeToastPresenter())
    }

    var body: some Scene {
        WindowGroup {
            if Self.isRunningUnitTests {
                Color.clear
            } else {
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
                        } else if new == .active && wasBackgrounded {
                            wasBackgrounded = false
                            Task { await inbox.refresh() }
                        }
                    }
                    .onReceive(NotificationCenter.default.publisher(
                        for: NSUbiquitousKeyValueStore.didChangeExternallyNotification
                    )) { _ in inbox.update() }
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
        }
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
                navigationStore.feed.showPostLinkForUITesting(post, presentation: presentation)
            } catch {
                preconditionFailure("Validated UI-test story route failed to load post \(postID): \(error)")
            }
        case let .comments(postID):
            navigationStore.feed.showPost(withId: postID)
        }
        #endif
    }
}
