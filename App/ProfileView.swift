import Data
import DesignSystem
import Domain
import Feed
import Shared
import SwiftUI

extension ProfileRepository {
    @MainActor
    static func appRepository() -> ProfileRepository {
        #if DEBUG
        if UITestingBootstrap.isEnabled {
            return ProfileRepository(fetch: profileFixture)
        }
        #endif
        return ProfileRepository()
    }
}

struct YouView: View {
    @Environment(SessionService.self) private var session
    @Environment(ReplyInbox.self) private var inbox
    let repository: ProfileRepository
    let feed: FeedViewModel
    let voting: VotingViewModel
    let navigation: ReadingNavigation

    var body: some View {
        Group {
            if let username = session.username {
                if inbox.username == username {
                    ProfileView(username: username, repository: repository, feed: feed,
                                voting: voting, navigation: navigation, isYou: true)
                        .id(username)
                } else {
                    ProgressView()
                }
            } else {
                ContentUnavailableView {
                    Label("Sign in to Hacker News", systemImage: "person.crop.circle")
                } description: {
                    Text("Vote, comment and see your replies.")
                } actions: {
                    Button("Sign In", action: navigation.showLogin)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                }
            }
        }
        .navigationTitle("You")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if session.username == nil || inbox.username != session.username {
                SettingsToolbarItem(navigation: navigation)
            }
        }
    }
}

private struct SettingsToolbarItem: ToolbarContent {
    let navigation: ReadingNavigation

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button("Settings", systemImage: "gearshape", action: navigation.showSettings)
                .accessibilityIdentifier(AccessibilityIdentifier.Feed.settingsButton)
        }
    }
}

enum ProfileTab { case posts, comments, replies }

struct ProfileView: View {
    @Environment(ReplyInbox.self) private var inbox
    @Environment(SessionService.self) private var session
    private var own: Bool { session.username == username && inbox.username == username }

    let username: String
    let repository: ProfileRepository
    let feed: FeedViewModel
    let voting: VotingViewModel
    let navigation: ReadingNavigation
    @State private var model = ProfileModel()
    let isYou: Bool
    @State private var kind: ProfileTab
    @State private var canPage = false
    @State private var unreadOnly = false
    @State private var sort = SearchSort.recent

    init(
        username: String, repository: ProfileRepository, feed: FeedViewModel,
        voting: VotingViewModel, navigation: ReadingNavigation, isYou: Bool = false
    ) {
        self.username = username
        self.repository = repository
        self.feed = feed
        self.voting = voting
        self.navigation = navigation
        self.isYou = isYou
        _kind = State(initialValue: isYou ? .replies : .posts)
    }

    private var history: ProfileHistoryModel {
        if kind == .comments { return model.comments }
        return sort == .recent ? model.newest : model.popular
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                ProfileSummary(username: username, model: model) {
                    Task { await model.loadProfile(username, repository: repository) }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 18)
                Section {
                    if kind == .replies && own {
                        ReplyRows(navigation: navigation, unreadOnly: unreadOnly,
                                  canPage: canPage, fromList: isYou)
                    } else {
                        HistoryRows(
                            username: username, repository: repository, history: history,
                            model: model, feed: feed, voting: voting, navigation: navigation, fromList: isYou
                        )
                        .id(ObjectIdentifier(history))
                    }
                } header: {
                    HistoryTabs(selection: $kind, own: own)
                }
            }
        }
        .task {
            if model.profile == nil {
                await model.loadProfile(username, repository: repository)
            }
        }
        .task(id: kind) {
            canPage = false
            if kind == .replies && own {
                await inbox.refresh()
                canPage = true
            }
        }
        .onChange(of: own) { _, own in if !own && kind == .replies { kind = .posts } }
        .refreshable {
            let active = history
            async let summary: Void = model.loadProfile(username, repository: repository)
            if kind == .replies && own {
                await inbox.refresh()
            } else {
                await active.load(username, repository: repository, refreshing: true)
            }
            await summary
        }
        .navigationTitle(isYou ? "You" : "Profile")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if kind == .replies && own {
                ToolbarItem(placement: .topBarTrailing) { ReplyOptions(unreadOnly: $unreadOnly) }
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
            }
            if kind == .posts {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("Sort posts", systemImage: "arrow.up.arrow.down") {
                        Picker("Sort posts", selection: $sort) {
                            Text("Newest").tag(SearchSort.recent)
                            Text("Popular").tag(SearchSort.popular)
                        }
                    }
                }
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
            }
            if isYou {
                SettingsToolbarItem(navigation: navigation)
            } else if let url = URL(string: "https://news.ycombinator.com/user?id=\(username)") {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: url)
                }
            }
        }
    }
}

private struct HistoryTabs: View {
    @Binding var selection: ProfileTab
    let own: Bool

    var body: some View {
        Picker("History", selection: $selection) {
            if own { Text("Replies").tag(ProfileTab.replies) }
            Text("Posts").tag(ProfileTab.posts)
            Text("Comments").tag(ProfileTab.comments)
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("profile.history")
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(.background)
    }
}

private struct ProfileSummary: View {
    let username: String
    let model: ProfileModel
    let retry: () -> Void
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                Image(systemName: "person.crop.circle.fill")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 60, height: 60)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(username)
                        .font(.title.bold())
                        .accessibilityAddTraits(.isHeader)
                    if let user = model.profile?.user {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 6) {
                                Text("\(user.karma) karma").fontWeight(.medium)
                                Text("·")
                                Text("Joined \(user.joined.formatted(.dateTime.month().year()))")
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text("\(user.karma) karma").fontWeight(.medium)
                                Text("Joined \(user.joined.formatted(.dateTime.month().year()))")
                            }
                        }
                        .scaledFont(.subheadline)
                        .foregroundStyle(.secondary)
                    }
                }
            }
            if let profile = model.profile {
                let about = profile.about
                if !about.characters.isEmpty {
                    let preview = about.characters.prefix(240)
                    Text(expanded ? about : AttributedString(about[..<preview.endIndex]))
                        .scaledFont(.body)
                        .textSelection(.enabled)
                    if preview.endIndex != about.endIndex {
                        Button(expanded ? "Show Less" : "Show More") { expanded.toggle() }
                            .buttonStyle(.borderless)
                    }
                }
            } else if model.missing {
                Text("No public profile available.")
            } else if !model.failed {
                ProgressView("Loading profile")
            }
            if model.failed {
                Button("Couldn’t load profile. Retry", action: retry)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
