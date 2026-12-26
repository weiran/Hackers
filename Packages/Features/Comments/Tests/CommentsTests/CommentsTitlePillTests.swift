//
//  CommentsTitlePillTests.swift
//  CommentsTests
//
//  Copyright © 2025 Weiran Zhang. All rights reserved.
//

import Comments
import DesignSystem
import Domain
import Foundation
import SwiftUI
import Testing

/// Measures what the pill draws, so the tests hold however its layout is built.
@Suite("Comments title pill")
@MainActor
struct CommentsTitlePillTests {
    /// The space between the navigation bar's buttons on an iPhone 18 Pro.
    private static let barWidth: CGFloat = 258

    private nonisolated static let titles = [
        "Freenet 1.0", // One line
        "End of the Road for Oracle VirtualBox", // Two short lines
        "Challenging projects every programmer should try (2019)", // Second line is longer
        "Ask HN: Does Anthropic use opted-out Claude traces to build RL environments?" // Truncated
    ]

    @Test("Padding stays balanced however the title wraps", arguments: titles, [true, false])
    func balancedPadding(title: String, showsThumbnail: Bool) throws {
        let pill = try draw(title, showsThumbnail: showsThumbnail)
        // SwiftUI counts the space at a line break, so the right gap can be a few points wider.
        #expect((-0.5 ... 5).contains(pill.rightGap - pill.leftGap))
    }

    @Test("Long titles use both lines at every text size", arguments: TextSize.allCases)
    func usesBothLines(textSize: TextSize) throws {
        let pill = try draw(
            "Challenging projects every programmer should try (2019)",
            showsThumbnail: false,
            textSize: textSize
        )
        #expect(pill.bands == 2)
    }

    /// Dragging the browser sheet swaps the bar's pill for one laid out at its measured width.
    @Test("The dragged pill matches the pill in the bar", arguments: titles, TextSize.allCases)
    func matchesAtItsOwnWidth(title: String, textSize: TextSize) throws {
        let barPill = try draw(title, textSize: textSize)
        let draggedPill = try draw(title, textSize: textSize, maximumWidth: barPill.width)
        #expect(draggedPill == barPill)
    }

    private struct Drawing: Equatable {
        let width: CGFloat
        let leftGap: CGFloat
        let rightGap: CGFloat
        /// Runs of rows with something drawn in them: the lines of text when there is no thumbnail.
        let bands: Int
    }

    private func draw(
        _ title: String,
        showsThumbnail: Bool = true,
        textSize: TextSize = .medium,
        maximumWidth: CGFloat? = nil
    ) throws -> Drawing {
        let post = Post(
            id: 1,
            // Text posts use a built-in icon, so nothing is downloaded.
            url: try #require(URL(string: "https://news.ycombinator.com/item?id=1")),
            title: title,
            age: "1 hour ago",
            commentsCount: 1,
            by: "author",
            score: 1,
            postType: .news,
            upvoted: false
        )
        let renderer = ImageRenderer(
            content: CommentsHeaderTitlePillContent(
                post: post,
                showThumbnails: showsThumbnail,
                maximumWidth: maximumWidth
            )
            .textScaling(for: textSize)
        )
        renderer.proposedSize = ProposedViewSize(width: Self.barWidth, height: 44)
        renderer.scale = 3

        let image = try #require(renderer.cgImage)
        let (width, height) = (image.width, image.height)
        var alpha = [UInt8](repeating: 0, count: width * height)
        let context = try #require(CGContext(
            data: &alpha,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        func isDrawn(_ x: Int, _ y: Int) -> Bool { alpha[y * width + x] > 5 }
        let columns = (0 ..< width).filter { x in (0 ..< height).contains { isDrawn(x, $0) } }
        let rows = (0 ..< height).filter { y in (0 ..< width).contains { isDrawn($0, y) } }
        return Drawing(
            width: CGFloat(width) / renderer.scale,
            leftGap: CGFloat(try #require(columns.first)) / renderer.scale,
            rightGap: CGFloat(width - 1 - (try #require(columns.last))) / renderer.scale,
            bands: 1 + zip(rows, rows.dropFirst()).count { $1 > $0 + 1 }
        )
    }
}
