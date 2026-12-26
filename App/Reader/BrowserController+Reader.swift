//
//  BrowserController+Reader.swift
//  Hackers
//

import Shared
import UIKit
import WebKit

extension BrowserController {
    /// Pre-warms a single blank Reader web process once a page qualifies so opening feels instant.
    private static var spareReader: ChromeAwareWebView?
    private static var memoryWarningObserver: NSObjectProtocol?

    /// Runs the lightweight readability check so the button only appears on article-like pages.
    func checkForReader(after delay: Duration = .zero) {
        readerCheck?.cancel()
        readerCheck = Task { [weak self] in
            if delay > .zero {
                try? await Task.sleep(for: delay)
            }
            guard !Task.isCancelled, let self else { return }
            let looksReadable = await ReaderExtractor.looksReadable(self.webView)
            guard !Task.isCancelled else { return }
            self.isReaderAvailable = looksReadable
            if looksReadable {
                self.prepareReader()
            }
        }
    }

    func pageDidCommit() {
        readerCheck?.cancel()
        isReaderAvailable = false
        hideReader()
    }

    func toggleReader() {
        if isShowingReader {
            hideReader()
        } else {
            Task { await showReader() }
        }
    }

    func showReader() async {
        // Extract from the live DOM at tap time so dynamically revealed text is included.
        guard !isShowingReader, let url = webView.url,
              let article = await ReaderExtractor.article(in: webView), article.isWorthReading,
              webView.url == url, !isShowingReader else {
            // The cheap check was wrong; withdraw the button rather than show a stub.
            isReaderAvailable = false
            return
        }
        let reader = Self.spareReader ?? Self.makeReader()
        Self.spareReader = nil
        reader.frame = webView.bounds
        reader.scrollView.topEdgeEffect.isHidden = true
        reader.accessibilityIdentifier = AccessibilityIdentifier.Browser.reader
        for edge in [UIRectEdge.left, .right] {
            let swipe = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(swipeThroughHistory))
            swipe.edges = edge
            swipe.isEnabled = edge == .left ? canGoBack : canGoForward
            reader.scrollView.panGestureRecognizer.require(toFail: swipe)
            reader.addGestureRecognizer(swipe)
        }
        reader.onLayout = { [weak self] in self?.updateChromeInsets() }
        let delegate = ReaderNavigationDelegate { [weak self, weak reader] in
            guard let self, let reader, self.isShowingReader, self.pendingReader === reader else { return }
            self.pendingReader = nil
            self.pageView.show(reader)
            self.hasConfiguredObscuredInsets = false
            self.updateChromeInsets()
            self.updatePageBackgroundColor()
            self.applyMediaPlaybackSuspensionIfNeeded()
        } onOpen: { [weak self] request in
            self?.webView.load(request)
        }
        readerNavigationDelegate = delegate
        reader.navigationDelegate = delegate
        isShowingReader = true
        pendingReader = reader
        readerBackgroundObservation = reader.observe(\.underPageBackgroundColor) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.updatePageBackgroundColor() }
        }
        let html = ReaderExtractor.document(for: article, url: url, textScale: readerTextScale)
        reader.loadHTMLString(html, baseURL: url)
    }

    func hideReader() {
        guard isShowingReader else { return }
        isShowingReader = false
        pendingReader = nil
        readerBackgroundObservation = nil
        pageView.hideReader()
        hasConfiguredObscuredInsets = false
        updateChromeInsets()
        updatePageBackgroundColor()
        applyMediaPlaybackSuspensionIfNeeded()
    }

    private func prepareReader() {
        guard Self.spareReader == nil else { return }
        if Self.memoryWarningObserver == nil {
            Self.memoryWarningObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.didReceiveMemoryWarningNotification,
                object: nil,
                queue: .main
            ) { _ in
                Task { @MainActor in
                    Self.spareReader = nil
                }
            }
        }
        let reader = Self.makeReader()
        reader.loadHTMLString("", baseURL: nil)
        Self.spareReader = reader
    }

    private static func makeReader() -> ChromeAwareWebView {
        let configuration = WKWebViewConfiguration()
        configuration.applicationNameForUserAgent = safariApplicationNameForUserAgent
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        return ChromeAwareWebView(frame: .zero, configuration: configuration)
    }

    /// Reader has no history of its own, so its edge swipes navigate the page underneath.
    @objc private func swipeThroughHistory(_ swipe: UIScreenEdgePanGestureRecognizer) {
        guard swipe.state == .ended, let view = swipe.view else { return }
        let distance = abs(swipe.translation(in: view).x)
        let speed = abs(swipe.velocity(in: view).x)
        guard distance > view.bounds.width / 3 || speed > 500 else { return }
        if swipe.edges == .left {
            goBack()
        } else {
            goForward()
        }
    }
}
