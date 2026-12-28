import Comments
import Data
import Domain
import Feed
import Shared
import SwiftUI

struct ReadingDetail: View {
    @Bindable var navigationStore: ReadingNavigation
    let feedViewModel: FeedViewModel
    let votingViewModel: VotingViewModel
    let profiles: ProfileRepository
    let isRegularWidth: Bool

    private var commentsViewModels: CommentsViewModelCache { navigationStore.commentsViewModels }
    private var browserControllers: BrowserControllerCache { navigationStore.browserControllers }

    var body: some View {
        NavigationStack(path: $navigationStore.detailPath) {
            Group {
                if let root = navigationStore.detailRoot {
                    detailView(for: root)
                } else {
                    EmptyDetailView()
                }
            }
            // The list is already visible beside a wide root. Pushed details keep Back.
            .navigationBarBackButtonHidden(isRegularWidth)
            .navigationDestination(for: NavigationDetailDestination.self) { destination in
                detailView(for: destination)
            }
        }
        .accessibilityHidden(navigationStore.safariURL != nil)
    }

    @ViewBuilder
    private func detailView(for destination: NavigationDetailDestination) -> some View {
        switch destination {
        case let .profile(username):
            ProfileView(
                username: username, repository: profiles, feed: feedViewModel,
                voting: votingViewModel, navigation: navigationStore
            )
            .id(destination)
        case let .comments(postID, target):
            let initialPost = navigationStore.selectedPost?.id == postID ? navigationStore.selectedPost : nil
            CommentsView<ReadingNavigation>(
                navigationStore: navigationStore,
                postID: postID,
                initialPost: initialPost,
                targetCommentID: target,
                recordsResolvedLinkVisit: initialPost == nil,
                viewModel: commentsViewModels.viewModel(
                    postID: postID,
                    initialPost: initialPost
                )
            )
            .id(destination)
        case let .postBrowser(post, presentation):
            storyView(post: post, presentation: presentation)
        case let .web(url):
            EmbeddedWebView(
                url: url,
                onDismiss: { navigationStore.dismissDetail() },
                showsCloseButton: false,
                controller: browserControllers.controller(key: "url:\(url.absoluteString)")
            )
            .modifier(AdaptiveBrowserControls())
            .id(url.absoluteString)
        }
    }

    @ViewBuilder
    private func storyView(post: Post, presentation: PostLinkPresentation) -> some View {
        if isRegularWidth {
            Group {
                if presentation == .expandedComments {
                    CommentsView<ReadingNavigation>(
                        navigationStore: navigationStore,
                        postID: post.id,
                        initialPost: post,
                        viewModel: commentsViewModels.viewModel(postID: post.id, initialPost: post)
                    )
                    .id(post.id)
                } else {
                    let controller = browserControllers.controller(key: "post:\(post.id)")
                    EmbeddedWebView(
                        url: post.url,
                        onDismiss: { navigationStore.dismissDetail() },
                        showsCloseButton: false,
                        controller: controller
                    )
                    .modifier(AdaptiveBrowserControls())
                    .onAppear {
                        controller.setMediaPlaybackSuspended(false)
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier(AccessibilityIdentifier.Browser.view)
                    .id("browser-\(post.id)")
                }
            }
            .toolbar {
                if UIDevice.current.userInterfaceIdiom != .phone || DeviceLayout.isIPhoneDuo {
                    storyToggle(post: post, presentation: presentation)
                }
            }
        } else {
            PostLinkBrowserView(
                navigationStore: navigationStore,
                post: post,
                presentation: presentation,
                controller: browserControllers.controller(
                    key: "post:\(post.id)",
                    mediaPlaybackSuspended: presentation == .expandedComments
                ),
                commentsViewModel: commentsViewModels.viewModel(postID: post.id, initialPost: post),
                onClose: { navigationStore.dismissDetail() }
            )
            .id("browser-\(post.id)-\(presentation)")
        }
    }

    @ToolbarContentBuilder
    private func storyToggle(post: Post, presentation: PostLinkPresentation) -> some ToolbarContent {
        if #available(iOS 27.1, *) {
            ToolbarItem(id: "story.toggle", placement: .topBarPinnedTrailing) {
                storyToggleButton(post: post, presentation: presentation)
            }
            .axisBehavior(UIDevice.current.userInterfaceIdiom == .pad ? .horizontalOnly : .verticalPreferred)
            ToolbarSpacer(.fixed, placement: .topBarPinnedTrailing)
                .axisBehavior(UIDevice.current.userInterfaceIdiom == .pad ? .horizontalOnly : .verticalPreferred)
        } else {
            ToolbarItem(placement: .topBarTrailing) {
                storyToggleButton(post: post, presentation: presentation)
            }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
        }
    }

    private func storyToggleButton(post: Post, presentation: PostLinkPresentation) -> some View {
        let showingComments = presentation == .expandedComments
        return Button(
            showingComments ? "Show Article" : "Show Comments",
            systemImage: showingComments ? "safari" : "message"
        ) {
            browserControllers.controller(key: "post:\(post.id)")
                .setMediaPlaybackSuspended(!showingComments)
            navigationStore.showPostLink(
                post,
                presentation: showingComments ? .collapsedBrowser : .expandedComments
            )
        }
    }
}

@MainActor
final class BrowserControllerCache {
    private static let capacity = 8
    private var controllers: [String: BrowserController] = [:]
    private var recentKeys: [String] = []

    func controller(key: String, mediaPlaybackSuspended: Bool = false) -> BrowserController {
        if let controller = controllers[key] {
            markRecent(key)
            return controller
        }
        let controller = BrowserController(mediaPlaybackSuspended: mediaPlaybackSuspended)
        controllers[key] = controller
        markRecent(key)
        if recentKeys.count > Self.capacity {
            controllers[recentKeys.removeFirst()] = nil
        }
        return controller
    }

    private func markRecent(_ key: String) {
        recentKeys.removeAll(where: { $0 == key })
        recentKeys.append(key)
    }

    func removeAll() {
        controllers.removeAll()
        recentKeys.removeAll()
    }
}

/// Keeps loaded comments and collapse state stable while SwiftUI reevaluates the detail
/// column through an iPhone Duo fold. Without this cache, `CommentsView.init` constructed
/// throwaway models for every intermediate width even though `@State` retained only one.
@MainActor
final class CommentsViewModelCache {
    private static let capacity = 8
    private let historyController: HistoryController
    private let collapsedThreads: CollapsedThreadsStore? = {
        #if DEBUG
        if UITestingBootstrap.isEnabled {
            guard let value = ProcessInfo.processInfo.environment["UITEST_THREAD_STORAGE"],
                  let id = UUID(uuidString: value) else { return nil }
            return CollapsedThreadsStore(file: .temporaryDirectory.appending(path: id.uuidString))
        }
        #endif
        return CollapsedThreadsStore()
    }()
    private var models: [Int: CommentsViewModel] = [:]
    private var recentPostIDs: [Int] = []

    init(historyController: HistoryController = DependencyContainer.shared.makeHistoryController()) {
        self.historyController = historyController
    }

    func viewModel(postID: Int, initialPost: Post?) -> CommentsViewModel {
        if let model = models[postID] {
            markRecent(postID)
            return model
        }
        let model = CommentsViewModel(
            postID: postID,
            initialPost: initialPost,
            historyController: historyController,
            collapsedThreads: collapsedThreads
        )
        models[postID] = model
        markRecent(postID)
        if recentPostIDs.count > Self.capacity {
            models[recentPostIDs.removeFirst()] = nil
        }
        return model
    }

    private func markRecent(_ postID: Int) {
        recentPostIDs.removeAll(where: { $0 == postID })
        recentPostIDs.append(postID)
    }

    func removeAll() {
        models.removeAll()
        recentPostIDs.removeAll()
    }
}

private struct EmptyDetailView: View {
    var body: some View {
        ContentUnavailableView {
            Label("Select a Post", systemImage: "doc.text")
        } description: {
            Text("Choose a post to view its comments and details.")
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}
