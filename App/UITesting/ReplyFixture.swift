#if DEBUG
import Foundation

actor ReplyFixture {
    private var loads = 0
    private var arrived: Date?

    func fetch(_ url: URL) throws -> String {
        if url.path == "/threads" {
            if url.absoluteString.contains("next=") {
                return "<table>" + row(11, 0, "ui-user") + row(101, 1, "reader")
                    + row(105, 1, "ui-user") + row(106, 2, "tester") + "</table>"
            }
            loads += 1
            if loads == 3 { arrived = Date() }
            return "<table>" + row(1, 0, "ui-user") + row(2, 1, "reader", deleted: true)
                + row(102, 2, "someone") + row(103, 3, "ui-user")
                + (loads >= 3 ? row(104, 4, "newcomer", recent: true)
                    + row(48_354_415, 4, "kerneltoast", recent: true) : "")
                + "</table><a class='morelink' href='threads?id=ui-user&amp;next=11'>More</a>"
        }
        if url.path.contains("/item/") { return "null" }
        if url.absoluteString.contains("story_") {
            return """
            {"nbPages":1,"hits":[
            {"objectID":"48354262","story_id":48350598,"parent_id":48350598,"story_title":"Swift 6.2 Released",
            "author":"manakov_dev",
            "comment_text":"I’m looking forward to trying the new tools.","created_at_i":1797724800},
            {"objectID":"102","story_id":48350598,"parent_id":2,"story_title":"Swift 6.2 Released",
            "author":"someone","comment_text":"This is a nested discussion.","created_at_i":1797724801}]}
            """
        }
        return try profileFixture(url)
    }

    private func row(_ id: Int, _ depth: Int, _ author: String, deleted: Bool = false, recent: Bool = false) -> String {
        let date = recent ? (arrived ?? Date()).ISO8601Format() : "2026-12-19T10:30:00"
        return """
        <tr class="athing comtr" id="\(id)"><td class="ind" indent="\(depth)"></td><td>
        <span class="comhead"><a href="user?id=\(author)">\(author)</a><span class="age" title="\(date)"></span>
        <span class="onstory"><a href="item?id=48350598">Swift 6.2 Released</a></span></span>
        <div class="commtext">\(deleted ? "[deleted]" : body(id))</div></td></tr>
        """
    }

    private func body(_ id: Int) -> String {
        switch id {
        case 48_354_415: "That migration worked for us once we moved the conformance into an extension."
        case 106: "We’ve been using this with strict concurrency checks enabled."
        case 101: "Is there a way to enable this per target?"
        case 104: "Thanks for sharing the example!"
        default: "How are you handling the migration?"
        }
    }
}
#endif
