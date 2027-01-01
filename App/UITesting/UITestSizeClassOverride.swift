#if DEBUG
import Foundation
import Shared
import UIKit

/// Simulates the horizontal size-class change of folding or unfolding an iPhone Duo when a
/// UI test posts a `UITestSizeClassNotification`. Neither XCUITest nor `simctl` can fold the
/// simulator, so the window's root controller supplies the trait to the split view.
@MainActor
final class UITestSizeClassOverride {
    static let shared = UITestSizeClassOverride()

    private var isListening = false

    func startListeningIfNeeded() {
        guard UITestingBootstrap.isEnabled, !isListening else { return }
        isListening = true
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        for name in [UITestSizeClassNotification.regular, UITestSizeClassNotification.compact] {
            CFNotificationCenterAddObserver(
                center,
                nil,
                { _, _, name, _, _ in
                    let isRegular = name?.rawValue as String? == UITestSizeClassNotification.regular
                    Task { @MainActor in
                        UITestSizeClassOverride.shared.apply(isRegular ? .regular : .compact)
                    }
                },
                name as CFString,
                nil,
                .deliverImmediately
            )
        }
    }

    private func apply(_ sizeClass: UIUserInterfaceSizeClass) {
        // UIKit must propagate the trait to SwiftUI in a single transition.
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                window.rootViewController?.traitOverrides.horizontalSizeClass = sizeClass
            }
        }
    }
}
#endif
