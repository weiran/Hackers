//
//  ReaderMode.swift
//  Hackers
//
//  Article extraction uses Defuddle 0.19.13 (MIT License, https://github.com/kepano/defuddle).
//

import UIKit
import WebKit

/// The readable part of a page, extracted from its live DOM.
struct ReaderArticle: Decodable, Equatable {
    let title: String
    let text: Int
    let html: String
    let byline: String?
    let language: String?
    let direction: String?

    /// Shorter results are nearly always a paywall notice, robot check, or error page.
    static let minimumTextLength = 900
    var isWorthReading: Bool { text >= Self.minimumTextLength }
}

@MainActor
enum ReaderExtractor {
    /// Pages cannot inspect or modify anything in this content world.
    static let world = WKContentWorld.world(name: "Reader")
    static let readyMessage = "readerReady"

    static var readyScript: WKUserScript {
        WKUserScript(
            source: "webkit.messageHandlers.\(readyMessage).postMessage(null)",
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true,
            in: world
        )
    }

    private static let library = resource("defuddle", "js") + "\n;" + resource("reader", "js") + "\n;0"

    private static let readabilityCheckScript = """
        const blocks = 'p, pre, li, blockquote, dd, div:has(> br), td:has(> br), font:has(> br)';
        const outside = 'nav, footer, aside, form, dialog, [role=dialog], [aria-modal=true], [aria-hidden=true]';
        // Chinese, Japanese, and Korean convey roughly twice as much per character.
        const size = text =>
          text.length + (text.match(/[\\u3040-\\u30ff\\u3400-\\u9fff\\uac00-\\ud7af]/g) || []).length;
        let total = 0;
        for (const block of document.querySelectorAll(blocks)) {
          if (block.closest(outside)) continue;
          let text = size(block.textContent.trim()), links = 0;
          for (const inner of block.querySelectorAll(blocks)) {
            if (inner.parentElement.closest(blocks) === block) text -= size(inner.textContent);
          }
          if (text < 50) continue;
          for (const link of block.querySelectorAll('a')) links += size(link.textContent);
          if (links > text / 2) continue;
          if ((total += text) >= minimum) return true;
        }
        return false;
        """

    private static let cspHeader =
        "default-src 'none'; img-src * data: blob:; media-src *; style-src 'unsafe-inline'"

    /// Fast heuristic (~1 ms) deciding whether to offer Reader before running full extraction on tap.
    static func looksReadable(_ webView: WKWebView) async -> Bool {
        let result = try? await webView.callAsyncJavaScript(
            readabilityCheckScript,
            arguments: ["minimum": ReaderArticle.minimumTextLength],
            in: nil,
            contentWorld: world
        )
        return result as? Bool == true
    }

    static func article(in webView: WKWebView) async -> ReaderArticle? {
        do {
            let loaded = try await webView.callAsyncJavaScript(
                "return typeof readArticle === 'function'",
                arguments: [:],
                in: nil,
                contentWorld: world
            ) as? Bool
            if loaded != true {
                _ = try await webView.evaluateJavaScript(library, in: nil, contentWorld: world)
            }
            let json = try await webView.callAsyncJavaScript(
                "return JSON.stringify(readArticle())",
                arguments: [:],
                in: nil,
                contentWorld: world
            ) as? String
            guard let json else { return nil }
            return try JSONDecoder().decode(ReaderArticle.self, from: Data(json.utf8))
        } catch {
            return nil
        }
    }

    static func document(for article: ReaderArticle, url: URL, textScale: CGFloat) -> String {
        let host = url.host()?.replacingOccurrences(of: "www.", with: "") ?? ""
        let bylineHTML = article.byline.map { "<p class=\"byline\">\(escaped($0))</p>" } ?? ""
        let direction = article.direction == "rtl" ? "rtl" : "ltr"
        let fontSize = 17 * textScale
        return """
        <!doctype html>
        <html lang="\(escaped(article.language ?? ""))" dir="\(direction)">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="\(cspHeader)">
        <title>\(escaped(article.title))</title>
        <style>\(resource("reader", "css"))
        :root { --size: \(fontSize)px; }</style>
        </head>
        <body>
        <header>
        <p class="site">\(escaped(host))</p>
        <h1 class="title">\(escaped(article.title))</h1>
        \(bylineHTML)
        </header>
        <article>\(article.html)</article>
        </body>
        </html>
        """
    }

    private static func escaped(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func resource(_ name: String, _ type: String) -> String {
        guard let url = Bundle.main.url(forResource: name, withExtension: type),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            assertionFailure("Missing \(name).\(type)")
            return ""
        }
        return text
    }
}

/// Stacks Reader over the page it came from, so the page keeps its scroll position, form state,
/// and navigation history underneath.
final class BrowserPageView: UIView {
    let page: WKWebView
    private(set) var reader: WKWebView?
    var front: WKWebView { reader ?? page }

    init(page: WKWebView) {
        self.page = page
        super.init(frame: .zero)
        fill(with: page)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(_ reader: WKWebView) {
        self.reader?.removeFromSuperview()
        self.reader = reader
        reader.alpha = 0
        fill(with: reader)
        // Hidden, not removed: a covered page would still answer VoiceOver and compete for
        // the status-bar tap that scrolls to the top.
        UIView.animate(withDuration: 0.25) {
            reader.alpha = 1
        } completion: { [weak self] _ in
            guard let self, self.reader === reader else { return }
            self.page.isHidden = true
        }
    }

    func hideReader() {
        guard let reader else { return }
        self.reader = nil
        page.isHidden = false
        UIView.animate(withDuration: 0.25) {
            reader.alpha = 0
        } completion: { _ in
            reader.removeFromSuperview()
        }
    }

    private func fill(with view: UIView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: topAnchor),
            view.bottomAnchor.constraint(equalTo: bottomAnchor),
            view.leadingAnchor.constraint(equalTo: leadingAnchor),
            view.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
    }
}

/// Keeps Reader on the extracted article: links elsewhere open in the page underneath.
final class ReaderNavigationDelegate: NSObject, WKNavigationDelegate {
    let onReady: @MainActor () -> Void
    let onOpen: @MainActor (URLRequest) -> Void

    init(onReady: @escaping @MainActor () -> Void, onOpen: @escaping @MainActor (URLRequest) -> Void) {
        self.onReady = onReady
        self.onOpen = onOpen
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        onReady()
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard action.navigationType == .linkActivated, let url = action.request.url else {
            return action.navigationType == .other ? .allow : .cancel
        }
        if let current = webView.url, url.fragment != nil, url.withoutFragment == current.withoutFragment {
            return .allow
        }
        onOpen(action.request)
        return .cancel
    }
}

private extension URL {
    var withoutFragment: String {
        absoluteString.components(separatedBy: "#")[0]
    }
}

/// `WKUserContentController` retains its script message handlers, so this keeps `BrowserController` weak.
final class ReaderReadyHandler: NSObject, WKScriptMessageHandler {
    var onReady: (@MainActor () -> Void)?

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        onReady?()
    }
}
