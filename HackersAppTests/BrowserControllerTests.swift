import Foundation
@testable import Hackers
import Network
import Testing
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
