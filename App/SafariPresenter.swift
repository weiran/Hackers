import SafariServices
import SwiftUI

/// Presents Safari over the detail column in a wide window, so the feed stays beside the
/// article, and full screen in a narrow one.
///
/// Apple requires `SFSafariViewController` to be presented modally and never embedded as a
/// child, so this view stays empty and only gives Safari somewhere to be presented from.
struct SafariPresenter: UIViewControllerRepresentable {
    let url: URL?
    let isBesideFeed: Bool
    let onClose: @MainActor () -> Void

    func makeUIViewController(context: Context) -> SafariPresenterViewController {
        SafariPresenterViewController()
    }

    func updateUIViewController(_ viewController: SafariPresenterViewController, context: Context) {
        viewController.onClose = onClose
        viewController.show(url, isBesideFeed: isBesideFeed)
    }
}

final class SafariPresenterViewController: UIViewController, @MainActor SFSafariViewControllerDelegate {
    var onClose: @MainActor () -> Void = {}
    private var url: URL?
    private var isBesideFeed = false
    private var safari: SFSafariViewController?
    /// Safari's own transition, which adds swiping from the edge to close.
    private var compactStyle: UIModalPresentationStyle = .automatic
    private var fullScreenTransition: (any UIViewControllerTransitioningDelegate)?

    override func viewDidLoad() {
        super.viewDidLoad()
        definesPresentationContext = true
    }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        if safari?.presentingViewController == nil { presentArticle(animated: false) }
    }

    func show(_ url: URL?, isBesideFeed: Bool) {
        let isMoving = isBesideFeed != self.isBesideFeed
        self.isBesideFeed = isBesideFeed
        let isNewArticle = url != self.url
        guard isNewArticle || (isMoving && safari != nil) else { return }

        let presenter = safari?.presentingViewController
        if isNewArticle {
            self.url = url
            viewIfLoaded?.accessibilityElements = nil
            fullScreenTransition = nil
            safari = url.map(makeSafari)
        }

        // Reuse the open page across folds. UIKit still considers it presented until
        // dismissal completes, even without animation.
        if let presenter {
            presenter.dismiss(animated: url == nil) { [weak self] in
                self?.presentArticle(animated: false)
            }
        } else if let coordinator = presentedViewController?.transitionCoordinator {
            coordinator.animate(alongsideTransition: nil) { [weak self] _ in
                self?.presentArticle(animated: false)
            }
        } else {
            presentArticle(animated: isNewArticle)
        }
    }

    private func makeSafari(url: URL) -> SFSafariViewController {
        let safari = SFSafariViewController(url: url)
        safari.dismissButtonStyle = .close
        safari.delegate = self
        compactStyle = safari.modalPresentationStyle
        fullScreenTransition = safari.transitioningDelegate
        // Full-screen Safari takes this view off screen, so SwiftUI can't report that the
        // window has widened. Closing it brings the view back to present Safari again.
        safari.registerForTraitChanges([UITraitHorizontalSizeClass.self]) { (safari: SFSafariViewController, _) in
            guard safari.modalPresentationStyle != .overCurrentContext,
                  safari.traitCollection.horizontalSizeClass == .regular else { return }
            safari.presentingViewController?.dismiss(animated: false)
        }
        return safari
    }

    private func presentArticle(animated: Bool) {
        guard let safari, viewIfLoaded?.window != nil,
              presentedViewController == nil, safari.presentingViewController == nil else { return }
        if isBesideFeed {
            safari.modalPresentationStyle = .overCurrentContext
            // UIKit doesn't resize a view presented this way when the window changes.
            safari.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            // The remote controls are siblings of the presentation context's empty view.
            if let article = safari.viewIfLoaded { view.accessibilityElements = [article] }
        } else if safari.modalPresentationStyle == .overCurrentContext {
            view.accessibilityElements = nil
            safari.modalPresentationStyle = compactStyle
            safari.transitioningDelegate = fullScreenTransition
        }
        present(safari, animated: animated)
    }

    func safariViewControllerDidFinish(_ controller: SFSafariViewController) {
        guard controller === safari else { return }
        onClose()
    }
}
