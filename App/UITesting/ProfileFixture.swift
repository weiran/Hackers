#if DEBUG
import Foundation

nonisolated func profileFixture(_ url: URL) throws -> String {
    if url.host == "hacker-news.firebaseio.com" {
        let name = url.deletingPathExtension().lastPathComponent
        return """
        {"id":"\(name)","created":1700000000,"karma":1337,"about":"Swift &amp; open source enthusiast."}
        """
    }
    let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
    guard let tags = query?.first(where: { $0.name == "tags" })?.value,
          let name = tags.components(separatedBy: ",author_").last else { throw URLError(.badURL) }
    let popular = url.lastPathComponent == "search"
    if popular || query?.first(where: { $0.name == "page" })?.value == "1" {
        return """
        {"nbPages":\(popular ? 1 : 2),"hits":[{"author":"\(name)","created_at_i":1797600000,
        "objectID":"48345840","title":"Cloudflare Turnstile requiring fingerprintable WebGL",
        "url":"https://hacktivis.me/article",
        "num_comments":366,"points":675}]}
        """
    }
    if name == "swiftlang", tags.hasPrefix("story,") {
        return """
        {"nbPages":1,"hits":[{"author":"swiftlang","created_at_i":1797724800,
        "objectID":"48400101","title":"Swift 6.2 Migration Guide","url":"https://swift.org/documentation/",
        "num_comments":42,"points":188},{"author":"swiftlang","created_at_i":1797600000,
        "objectID":"48350598","title":"Swift 6.2 Released","url":"https://swift.org","points":279,"num_comments":202}]}
        """
    }
    let fields = tags.hasPrefix("story,") ?
        #""objectID":"48350598","title":"Swift 6.2 Released","url":"https://swift.org","# +
        #""points":279,"num_comments":202"# :
        #""objectID":"48354415","story_id":48350598,"story_title":"Swift 6.2 Released","# +
        #""comment_text":"I would like Xcode fix-its to distinguish mechanical migration steps from changes.""#
    return """
    {"nbPages":\(tags.hasPrefix("story,") ? 2 : 1),"hits":[{"author":"\(name)","created_at_i":1797724800,\(fields)}]}
    """
}
#endif
