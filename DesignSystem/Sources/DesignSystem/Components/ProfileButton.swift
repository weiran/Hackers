import Shared
import SwiftUI

public extension EnvironmentValues {
    @Entry var unreadReplies = 0
    @Entry var profileNavigation: (any ProfileNavigation)?
}

public struct ProfileButton: View {
    @Environment(\.profileNavigation) private var profileNavigation
    private let username: String
    private let fromFeed: Bool

    public init(_ username: String, fromFeed: Bool = false) {
        self.username = username
        self.fromFeed = fromFeed
    }

    public var body: some View {
        if !username.isEmpty, username != "[deleted]" {
            Button("View Profile", systemImage: "person.crop.circle") {
                profileNavigation?.showProfile(username, fromFeed: fromFeed)
            }
        }
    }
}
