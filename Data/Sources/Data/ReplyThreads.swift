import Foundation
import SwiftSoup

public struct InboxReply: Codable, Identifiable, Sendable {
    public let id: Int
    public let storyID: Int
    public let title: String
    public let author: String
    public let date: Date
    public let text: String
    public let parentID: Int
    public var original: String?
}

struct OwnComment: Codable, Sendable {
    let id: Int
    let storyID: Int
    let title: String
    let snippet: String
}

struct ReplyThreads {
    var comments = [OwnComment]()
    var replies = [InboxReply]()
    var next: Int?

    init(html: String, username: String) throws {
        let document = try SwiftSoup.parse(html)
        let rows = try document.select("tr.athing.comtr")
        guard !rows.isEmpty() || (try? document.select("#hnmain").first()) != nil else {
            throw URLError(.cannotParseResponse)
        }
        // HN omits parent links on nested rows. Keep a slot for every depth,
        // including deleted comments so grandchildren never inherit a parent.
        var parents = [Int: OwnComment]()
        var storyID: Int?
        var title = ""
        let format = Date.ISO8601FormatStyle(includingFractionalSeconds: false)
        for row in rows {
            try Task.checkCancellation()
            guard let depth = try row.select("td.ind").first().flatMap({ try Int($0.attr("indent")) }),
                  depth >= 0 else {
                parents.removeAll()
                continue
            }
            parents = parents.filter { $0.key < depth }
            if depth == 0 {
                let story = try row.select(".onstory a").first()
                storyID = try story.flatMap { try Int($0.attr("href").dropFirst("item?id=".count)) }
                title = try story?.attr("title") ?? ""
                if title.isEmpty { title = try story?.text() ?? "Discussion" }
            }
            guard let storyID, let id = try Int(row.attr("id")),
                  let author = try row.select(".comhead a[href^=user?id=]").first()?.text(),
                  !author.isEmpty, author != "[deleted]",
                  let content = try row.select(".commtext").first()?.text(), !content.isEmpty,
                  content != "[deleted]", content != "[dead]" else { continue }
            if author == username {
                let own = OwnComment(id: id, storyID: storyID, title: title, snippet: String(content.prefix(240)))
                parents[depth] = own
                comments.append(own)
            } else if let parent = parents[depth - 1],
                      let timestamp = try row.select(".age").first()?.attr("title"),
                      let date = try? format.parse(String(timestamp.prefix(19)) + "Z") {
                replies.append(InboxReply(id: id, storyID: storyID, title: title, author: author,
                                          date: date, text: content, parentID: parent.id, original: parent.snippet))
            }
        }
        // Only carry a numeric cursor. Never follow an arbitrary URL from the page.
        if let link = try document.select("a.morelink").first()?.attr("href"),
           let parts = URLComponents(string: link),
           parts.queryItems?.first(where: { $0.name == "id" })?.value == username,
           let value = parts.queryItems?.first(where: { $0.name == "next" })?.value {
            next = Int(value)
        }
    }
}
