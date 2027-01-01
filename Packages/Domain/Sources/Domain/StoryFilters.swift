//
//  StoryFilters.swift
//  Domain
//
//  Value model, normalization, and matching rules for hiding stories by phrase or domain.
//

import Foundation

public struct StoryFilters: Codable, Equatable, Hashable, Sendable {
    public var phrases: [String]
    public var domains: [String]

    public static let empty = StoryFilters()

    public init(phrases: [String] = [], domains: [String] = []) {
        self.phrases = Self.sanitizedPhrases(phrases)
        self.domains = Self.sanitizedDomains(domains)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawPhrases = try container.decode([String].self, forKey: .phrases)
        let rawDomains = try container.decode([String].self, forKey: .domains)
        self.init(phrases: rawPhrases, domains: rawDomains)
    }

    public var isEmpty: Bool {
        phrases.isEmpty && domains.isEmpty
    }

    public var count: Int {
        phrases.count + domains.count
    }

    public func addingPhrase(_ rawPhrase: String) -> StoryFilters {
        guard let normalized = Self.normalizePhrase(rawPhrase) else { return self }
        let key = Self.foldForMatching(normalized)
        guard !phrases.contains(where: { Self.foldForMatching($0) == key }) else { return self }
        var copy = self
        copy.phrases.append(normalized)
        return copy
    }

    public func removingPhrase(_ rawPhrase: String) -> StoryFilters {
        guard let normalized = Self.normalizePhrase(rawPhrase) else { return self }
        let key = Self.foldForMatching(normalized)
        var copy = self
        copy.phrases.removeAll { Self.foldForMatching($0) == key }
        return copy
    }

    public func addingDomain(_ rawDomain: String) -> StoryFilters {
        guard let normalized = Self.normalizeDomain(rawDomain) else { return self }
        guard !domains.contains(normalized) else { return self }
        var copy = self
        copy.domains.append(normalized)
        return copy
    }

    public func removingDomain(_ rawDomain: String) -> StoryFilters {
        guard let normalized = Self.normalizeDomain(rawDomain) else { return self }
        var copy = self
        copy.domains.removeAll { $0 == normalized }
        return copy
    }

    public func matches(_ post: Post) -> Bool {
        matches(title: post.title, url: post.url)
    }

    public func matches(title: String, url: URL) -> Bool {
        guard !isEmpty else { return false }

        if !domains.isEmpty, let postDomain = Self.storyDomain(for: url) {
            if domains.contains(where: { Self.domainMatches(filter: $0, host: postDomain) }) {
                return true
            }
        }

        if !phrases.isEmpty {
            let foldedTitle = Self.foldForMatching(title)
            let hasPhraseMatch = phrases.contains {
                Self.phraseMatches(foldedPhrase: Self.foldForMatching($0), in: foldedTitle)
            }
            if hasPhraseMatch {
                return true
            }
        }

        return false
    }
}

public extension StoryFilters {
    static func normalizePhrase(_ raw: String) -> String? {
        let collapsed = collapseWhitespace(raw)
        return collapsed.isEmpty ? nil : collapsed
    }

    static func normalizeDomain(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace) else { return nil }

        let components: URLComponents?
        if trimmed.contains("://") {
            guard let parsed = URLComponents(string: trimmed),
                  let scheme = parsed.scheme?.lowercased(),
                  scheme == "http" || scheme == "https"
            else { return nil }
            components = parsed
        } else if trimmed.hasPrefix("//") {
            components = URLComponents(string: "https:" + trimmed)
        } else {
            components = URLComponents(string: "https://" + trimmed)
        }

        guard let components,
              components.user == nil,
              components.password == nil,
              var host = components.host?.lowercased(),
              !host.isEmpty
        else { return nil }

        if host.hasSuffix(".") {
            host.removeLast()
        }

        if host.hasPrefix("www.") {
            let stripped = String(host.dropFirst(4))
            if stripped.contains(".") {
                host = stripped
            }
        }

        guard isValidDomain(host) else { return nil }
        return host
    }

    /// Returns the normalized external domain for a story URL, or `nil` for Hacker News self-posts.
    static func storyDomain(for url: URL) -> String? {
        if let host = url.host?.lowercased(),
           host == "news.ycombinator.com",
           url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) == "item" {
            return nil
        }
        guard let host = url.host else { return nil }
        return normalizeDomain(host)
    }
}

public protocol StoryFiltersUseCase: Sendable {
    func filters() async -> StoryFilters
    @discardableResult
    func addPhrase(_ phrase: String) async throws -> StoryFilters
    @discardableResult
    func removePhrase(_ phrase: String) async throws -> StoryFilters
    @discardableResult
    func addDomain(_ domain: String) async throws -> StoryFilters
    @discardableResult
    func removeDomain(_ domain: String) async throws -> StoryFilters
}

private extension StoryFilters {
    static func sanitizedPhrases(_ rawPhrases: [String]) -> [String] {
        var result: [String] = []
        var seen: Set<String> = []
        for raw in rawPhrases {
            guard let normalized = normalizePhrase(raw) else { continue }
            let key = foldForMatching(normalized)
            if seen.insert(key).inserted {
                result.append(normalized)
            }
        }
        return result
    }

    static func sanitizedDomains(_ rawDomains: [String]) -> [String] {
        var result: [String] = []
        var seen: Set<String> = []
        for raw in rawDomains {
            guard let normalized = normalizeDomain(raw) else { continue }
            if seen.insert(normalized).inserted {
                result.append(normalized)
            }
        }
        return result
    }

    static func collapseWhitespace(_ string: String) -> String {
        string
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    static func foldForMatching(_ string: String) -> String {
        collapseWhitespace(
            string.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        )
    }

    static func isWordCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber
    }

    static func phraseMatches(foldedPhrase: String, in foldedTitle: String) -> Bool {
        guard !foldedPhrase.isEmpty, !foldedTitle.isEmpty,
              let firstChar = foldedPhrase.first,
              let lastChar = foldedPhrase.last
        else { return false }

        let checkLeadingBoundary = isWordCharacter(firstChar)
        let checkTrailingBoundary = isWordCharacter(lastChar)
        var searchStart = foldedTitle.startIndex

        while searchStart < foldedTitle.endIndex,
              let range = foldedTitle.range(of: foldedPhrase, range: searchStart ..< foldedTitle.endIndex) {
            let leadingOK: Bool
            if checkLeadingBoundary, range.lowerBound > foldedTitle.startIndex {
                let before = foldedTitle[foldedTitle.index(before: range.lowerBound)]
                leadingOK = !isWordCharacter(before)
            } else {
                leadingOK = true
            }

            let trailingOK: Bool
            if checkTrailingBoundary, range.upperBound < foldedTitle.endIndex {
                let after = foldedTitle[range.upperBound]
                trailingOK = !isWordCharacter(after)
            } else {
                trailingOK = true
            }

            if leadingOK && trailingOK {
                return true
            }

            searchStart = foldedTitle.index(after: range.lowerBound)
        }

        return false
    }

    static func domainMatches(filter: String, host: String) -> Bool {
        host == filter || host.hasSuffix(".\(filter)")
    }

    static func isValidDomain(_ host: String) -> Bool {
        guard !host.isEmpty, host.count <= 253 else { return false }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2 else { return false }
        for label in labels {
            guard !label.isEmpty, label.count <= 63 else { return false }
            guard !label.hasPrefix("-"), !label.hasSuffix("-") else { return false }
            guard label.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }) else { return false }
        }
        return true
    }
}
