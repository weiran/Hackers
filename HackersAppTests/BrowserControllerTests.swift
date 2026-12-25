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
            "<!doctype html><html><head><title>Media Page</title></head><body><p>Ready</p></body></html>",
            baseURL: baseURL
        )

        #expect(await waitUntil { controller.currentTitle == "Media Page" && !controller.isLoading })
        controller.setMediaPlaybackSuspended(false)
        controller.setMediaPlaybackSuspended(true)
        #expect(controller.currentTitle == "Media Page")
    }

    @Test("History navigation updates canGoBack and canGoForward")
    func historyNavigationTracksBackAndForward() async throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        let port: UInt16 = try await withCheckedThrowingContinuation { continuation in
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if let p = listener.port?.rawValue {
                        listener.stateUpdateHandler = nil
                        continuation.resume(returning: p)
                    }
                case let .failed(error):
                    listener.stateUpdateHandler = nil
                    continuation.resume(throwing: error)
                default:
                    break
                }
            }
            listener.newConnectionHandler = { connection in
                connection.start(queue: .global())
                connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, _, _ in
                    let request = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                    let isSecond = request.hasPrefix("GET /second ")
                    let title = isSecond ? "Second" : "First"
                    let html = "<!doctype html><html><head><title>\(title)</title></head><body><h1>\(title)</h1></body></html>"
                    let response = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(html.utf8.count)\r\nConnection: close\r\n\r\n\(html)"
                    connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in
                        connection.cancel()
                    })
                }
            }
            listener.start(queue: .global())
        }
        defer { listener.cancel() }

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
