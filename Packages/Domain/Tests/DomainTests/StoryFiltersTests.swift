//
//  StoryFiltersTests.swift
//  DomainTests
//

@testable import Domain
import Foundation
import Testing

@Suite("StoryFilters")
struct StoryFiltersTests {
    // MARK: - Phrase Normalization & Deduplication

    @Test("Normalizes phrases by trimming and collapsing whitespace")
    func normalizesPhrases() {
        #expect(StoryFilters.normalizePhrase("  is   hiring \n ") == "is hiring")
        #expect(StoryFilters.normalizePhrase("\tAI\t") == "AI")
        #expect(StoryFilters.normalizePhrase("") == nil)
        #expect(StoryFilters.normalizePhrase("   \n\t  ") == nil)
    }

    @Test("Deduplicates phrases ignoring case, accents, and extra whitespace")
    func deduplicatesPhrases() {
        let filters = StoryFilters(phrases: ["is hiring", "IS  HIRING", "Café", "cafe", "  café  "])
        #expect(filters.phrases == ["is hiring", "Café"])

        let updated = filters.addingPhrase("IS HIRING")
        #expect(updated.phrases == ["is hiring", "Café"])

        let removed = updated.removingPhrase("CAFE")
        #expect(removed.phrases == ["is hiring"])
    }

    // MARK: - Whole-Word & Phrase Matching

    @Test("Matches whole words without matching substrings inside other words")
    func matchesWholeWordsOnly() {
        let filters = StoryFilters(phrases: ["AI"])

        #expect(filters.matches(title: "The Age of AI", url: sampleURL))
        #expect(filters.matches(title: "AI-powered compilers", url: sampleURL))
        #expect(filters.matches(title: "(AI) in production", url: sampleURL))
        #expect(filters.matches(title: "AI's next decade", url: sampleURL))
        #expect(filters.matches(title: "AI: A survey", url: sampleURL))
        #expect(filters.matches(title: "He said AI is useful", url: sampleURL))

        #expect(!filters.matches(title: "He said hello", url: sampleURL))
        #expect(!filters.matches(title: "Railroad engineering", url: sampleURL))
        #expect(!filters.matches(title: "Brain computer interfaces", url: sampleURL))
        #expect(!filters.matches(title: "Wait for details", url: sampleURL))
        #expect(!filters.matches(title: "AI2 releases open model", url: sampleURL))
        #expect(!filters.matches(title: "OpenAI launches tool", url: sampleURL))
    }

    @Test("Matches multi-word phrases with boundaries on both ends")
    func matchesMultiWordPhrases() {
        let filters = StoryFilters(phrases: ["is hiring"])

        #expect(filters.matches(title: "Fixture Labs is hiring an iOS engineer", url: sampleURL))
        #expect(filters.matches(title: "Acme (YC S24) IS HIRING!", url: sampleURL))
        #expect(filters.matches(title: "Acme  is\thiring", url: sampleURL))

        #expect(!filters.matches(title: "This hiring freeze continues", url: sampleURL))
        #expect(!filters.matches(title: "Acme is not hiring", url: sampleURL))
        #expect(!filters.matches(title: "Acme is hiringly fast", url: sampleURL))
    }

    @Test("Ignores case and accents including composed and decomposed Unicode")
    func ignoresCaseAndAccents() {
        let cafeFilter = StoryFilters(phrases: ["cafe"])
        #expect(cafeFilter.matches(title: "New Café opens in Paris", url: sampleURL))
        #expect(cafeFilter.matches(title: "New Cafe\u{0301} opens in Paris", url: sampleURL))
        #expect(cafeFilter.matches(title: "CAFÉ Culture", url: sampleURL))

        let accentedFilter = StoryFilters(phrases: ["café"])
        #expect(accentedFilter.matches(title: "Best cafe in town", url: sampleURL))

        let uberFilter = StoryFilters(phrases: ["über"])
        #expect(uberFilter.matches(title: "Uber engineering blog", url: sampleURL))
        #expect(!uberFilter.matches(title: "Suburbia redesign", url: sampleURL))
    }

    @Test("Treats punctuation and regex metacharacters literally")
    func treatsRegexMetacharactersLiterally() {
        let dotFilter = StoryFilters(phrases: ["a.b"])
        #expect(dotFilter.matches(title: "Compare a.b vs c", url: sampleURL))
        #expect(!dotFilter.matches(title: "Compare axb vs c", url: sampleURL))

        let cppFilter = StoryFilters(phrases: ["C++"])
        #expect(cppFilter.matches(title: "Modern C++ guide", url: sampleURL))
        #expect(cppFilter.matches(title: "C++20 modules", url: sampleURL))
        #expect(cppFilter.matches(title: "Objective-C++", url: sampleURL))
        #expect(!cppFilter.matches(title: "mac++", url: sampleURL))

        let bracketFilter = StoryFilters(phrases: ["[video]"])
        #expect(bracketFilter.matches(title: "Talk [video]", url: sampleURL))
        #expect(!bracketFilter.matches(title: "Talk v", url: sampleURL))
    }

    // MARK: - Domain Normalization & Boundary Matching

    @Test("Normalizes domains and pasted URLs, stripping www.")
    func normalizesDomainsAndURLs() {
        #expect(StoryFilters.normalizeDomain("example.com") == "example.com")
        #expect(StoryFilters.normalizeDomain("WWW.Example.COM") == "example.com")
        #expect(StoryFilters.normalizeDomain("https://www.example.com/path/to/post?q=1#top") == "example.com")
        #expect(StoryFilters.normalizeDomain("http://blog.example.com:8080/feed") == "blog.example.com")
        #expect(StoryFilters.normalizeDomain("www.blog.example.com/article") == "blog.example.com")
        #expect(StoryFilters.normalizeDomain("  example.com.  ") == "example.com")
        #expect(StoryFilters.normalizeDomain("//sub.example.co.uk/page") == "sub.example.co.uk")
        #expect(StoryFilters.normalizeDomain("www.com") == "www.com")
    }

    @Test("Rejects invalid domain inputs")
    func rejectsInvalidDomains() {
        #expect(StoryFilters.normalizeDomain("") == nil)
        #expect(StoryFilters.normalizeDomain("   ") == nil)
        #expect(StoryFilters.normalizeDomain("example") == nil)
        #expect(StoryFilters.normalizeDomain("not a domain") == nil)
        #expect(StoryFilters.normalizeDomain("https://") == nil)
        #expect(StoryFilters.normalizeDomain(".example.com") == nil)
        #expect(StoryFilters.normalizeDomain("example..com") == nil)
        #expect(StoryFilters.normalizeDomain("-example.com") == nil)
        #expect(StoryFilters.normalizeDomain("example-.com") == nil)
        #expect(StoryFilters.normalizeDomain("user@example.com") == nil)
        #expect(StoryFilters.normalizeDomain("mailto:user@example.com") == nil)
    }

    @Test("Matches domain and subdomains with proper boundaries")
    func matchesDomainsWithBoundaries() {
        let filters = StoryFilters(domains: ["example.com"])

        #expect(filters.matches(title: "Post", url: URL(string: "https://example.com/a")!))
        #expect(filters.matches(title: "Post", url: URL(string: "https://www.example.com/a")!))
        #expect(filters.matches(title: "Post", url: URL(string: "https://blog.example.com/a")!))
        #expect(filters.matches(title: "Post", url: URL(string: "https://a.b.example.com/a")!))
        #expect(filters.matches(title: "Post", url: URL(string: "https://EXAMPLE.COM/a")!))

        #expect(!filters.matches(title: "Post", url: URL(string: "https://notexample.com/a")!))
        #expect(!filters.matches(title: "Post", url: URL(string: "https://myexample.com/a")!))
        #expect(!filters.matches(title: "Post", url: URL(string: "https://example.com.evil.org/a")!))
        #expect(!filters.matches(title: "Post", url: URL(string: "https://example.co/a")!))
    }

    @Test("Subdomain filter does not hide parent domain")
    func subdomainFilterDoesNotHideParent() {
        let filters = StoryFilters(domains: ["blog.example.com"])

        #expect(filters.matches(title: "Post", url: URL(string: "https://blog.example.com/post")!))
        #expect(filters.matches(title: "Post", url: URL(string: "https://www.blog.example.com/post")!))
        #expect(filters.matches(title: "Post", url: URL(string: "https://eu.blog.example.com/post")!))
        #expect(!filters.matches(title: "Post", url: URL(string: "https://example.com/post")!))
        #expect(!filters.matches(title: "Post", url: URL(string: "https://other.example.com/post")!))
    }

    @Test("Extracts filterable story domain and omits Hacker News self-posts")
    func storyDomainOmitsHackerNewsItems() {
        #expect(StoryFilters.storyDomain(for: URL(string: "https://www.swift.org/blog/swift-6.2/")!) == "swift.org")
        #expect(StoryFilters.storyDomain(for: URL(string: "https://blog.example.com/post")!) == "blog.example.com")
        #expect(StoryFilters.storyDomain(for: URL(string: "https://news.ycombinator.com/item?id=12345")!) == nil)
    }

    @Test("Deduplicates domains after normalization and removes normalized match")
    func deduplicatesAndRemovesDomains() {
        let filters = StoryFilters(domains: ["https://www.Example.com/foo", "example.com", "blog.example.com"])
        #expect(filters.domains == ["example.com", "blog.example.com"])

        let removed = filters.removingDomain("WWW.EXAMPLE.COM")
        #expect(removed.domains == ["blog.example.com"])
    }

    @Test("Empty filters never match any story")
    func emptyFiltersMatchNothing() {
        let post = Post(
            id: 1,
            url: sampleURL,
            title: "Fixture Labs is hiring an iOS engineer",
            age: "1h",
            commentsCount: 0,
            by: "tester",
            score: 10,
            postType: .news,
            upvoted: false
        )
        #expect(!StoryFilters.empty.matches(post))
    }

    @Test("Codable round-trip preserves order and sanitizes values")
    func codableRoundTrip() throws {
        let original = StoryFilters(phrases: ["is hiring", "crypto"], domains: ["example.com"])
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(StoryFilters.self, from: data)
        #expect(decoded == original)
    }

    private let sampleURL = URL(string: "https://swift.org/blog")!
}
