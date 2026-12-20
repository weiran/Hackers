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
