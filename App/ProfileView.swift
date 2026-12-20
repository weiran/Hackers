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

struct ProfileView: View {
    let username: String
    let repository: ProfileRepository
    let feed: FeedViewModel
    let voting: VotingViewModel
    let navigation: NavigationStore
    @State private var model = ProfileModel()
    @State private var kind = ProfileHistory.posts
    @State private var sort = SearchSort.recent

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
                    HistoryRows(
                        username: username, repository: repository, history: history,
                        model: model, feed: feed, voting: voting, navigation: navigation
                    )
                    .id(ObjectIdentifier(history))
                } header: {
                    HistoryTabs(selection: $kind)
                }
            }
        }
        .task {
            if model.profile == nil {
                await model.loadProfile(username, repository: repository)
            }
        }
        .refreshable {
            let active = history
            async let summary: Void = model.loadProfile(username, repository: repository)
            await active.load(username, repository: repository, refreshing: true)
            await summary
        }
        .navigationTitle("Profile")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if kind == .posts {
                Menu("Sort posts", systemImage: "arrow.up.arrow.down") {
                    Picker("Sort posts", selection: $sort) {
                        Text("Newest").tag(SearchSort.recent)
                        Text("Popular").tag(SearchSort.popular)
                    }
                }
            }
            if let url = URL(string: "https://news.ycombinator.com/user?id=\(username)") {
                ShareLink(item: url)
            }
        }
    }
}

private struct HistoryTabs: View {
    @Binding var selection: ProfileHistory

    var body: some View {
        Picker("History", selection: $selection) {
            Text("Posts").tag(ProfileHistory.posts)
            Text("Comments").tag(ProfileHistory.comments)
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("profile.history")
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(.background)
    }
}

private struct ProfileIcon: View {
    let username: String

    var body: some View {
        Canvas { context, size in
            // A stable mirrored pixel pattern, generated locally from the username.
            let bits = username.utf8.reduce(UInt32(2166136261)) { ($0 ^ UInt32($1)) &* 16777619 }
            let unit = size.width / 7
            for row in 0..<5 {
                for column in 0..<5 {
                    let offset = row * 3 + min(column, 4 - column)
                    guard bits & (1 << offset) != 0 || (row == 2 && column == 2) else { continue }
                    let rect = CGRect(x: CGFloat(column + 1) * unit, y: CGFloat(row + 1) * unit,
                                      width: unit, height: unit)
                    context.fill(Path(rect), with: .color(AppColors.appTintColor))
                }
            }
        }
        .frame(width: 70, height: 70)
        .background(AppColors.appTintColor.opacity(0.13), in: .rect(cornerRadius: 19))
        .accessibilityHidden(true)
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
                ProfileIcon(username: username)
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
