//
//  LinkOpener.swift
//  Shared
//
//  Copyright © 2025 Weiran Zhang. All rights reserved.
//

import Domain
import SafariServices
import SwiftUI

@MainActor
public enum LinkOpener {
    private static var settingsProvider: () -> any SettingsUseCase = {
        DependencyContainer.shared.getSettingsUseCase()
    }

    private static var systemOpener: (URL) -> Void = { url in
        UIApplication.shared.open(url)
    }

    private static var presenterProvider: () -> UIViewController? = {
        findPresenter()
    }

    private static var safariPresenter: (UIViewController, SFSafariViewController) -> Void = { presenter, safariVC in
        presenter.present(safariVC, animated: true)
    }

    private static var safariControllerFactory:
        (URL, SFSafariViewController.Configuration) -> SFSafariViewController = { url, configuration in
        SFSafariViewController(url: url, configuration: configuration)
    }

    private static weak var activeSafariController: SFSafariViewController?

    private static var presentedSafariProvider: () -> SFSafariViewController? = {
        findPresentedSafari()
    }

    private static var safariDismisser: (SFSafariViewController) async -> Void = { safariVC in
        await dismissSafariController(safariVC)
    }

    public static func supportsSafariReader(in mode: LinkBrowserMode) -> Bool {
        mode == .inAppBrowser && !DeviceLayout.isRunningOnMac
    }

    public static func dismissInAppBrowser() async {
        guard let safariVC = presentedSafariProvider() else { return }
        await safariDismisser(safariVC)
    }

    public static func openURL(_ url: URL, with _: Post? = nil) {
        // Determine user preference for opening links via injected settings use case
        let settings = settingsProvider()
        let preferSystemBrowser = settings.linkBrowserMode == .systemBrowser || DeviceLayout.isRunningOnMac

        // For http/https, either open in-app (SFSafariViewController) or system browser based on preference
        if isWebURL(url) {
            if preferSystemBrowser {
                systemOpener(url)
            } else if let presenter = presenterProvider() {
                let config = SFSafariViewController.Configuration()
                config.entersReaderIfAvailable =
                    supportsSafariReader(in: settings.linkBrowserMode) && settings.safariReaderMode

                let safariVC = safariControllerFactory(url, config)
                activeSafariController = safariVC
                safariPresenter(presenter, safariVC)
            } else {
                // Fallback if we cannot present in-app browser
                systemOpener(url)
            }
        } else {
            // Non-web URLs always use system handling
            systemOpener(url)
        }
    }

    public static func openInSystemBrowser(_ url: URL) {
        systemOpener(url)
    }

    private static func isWebURL(_ url: URL) -> Bool {
        // Web URLs are HTTP/HTTPS
        url.scheme == "http" || url.scheme == "https"
    }

    // Find the top-most view controller to present from
    private static func findPresenter() -> UIViewController? {
        let keyWindow = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: { $0.isKeyWindow })
        let root = keyWindow?.rootViewController

        func top(from base: UIViewController?) -> UIViewController? {
            if let nav = base as? UINavigationController {
                return top(from: nav.visibleViewController)
            }
            if let tab = base as? UITabBarController, let selected = tab.selectedViewController {
                return top(from: selected)
            }
            if let presented = base?.presentedViewController, !presented.isBeingDismissed {
                return top(from: presented)
            }
            return base
        }

        return top(from: root)
    }

    private static func findPresentedSafari() -> SFSafariViewController? {
        if let active = activeSafariController, active.presentingViewController != nil {
            return active
        }
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        let ordered = windows.filter(\.isKeyWindow) + windows.filter { !$0.isKeyWindow }
        for window in ordered {
            if let safari = findSafari(from: window.rootViewController) {
                return safari
            }
        }
        return nil
    }

    private static func findSafari(from base: UIViewController?) -> SFSafariViewController? {
        guard let base else { return nil }
        if let safari = base as? SFSafariViewController {
            return safari
        }
        if let presented = base.presentedViewController,
           let safari = findSafari(from: presented) {
            return safari
        }
        if let nav = base as? UINavigationController,
           let safari = findSafari(from: nav.visibleViewController) {
            return safari
        }
        if let tab = base as? UITabBarController,
           let safari = findSafari(from: tab.selectedViewController) {
            return safari
        }
        for child in base.children {
            if let safari = findSafari(from: child) {
                return safari
            }
        }
        return nil
    }

    private static func dismissSafariController(_ safariVC: SFSafariViewController) async {
        if safariVC.isBeingDismissed {
            if let coordinator = safariVC.transitionCoordinator {
                await withCheckedContinuation { continuation in
                    coordinator.animate(alongsideTransition: nil) { _ in
                        continuation.resume()
                    }
                }
            }
            return
        }
        guard let presenter = safariVC.presentingViewController else { return }
        await withCheckedContinuation { continuation in
            presenter.dismiss(animated: false) {
                continuation.resume()
            }
        }
        if activeSafariController === safariVC {
            activeSafariController = nil
        }
    }

    // MARK: - Test Hooks

    static func setEnvironmentForTesting(
        settings: (() -> any SettingsUseCase)? = nil,
        openURL: ((URL) -> Void)? = nil,
        presenter: (() -> UIViewController?)? = nil,
        presentSafari: ((UIViewController, SFSafariViewController) -> Void)? = nil,
        safariControllerFactory: ((URL, SFSafariViewController.Configuration) -> SFSafariViewController)? = nil,
        presentedSafari: (() -> SFSafariViewController?)? = nil,
        dismissSafari: ((SFSafariViewController) async -> Void)? = nil
    ) {
        if let settings { settingsProvider = settings }
        if let openURL { systemOpener = openURL }
        if let presenter { presenterProvider = presenter }
        if let presentSafari { safariPresenter = presentSafari }
        if let safariControllerFactory { self.safariControllerFactory = safariControllerFactory }
        if let presentedSafari { presentedSafariProvider = presentedSafari }
        if let dismissSafari { safariDismisser = dismissSafari }
    }

    static func resetEnvironment() {
        settingsProvider = { DependencyContainer.shared.getSettingsUseCase() }
        systemOpener = { url in UIApplication.shared.open(url) }
        presenterProvider = { findPresenter() }
        safariPresenter = { presenter, safariVC in presenter.present(safariVC, animated: true) }
        safariControllerFactory = { url, configuration in
            SFSafariViewController(url: url, configuration: configuration)
        }
        presentedSafariProvider = { findPresentedSafari() }
        safariDismisser = { safariVC in await dismissSafariController(safariVC) }
        activeSafariController = nil
    }
}
