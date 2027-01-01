import Foundation
@testable import Hackers
import Network
import Testing
import UIKit
import WebKit

@Suite("BrowserController Tests")
@MainActor
struct BrowserControllerTests {
    private func waitUntil(
        timeout: Duration = .seconds(5),
        condition: @MainActor () -> Bool
    ) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while !condition() {
            if ContinuousClock.now >= deadline || Task.isCancelled {
                return false
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return true
    }

    @Test("A deferred browser update cannot reclaim pop gestures after dismantling")
    func deferredBackSwipeInstallationAfterDismantle() throws {
        let probe = NavigationBackSwipe.ProbeViewController()
        let navigation = UINavigationController(rootViewController: probe)
        navigation.loadViewIfNeeded()
        let edge = try #require(navigation.interactivePopGestureRecognizer)
        let content = try #require(navigation.interactiveContentPopGestureRecognizer)
        let edgeDelegate = edge.delegate
        let contentDelegate = content.delegate
        let coordinator = NavigationBackSwipe.Coordinator(isEnabled: true, worksWithHiddenBar: true)
        coordinator.installIfPossible(from: probe)
        #expect(edge.delegate === coordinator)
        #expect(content.delegate === coordinator)

        NavigationBackSwipe.dismantleUIViewController(probe, coordinator: coordinator)
        // SwiftUI can still retain both objects when the queued main-actor update runs.
        coordinator.installIfPossible(from: probe)
        #expect(edge.delegate === edgeDelegate)
        #expect(content.delegate === contentDelegate)
    }

    @Test("Loads HTML content, updates title, and invokes reload override")
    func loadsHTMLAndSupportsReloadOverride() async throws {
        let controller = BrowserController()
        let baseURL = try #require(URL(string: "https://example.com/article"))
        controller.loadHTMLString(
            "<!doctype html><html><head><title>Fixture Title</title></head><body><h1>Hello</h1></body></html>",
            baseURL: baseURL
        )

        #expect(await waitUntil { controller.currentTitle == "Fixture Title" && !controller.isLoading })

        var customReloadCount = 0
        controller.setReloadOverride { customReloadCount += 1 }
        controller.reload()
        #expect(customReloadCount == 1)
    }

    @Test("The comments navigation bar cannot shift the article underneath the sheet")
    func commentsToolbarDoesNotChangeArticleInset() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let host = UIViewController()
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }

        let controller = BrowserController()
        let scroll = controller.webView.scrollView
        let originalAdjustment = scroll.contentInsetAdjustmentBehavior
        controller.applyBottomChromeInset(80, viewport: .behindComments)
        host.view.addSubview(controller.pageView)
        controller.pageView.frame = host.view.bounds
        window.layoutIfNeeded()
        let top = window.safeAreaInsets.top
        #expect(await waitUntil { scroll.adjustedContentInset.top == top })

        host.additionalSafeAreaInsets.top = 54
        window.layoutIfNeeded()
        #expect(controller.webView.safeAreaInsets.top == top + 54)
        #expect(scroll.adjustedContentInset.top == top)
        #expect(scroll.adjustedContentInset.bottom == 80)

        // A cached page that moves to a wide layout must follow the native bar again.
        controller.applyBottomChromeInset(0, viewport: .native)
        window.layoutIfNeeded()
        #expect(scroll.contentInsetAdjustmentBehavior == originalAdjustment)
        #expect(scroll.contentInset == .zero)
        #expect(scroll.adjustedContentInset.top == top + 54)
    }

    @Test("Media playback suspension completes before loading HTML and toggles cleanly")
    func mediaPlaybackSuspensionSequencesLoads() async throws {
        let controller = BrowserController(mediaPlaybackSuspended: true)
        let baseURL = try #require(URL(string: "https://example.com/media"))
        controller.loadHTMLString(
            "<!doctype html><html><head><title>Media Page</title></head><body><video id='v'></video></body></html>",
            baseURL: baseURL
        )

        #expect(await waitUntil { controller.currentTitle == "Media Page" && !controller.isLoading })
        let pausedWhileSuspended = try await controller.webView.evaluateJavaScript("document.getElementById('v').paused") as? Bool
        #expect(pausedWhileSuspended == true)

        controller.setMediaPlaybackSuspended(false)
        controller.loadHTMLString(
            "<!doctype html><html><head><title>Resumed Page</title></head><body><p>Ready</p></body></html>",
            baseURL: baseURL
        )
        #expect(await waitUntil { controller.currentTitle == "Resumed Page" && !controller.isLoading })
    }

    @Test("History navigation updates canGoBack and canGoForward")
    func historyNavigationTracksBackAndForward() async throws {
        let server = try LoopbackServer()
        defer { server.stop() }
        let port = try await server.start(timeout: 5)

        let controller = BrowserController()
        let firstURL = try #require(URL(string: "http://127.0.0.1:\(port)/first"))
        let secondURL = try #require(URL(string: "http://127.0.0.1:\(port)/second"))

        controller.load(firstURL)
        #expect(await waitUntil { controller.currentTitle == "First" && !controller.isLoading })
        #expect(!controller.canGoBack)

        controller.load(secondURL)
        #expect(await waitUntil { controller.currentTitle == "Second" && !controller.isLoading && controller.canGoBack })

        controller.goBack()
        #expect(await waitUntil { controller.currentTitle == "First" && controller.canGoForward && !controller.canGoBack })

        controller.goForward()
        #expect(await waitUntil { controller.currentTitle == "Second" && controller.canGoBack && !controller.canGoForward })
    }

    @Test("Reader document escapes HTML metadata, enforces CSP, and applies direction and text scale")
    func readerDocumentEscapingAndFormatting() throws {
        let article = ReaderArticle(
            title: #"Swift <6> & "Safety""#,
            text: 1200,
            html: "<p>Body text</p>",
            byline: #"Alice & "Bob" <team>"#,
            language: "ar",
            direction: "rtl"
        )
        let url = try #require(URL(string: "https://www.example.com/posts/1"))
        let html = ReaderExtractor.document(for: article, url: url, textScale: 1.25)

        #expect(html.contains(#"lang="ar" dir="rtl""#))
        #expect(html.contains("Content-Security-Policy"))
        #expect(html.contains("default-src 'none'"))
        #expect(html.contains("--size: 21.25px;"))
        #expect(html.contains("<p class=\"site\">example.com</p>"))
        #expect(html.contains(#"<h1 class="title">Swift &lt;6&gt; &amp; &quot;Safety&quot;</h1>"#))
        #expect(html.contains(#"<p class="byline">Alice &amp; &quot;Bob&quot; &lt;team&gt;</p>"#))

        let fallbackDirectionArticle = ReaderArticle(
            title: "Plain",
            text: 1000,
            html: "<p>Hello</p>",
            byline: nil,
            language: nil,
            direction: "unexpected"
        )
        let fallbackHTML = ReaderExtractor.document(for: fallbackDirectionArticle, url: url, textScale: 1.0)
        #expect(fallbackHTML.contains(#"dir="ltr""#))
        #expect(!fallbackHTML.contains("class=\"byline\""))
    }

    @Test("Reader qualifies readable articles, rejects short stubs, updates text scale live, and restores on hide")
    func readerQualificationShowScaleAndHide() async throws {
        let controller = BrowserController()
        let baseURL = try #require(URL(string: "https://example.com/article"))
        let paragraph = String(repeating: "Swift concurrency makes asynchronous networking easier to reason about. ", count: 6)
        let articleHTML = """
        <!doctype html>
        <html lang="en">
        <head>
          <title>Deep Dive Article — Example</title>
          <meta name="author" content="Ghost Publisher">
        </head>
        <body>
          <article>
            <h1>Deep Dive Article</h1>
            <p>\(paragraph)</p>
            <p>\(paragraph)</p>
            <p>\(paragraph)</p>
            <section hidden="until-found"><p>Hidden expandable section content preserved in reader.</p></section>
            <iframe src="https://www.youtube.com/embed/abc123"></iframe>
          </article>
        </body>
        </html>
        """

        controller.loadHTMLString(articleHTML, baseURL: baseURL)
        #expect(await waitUntil { controller.isReaderAvailable })

        // Verify extraction details: duplicate title stripped, hidden="until-found" kept,
        // iframe converted to a link, invisible meta author dropped, live DOM untouched.
        let extracted = try #require(await ReaderExtractor.article(in: controller.webView))
        #expect(extracted.isWorthReading)
        #expect(extracted.title == "Deep Dive Article")
        #expect(extracted.byline == nil)
        #expect(extracted.html.contains("Hidden expandable section content preserved in reader."))
        #expect(extracted.html.contains("Open on youtube.com"))
        #expect(!extracted.html.contains("<iframe"))
        let stillHiddenInPage = try await controller.webView.evaluateJavaScript(
            "document.querySelector('section')?.getAttribute('hidden')"
        ) as? String
        #expect(stillHiddenInPage == "until-found")

        await controller.showReader()
        #expect(controller.isShowingReader)
        #expect(await waitUntil { controller.pageView.reader != nil })

        // Live text-scale change updates CSS custom property without leaving Reader.
        controller.readerTextScale = 1.2
        let updatedSize = try await controller.pageView.reader?.evaluateJavaScript(
            "document.documentElement.style.getPropertyValue('--size')"
        ) as? String
        #expect(updatedSize == "20.4px")
        #expect(controller.isShowingReader)

        controller.hideReader()
        #expect(!controller.isShowingReader)
        #expect(controller.pageView.reader == nil)

        // Short page does not qualify and showReader withdraws availability instead of showing a stub.
        let shortHTML = "<!doctype html><html><head><title>Stub</title></head><body><p>Sign in to continue.</p></body></html>"
        controller.loadHTMLString(shortHTML, baseURL: baseURL)
        #expect(await waitUntil { controller.currentTitle == "Stub" && !controller.isLoading })
        #expect(await ReaderExtractor.looksReadable(controller.webView) == false)
        await controller.showReader()
        #expect(!controller.isShowingReader)
        #expect(!controller.isReaderAvailable)
    }

    @Test("Reader suspends page media playback and hides when navigating to another page")
    func readerSuspendsMediaAndHidesOnCommit() async throws {
        let controller = BrowserController()
        let baseURL = try #require(URL(string: "https://example.com/media-article"))
        let paragraph = String(repeating: "Long form engineering writeup about browser internals and web views. ", count: 6)
        let html = """
        <!doctype html><html><head><title>Media Article</title></head><body>
        <article>
          <h1>Media Article</h1>
          <video id="v"></video>
          <p>\(paragraph)</p><p>\(paragraph)</p><p>\(paragraph)</p>
        </article>
        </body></html>
        """

        controller.loadHTMLString(html, baseURL: baseURL)
        #expect(await waitUntil { controller.isReaderAvailable })

        await controller.showReader()
        #expect(await waitUntil { controller.pageView.reader != nil })
        let paused = try await controller.webView.evaluateJavaScript("document.getElementById('v').paused") as? Bool
        #expect(paused == true)

        controller.pageDidCommit()
        #expect(!controller.isShowingReader)
        #expect(!controller.isReaderAvailable)
        #expect(controller.pageView.reader == nil)
    }
}

private final class LoopbackServer: @unchecked Sendable {
    enum ServerError: Error { case timedOut, cancelled }

    private let listener: NWListener
    private let queue = DispatchQueue(label: "HackersAppTests.LoopbackServer")
    private var continuation: CheckedContinuation<UInt16, Error>?

    init() throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
    }

    func start(timeout seconds: TimeInterval) async throws -> UInt16 {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                self.continuation = continuation
                self.listener.stateUpdateHandler = { [weak self] state in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        if let port = self.listener.port?.rawValue {
                            self.finish(.success(port))
                        }
                    case let .failed(error):
                        self.finish(.failure(error))
                    case .cancelled:
                        self.finish(.failure(ServerError.cancelled))
                    default:
                        break
                    }
                }
                self.listener.newConnectionHandler = { [weak self] connection in
                    guard let self else { return }
                    connection.start(queue: self.queue)
                    self.readRequest(connection, buffer: Data())
                }
                self.listener.start(queue: self.queue)
                self.queue.asyncAfter(deadline: .now() + seconds) { [weak self] in
                    guard let self, self.continuation != nil else { return }
                    self.listener.cancel()
                    self.finish(.failure(ServerError.timedOut))
                }
            }
        }
    }

    func stop() {
        queue.async {
            self.listener.cancel()
            self.finish(.failure(ServerError.cancelled))
        }
    }

    private func finish(_ result: Result<UInt16, Error>) {
        guard let continuation else { return }
        self.continuation = nil
        listener.stateUpdateHandler = nil
        continuation.resume(with: result)
    }

    private func readRequest(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if error != nil {
                connection.cancel()
                return
            }
            var next = buffer
            if let data { next.append(data) }
            let headerEnd = Data("\r\n\r\n".utf8)
            if next.range(of: headerEnd) == nil && !isComplete && next.count < 16_384 {
                self.readRequest(connection, buffer: next)
                return
            }
            let request = String(data: next, encoding: .utf8) ?? ""
            let isSecond = request.hasPrefix("GET /second ")
            let title = isSecond ? "Second" : "First"
            let html = "<!doctype html><html><head><title>\(title)</title></head><body><h1>\(title)</h1></body></html>"
            let response = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(html.utf8.count)\r\nConnection: close\r\n\r\n\(html)"
            connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in
                connection.cancel()
            })
        }
    }
}
