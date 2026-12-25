//
//  CommentHTMLParser+Blocks.swift
//  Domain
//
//  Split block/paragraph/link processing from CommentHTMLParser to reduce file length
//

import Foundation

extension CommentHTMLParser {
    private static let linkDetector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    /// HN leaves URLs in submission bodies as plain text. Detect them after decoding
    /// entities so the ranges refer to the displayed characters, not the HTML.
    public static func parseSubmissionText(_ html: String) -> AttributedString {
        var result = parseHTMLText(html)
        guard let linkDetector else { return result }
        let text = String(result.characters)
        for match in linkDetector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let url = match.url, let scheme = url.scheme?.lowercased(),
                  scheme == "https" || scheme == "http",
                  let range = Range(match.range, in: result),
                  result[range].runs.allSatisfy({
                      $0.link == nil && $0.inlinePresentationIntent?.contains(.code) != true
                  }) else { continue }
            result[range].link = url
        }
        return result
    }

    /// Processes HTML content to extract paragraphs and links with proper formatting
    static func processHTMLContent(_ html: String) -> AttributedString {
        let workingHTML = html
        let codeBlockRange = NSRange(location: 0, length: workingHTML.utf16.count)
        let codeBlockMatches = codeBlockRegex.matches(in: workingHTML, range: codeBlockRange)
        if !codeBlockMatches.isEmpty { return processCodeBlocks(workingHTML) }

        let paragraphMatches = paragraphRegex.matches(
            in: workingHTML,
            range: NSRange(location: 0, length: workingHTML.utf16.count),
        )
        if !paragraphMatches.isEmpty {
            return processParagraphsWithSpacing(workingHTML, paragraphMatches: paragraphMatches)
        } else {
            let result = processLinksInText(workingHTML)
            if String(result.characters).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return AttributedString("")
            }
            return result
        }
    }

    /// Processes code blocks (pre/code tags) and returns an AttributedString with the code blocks already formatted
    static func processCodeBlocks(_ html: String) -> AttributedString {
        var result = AttributedString()
        let nsString = html as NSString
        let range = NSRange(location: 0, length: html.utf16.count)

        let codeBlockMatches = codeBlockRegex.matches(in: html, range: range)
        guard !codeBlockMatches.isEmpty else { return processLinksInText(html) }

        var lastEnd = 0
        for match in codeBlockMatches {
            if match.range.location > lastEnd {
                let beforeRange = NSRange(location: lastEnd, length: match.range.location - lastEnd)
                let beforeText = nsString.substring(with: beforeRange)
                let processedText = processLinksInText(beforeText)
                if !String(processedText.characters).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    result += processedText
                }
            }

            let codeContentRange = match.range(at: 1)
            if codeContentRange.location != NSNotFound {
                let codeContent = nsString.substring(with: codeContentRange)
                let decodedCode = decodeHTMLEntities(codeContent)

                var codeAttributedString = AttributedString(decodedCode)
                let fullRange = codeAttributedString.startIndex ..< codeAttributedString.endIndex
                codeAttributedString[fullRange].inlinePresentationIntent = .code

                if !result.characters.isEmpty { result += createParagraphSpacing() }
                result += codeAttributedString
                result += AttributedString("\n")
            }

            lastEnd = NSMaxRange(match.range)
        }

        if lastEnd < nsString.length {
            let remainingText = nsString.substring(from: lastEnd)
            let processedText = processLinksInText(remainingText)
            result += processedText
        }

        return result
    }

    /// Processes content with paragraph tags, creating proper spacing between paragraphs
    static func processParagraphsWithSpacing(
        _ html: String,
        paragraphMatches: [NSTextCheckingResult],
    ) -> AttributedString {
        var result = AttributedString()
        let nsString = html as NSString
        var lastEnd = 0

        for match in paragraphMatches {
            if match.range.location > lastEnd {
                let beforeRange = NSRange(location: lastEnd, length: match.range.location - lastEnd)
                let beforeText = nsString.substring(with: beforeRange)
                let beforeAttributedText = trimDisplayWhitespace(processLinksInText(beforeText))
                if !beforeAttributedText.characters.isEmpty {
                    if !result.characters.isEmpty { result += createParagraphSpacing() }
                    result += beforeAttributedText
                }
            }

            let paragraphContentRange = match.range(at: 1)
            if paragraphContentRange.location != NSNotFound {
                let paragraphContent = nsString.substring(with: paragraphContentRange)
                let processedParagraph = processLinksInText(paragraphContent)
                if !result.characters.isEmpty { result += createParagraphSpacing() }
                result += processedParagraph
            }

            lastEnd = NSMaxRange(match.range)
        }

        if lastEnd < nsString.length {
            let remainingText = nsString.substring(from: lastEnd)
            let trimmed = trimDisplayWhitespace(processLinksInText(remainingText))
            if !trimmed.characters.isEmpty {
                if !result.characters.isEmpty { result += createParagraphSpacing() }
                result += trimmed
            }
        }

        return result
    }

    /// Creates double newline for paragraph spacing
    static func createParagraphSpacing() -> AttributedString {
        AttributedString("\n\n")
    }

    /// Processes links and formatting within a block of text
    static func processLinksInText(_ text: String) -> AttributedString {
        var result = AttributedString()
        let range = NSRange(location: 0, length: text.utf16.count)
        let matches = linkRegex.matches(in: text, range: range)
        guard !matches.isEmpty else { return processFormattingTags(text) }

        var lastEnd = 0
        let nsString = text as NSString
        for match in matches {
            if match.range.location > lastEnd {
                let beforeRange = NSRange(location: lastEnd, length: match.range.location - lastEnd)
                let beforeText = nsString.substring(with: beforeRange)
                let formattedBeforeText = processFormattingTags(beforeText)
                result += formattedBeforeText
            }

            if let linkComponent = extractLinkComponentWithFormatting(from: match, in: nsString) {
                result += linkComponent
            }
            lastEnd = NSMaxRange(match.range)
        }

        if lastEnd < nsString.length {
            let remainingText = nsString.substring(from: lastEnd)
            let formattedRemainingText = processFormattingTags(remainingText)
            result += formattedRemainingText
        }

        return result
    }

    /// Extracts and creates an attributed link component
    static func extractLinkComponent(from match: NSTextCheckingResult, in nsString: NSString) -> AttributedString? {
        guard match.numberOfRanges >= 4 else { return nil }
        let urlRange = match.range(at: 2)
        let textRange = match.range(at: 3)
        guard urlRange.location != NSNotFound, textRange.location != NSNotFound else { return nil }

        // Extract the raw attribute first, then decode entities in its value.
        let urlString = decodeHTMLEntities(nsString.substring(with: urlRange))
        let linkText = nsString.substring(with: textRange)
        let cleanLinkText = cleanDisplayText(linkText, preservingWhitespace: false)
        guard !cleanLinkText.isEmpty else { return nil }

        var linkAttributedString = AttributedString(cleanLinkText)
        var resolvedURL = URL(string: urlString)
        if resolvedURL?.scheme == nil, let base = URL(string: "https://news.ycombinator.com") {
            resolvedURL = URL(string: urlString, relativeTo: base)?.absoluteURL
        }
        if let url = resolvedURL {
            linkAttributedString.link = url
        }
        // Underline styling is applied in the presentation layer to keep the
        // Domain package free of SwiftUI. AttributedString's .underlineStyle
        // resolves to SwiftUI's Text.LineStyle, which would otherwise pull
        // SwiftUI symbols into the Domain module.
        return linkAttributedString
    }

    /// Extracts and creates an attributed link component with formatting support
    static func extractLinkComponentWithFormatting(
        from match: NSTextCheckingResult,
        in nsString: NSString,
    ) -> AttributedString? {
        guard match.numberOfRanges >= 4 else { return nil }

        let urlRange = match.range(at: 2)
        let textRange = match.range(at: 3)
        guard urlRange.location != NSNotFound, textRange.location != NSNotFound else { return nil }

        // Extract the raw attribute first, then decode entities in its value.
        let urlString = decodeHTMLEntities(nsString.substring(with: urlRange))
        let linkText = nsString.substring(with: textRange)
        guard !linkText.isEmpty else { return nil }

        var linkAttributedString = processFormattingTags(linkText)
        var resolvedURL = URL(string: urlString)
        if resolvedURL?.scheme == nil, let base = URL(string: "https://news.ycombinator.com") {
            resolvedURL = URL(string: urlString, relativeTo: base)?.absoluteURL
        }
        if let url = resolvedURL {
            let fullRange = linkAttributedString.startIndex ..< linkAttributedString.endIndex
            linkAttributedString[fullRange].link = url
        }
        // Underline styling is applied in the presentation layer; see
        // extractLinkComponent for why Domain avoids .underlineStyle.
        return linkAttributedString
    }
}
