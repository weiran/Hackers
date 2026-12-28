import Data
import DesignSystem
import Domain
import Feed
import Shared
import SwiftUI

struct HistoryRows: View {
    @Environment(ReplyInbox.self) private var inbox
    @Environment(SessionService.self) private var session
    let username: String
    let repository: ProfileRepository
    let history: ProfileHistoryModel
    let model: ProfileModel
    let feed: FeedViewModel
    let voting: VotingViewModel
    let navigation: ReadingNavigation
    let fromList: Bool

    var body: some View {
        ForEach(history.items) { item in
            Group {
                switch item {
                case let .post(post):
                    ProfilePostRow(
                        post: feed.profilePost(model.votedPosts[post.id] ?? post),
                        feed: feed, voting: voting, navigation: navigation, fromList: fromList
                    ) { updated in
                        model.votedPosts[updated.id] = updated
                    }
                    .padding(.vertical, 16)
                    .contextMenu {
                        if username == session.username && username == inbox.username {
                            StoryReplyPicker(story: post.id)
                        }
                    }
                case let .comment(id, storyID, title, date, text):
                    ProfileCommentRow(id: id, title: title, date: date, text: text) { target in
                        navigation.showDiscussion(postID: storyID ?? id, target: target, fromList: fromList)
                    }
                }
            }
            .overlay(alignment: .bottom) { Rectangle().fill(.separator).frame(height: 0.5) }
            .padding(.horizontal, 16)
        }
        if let failedPage = history.failedPage {
            Button("Couldn’t load history. Retry") {
                Task { await history.load(username, repository: repository, refreshing: failedPage == 0) }
            }
            .padding()
        } else if let page = history.nextPage, !history.refreshing {
            ProgressView("Loading history")
                .padding()
                .id(page)
                .task(id: page) { await history.load(username, repository: repository) }
        } else if history.items.isEmpty, !history.refreshing {
            Text(history.kind == .posts ? "No posts found." : "No comments found.")
                .padding()
                .foregroundStyle(.secondary)
        }
    }
}

private struct ProfileCommentRow: View {
    let id: Int
    let title: String
    let date: Date
    let text: String
    let open: (Int?) -> Void

    private var shortAge: String {
        let relative = Date.RelativeFormatStyle(presentation: .numeric).locale(Locale(identifier: "en_US"))
        return abbreviatedAge(date.formatted(relative))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { open(nil) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(title)
                        .fontWeight(.semibold)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(shortAge)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .accessibilityLabel(Text(date, format: .relative(presentation: .numeric)))
                }
                .scaledFont(.subheadline)
                .padding(.top, 16)
                .padding(.bottom, 4)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("profile.story.\(id)")
            .accessibilityHint("Open full discussion")
            Button { open(id) } label: {
                Text(text)
                    .scaledFont(.callout)
                    .lineLimit(5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
                    .padding(.bottom, 16)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("profile.item.\(id)")
            .accessibilityHint("Jump to comment")
        }
        .buttonStyle(.plain)
    }
}

private struct ProfilePostRow: View {
    @Environment(SessionService.self) private var session
    @Environment(ToastPresenter.self) private var toast
    @Environment(\.horizontalSizeClass) private var sizeClass
    let post: Post
    let feed: FeedViewModel
    let voting: VotingViewModel
    let navigation: ReadingNavigation
    let fromList: Bool
    let update: (Post) -> Void

    var body: some View {
        let opensArticle = feed.opensArticle(for: post)
        Button(action: openPost) {
            PostDisplayView(
                post: post,
                votingState: voting.votingState(for: post),
                resolvesVoteOnTap: post.voteLinks == nil && session.username != post.by,
                showThumbnails: feed.showThumbnails,
                dimReadPost: feed.dimsReadPosts,
                onTitleTap: openPost,
                onThumbnailTap: openArticle,
                onUpvoteTap: { await vote(upvote: true) },
                onUnvoteTap: { await vote(upvote: false) },
                onBookmarkTap: { await feed.toggleBookmark(for: post) },
                onCommentsTap: openDiscussion
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("profile.item.\(post.id)")
        .accessibilityValue(post.isRead ? (feed.dimsReadPosts ? "read, dimmed" : "read") : "unread")
        .accessibilityHint(opensArticle ? Text("Open article") : Text("Open comments"))
        .accessibilityAction(named: "Open Comments") { openDiscussion() }
    }

    private func openPost() {
        if feed.opensArticle(for: post) { openArticle() } else { openDiscussion() }
    }

    private func openDiscussion() {
        feed.markPostRead(post)
        navigation.showDiscussion(postID: post.id, fromList: fromList)
    }

    private func openArticle() {
        if fromList {
            feed.openPost(post, presentation: .collapsedBrowser, in: navigation, isSidebar: sizeClass == .regular)
            return
        }
        guard !HackerNewsConstants.isItemURL(post.url) else { return openDiscussion() }
        feed.markPostRead(post)
        if !navigation.openURLInPrimaryContext(post.url) {
            LinkOpener.openURL(post.url, with: post)
        }
    }

    private func vote(upvote: Bool) async -> Bool {
        guard session.authenticationState == .authenticated else {
            navigation.showLogin()
            return false
        }
        do {
            var resolved = try await feed.resolveProfileVote(for: post)
            guard resolved.by == post.by, session.authenticationState == .authenticated else { return false }
            guard resolved.upvoted != upvote else {
                update(resolved)
                return true
            }
            if upvote, voting.canVote(item: resolved) {
                await voting.upvote(post: &resolved)
            } else if !upvote, voting.canUnvote(item: resolved) {
                await voting.unvote(post: &resolved)
            } else {
                toast.show(text: "Voting is unavailable for this post.")
                return false
            }
            feed.replacePost(resolved)
            update(resolved)
            return resolved.upvoted == upvote
        } catch {
            toast.show(text: "Couldn’t load voting details. Try again.", kind: .failure)
            return false
        }
    }
}
