//
//  ThumbnailView.swift
//  DesignSystem
//
//  Copyright © 2025 Weiran Zhang. All rights reserved.
//

import CoreGraphics
import Foundation
import ImageIO
import Shared
import SwiftUI

public struct ThumbnailView: View {
    private static let imageCache = NSCache<NSURL, CGImage>()
    private static let defaultPlaceholderIconSize: CGFloat = 22
    private static let minimumPlaceholderIconSize: CGFloat = 6
    private static let placeholderIconScale: CGFloat = 0.55
    let url: URL?
    let isEnabled: Bool
    let showsPlaceholder: Bool
    let thumbnailSize: CGSize?

    @State private var image: Image?
    @State private var loadCompleted = false

#if DEBUG
    @AppStorage("devThumbnailProvider") private var thumbnailProviderRawValue = "weiranzhang"
    private enum ThumbnailProvider: String {
        case weiranzhang
        case google
        case duckduckgo
    }

    private var thumbnailProvider: ThumbnailProvider {
        ThumbnailProvider(rawValue: thumbnailProviderRawValue) ?? .weiranzhang
    }
#endif

    public init(
        url: URL?,
        isEnabled: Bool = true,
        showsPlaceholder: Bool = true,
        thumbnailSize: CGSize? = nil
    ) {
        self.url = url
        self.isEnabled = isEnabled
        self.showsPlaceholder = showsPlaceholder
        self.thumbnailSize = thumbnailSize
    }

    public var body: some View {
        if let url, HackerNewsConstants.isItemURL(url) {
            if isEnabled || showsPlaceholder {
                placeholderImage("text.document")
                    .frame(width: thumbnailSize?.width, height: thumbnailSize?.height)
                    .accessibilityHidden(true)
            }
        } else if isEnabled, let url, let thumbnailURL = thumbnailURL(for: url) {
            Group {
                if let image {
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: thumbnailSize?.width, height: thumbnailSize?.height)
                } else if showsPlaceholder {
                    placeholderImage("safari")
                        .frame(width: thumbnailSize?.width, height: thumbnailSize?.height)
                } else if !loadCompleted {
                    Color.clear
                        .frame(width: thumbnailSize?.width, height: thumbnailSize?.height)
                } else {
                    EmptyView()
                }
            }
            .task(id: thumbnailURL) {
                await loadThumbnail(from: thumbnailURL)
            }
            .accessibilityHidden(true)
        } else if showsPlaceholder {
            placeholderImage("safari")
                .frame(width: thumbnailSize?.width, height: thumbnailSize?.height)
                .accessibilityHidden(true)
        }
    }

    private func placeholderImage(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(placeholderIconFont)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.secondary.opacity(0.1))
    }

    private var placeholderIconFont: Font {
        guard let thumbnailSize else { return .title2 }

        let iconSize = min(
            Self.defaultPlaceholderIconSize,
            max(
                Self.minimumPlaceholderIconSize,
                min(thumbnailSize.width, thumbnailSize.height) * Self.placeholderIconScale
            )
        )
        return .system(size: iconSize)
    }

    private func thumbnailURL(for url: URL) -> URL? {
#if DEBUG
        switch thumbnailProvider {
        case .weiranzhang:
            return weiranzhangThumbnailURL(for: url)
        case .google:
            return googleFaviconURL(for: url)
        case .duckduckgo:
            return duckDuckGoFaviconURL(for: url)
        }
#else
        return weiranzhangThumbnailURL(for: url)
#endif
    }

#if DEBUG
    private func googleFaviconURL(for url: URL) -> URL? {
        guard let host = url.host else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "www.google.com"
        components.path = "/s2/favicons"
        components.queryItems = [
            URLQueryItem(name: "domain", value: host),
            URLQueryItem(name: "sz", value: "128")
        ]
        return components.url
    }
#endif

    private func weiranzhangThumbnailURL(for url: URL) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "hackers-thumbnails.weiranzhang.com"
        components.path = "/api/FetchThumbnail"
        components.queryItems = [URLQueryItem(name: "url", value: url.absoluteString)]
        return components.url
    }

#if DEBUG
    private func duckDuckGoFaviconURL(for url: URL) -> URL? {
        guard let host = url.host else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "icons.duckduckgo.com"
        components.path = "/ip3/\(host).ico"
        return components.url
    }
#endif

    private func loadThumbnail(from thumbnailURL: URL) async {
        let cacheKey = thumbnailURL as NSURL
        if let cachedImage = Self.imageCache.object(forKey: cacheKey) {
            let swiftUIImage = Image(decorative: cachedImage, scale: 1, orientation: .up)
            await MainActor.run {
                image = swiftUIImage
                loadCompleted = true
            }
            return
        }

        await MainActor.run {
            image = nil
            loadCompleted = false
        }

        var request = URLRequest(url: thumbnailURL)
        request.cachePolicy = .returnCacheDataElseLoad

        do {
            let (data, response) = try await URLSession.shared.data(for: request)

            // Google responds with 404 when it serves its own fallback icon; treat that as missing.
            guard let httpResponse = response as? HTTPURLResponse,
                  httpResponse.statusCode == 200,
                  let cgImage = cgImage(from: data) else {
                await MainActor.run {
                    image = nil
                    loadCompleted = true
                }
                return
            }
            Self.imageCache.setObject(cgImage, forKey: cacheKey)
            let swiftUIImage = Image(decorative: cgImage, scale: 1, orientation: .up)

            await MainActor.run {
                image = swiftUIImage
                loadCompleted = true
            }
        } catch {
            await MainActor.run {
                image = nil
                loadCompleted = true
            }
        }
    }

    private func cgImage(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}
