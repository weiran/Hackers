import Comments
import DesignSystem
import Domain
import Shared
import SwiftUI

struct BrowserControlsView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let fallbackURL: URL
    let onDismiss: @MainActor () -> Void
    @ObservedObject var controller: BrowserController

    var body: some View {
        GlassEffectContainer(spacing: 18) {
            controlsLayout
        }
    }

    private var controlsLayout: some View {
        HStack {
            closeButton
                .padding(.leading, safeInsetPaddingLeft)

            Spacer(minLength: 8)

            HStack(spacing: 8) {
                if controller.isReaderAvailable || controller.isShowingReader {
                    controlButton(systemName: controller.isShowingReader ? "doc.plaintext.fill" : "doc.plaintext") {
                        controller.toggleReader()
                    }
                    .modifier(GlassCircleBackground())
                    .shadow(color: .black.opacity(0.2), radius: 12, x: 0, y: 6)
                    .transition(controlTransition)
                }
                navigationControlsGroup
                shareControlsGroup
            }
            .padding(.trailing, safeInsetPaddingRight)
        }
        .frame(maxWidth: .infinity)
        .animation(WebViewAnimations.standard, value: controller.isReaderAvailable)
        .animation(WebViewAnimations.standard, value: controller.isShowingReader)
    }

    private var safeInsetPaddingLeft: CGFloat {
        let inset = PresentationContextProvider.shared.keyWindow?.safeAreaInsets.left ?? 0
        return max(inset, 12)
    }

    private var safeInsetPaddingRight: CGFloat {
        let inset = PresentationContextProvider.shared.keyWindow?.safeAreaInsets.right ?? 0
        return max(inset, 12)
    }

    private var showsNavigationButtons: Bool {
        controller.canGoBack || controller.canGoForward
    }

    /// A lone reload button gets the same glass circle as the close button;
    /// once back/forward join, the glass grows into their shared capsule.
    private var navigationGlassShape: AnyShape {
        showsNavigationButtons ? AnyShape(Capsule()) : AnyShape(Circle())
    }

    private var navigationControlsGroup: some View {
        HStack(spacing: 0) {
            if controller.canGoBack {
                controlButton(systemName: "chevron.backward") {
                    controller.goBack()
                }
                .transition(controlTransition)
            }

            if controller.canGoForward {
                controlButton(systemName: "chevron.forward") {
                    controller.goForward()
                }
                .transition(controlTransition)
            }

            controlButton(systemName: controller.isLoading ? "xmark" : "arrow.clockwise") {
                if controller.isLoading {
                    controller.stopLoading()
                } else {
                    controller.reload()
                }
            }
        }
        .padding(.horizontal, showsNavigationButtons ? 4 : 0)
        .glassEffect(.regular.interactive(), in: navigationGlassShape)
        .shadow(color: .black.opacity(0.2), radius: 12, x: 0, y: 6)
        .animation(WebViewAnimations.standard, value: controller.canGoBack)
        .animation(WebViewAnimations.standard, value: controller.canGoForward)
    }

    private var controlTransition: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .scale)
    }

    private var shareControlsGroup: some View {
        HStack(spacing: 0) {
            controlButton(systemName: "square.and.arrow.up") {
                Task { @MainActor in
                    let targetURL = controller.currentURL ?? fallbackURL
                    ContentSharePresenter.shared.shareURL(targetURL, title: controller.currentTitle)
                }
            }

            controlButton(systemName: "safari") {
                let targetURL = controller.currentURL ?? fallbackURL
                LinkOpener.openInSystemBrowser(targetURL)
            }
        }
        .padding(.horizontal, 4)
        .modifier(GlassCapsuleBackground())
        .shadow(color: .black.opacity(0.2), radius: 12, x: 0, y: 6)
    }

    private var closeButton: some View {
        Button {
            Task { @MainActor in onDismiss() }
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 20, height: 20)
                .padding(10)
        }
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
        .foregroundStyle(.primary)
        .accessibilityLabel("Close")
        .modifier(GlassCircleBackground())
        .shadow(color: .black.opacity(0.2), radius: 10, x: 0, y: 4)
    }

    private func controlButton(
        systemName: String,
        action: @escaping () -> Void
    ) -> some View {
        BrowserControlButton(systemName: systemName, action: action)
    }
}

struct GlassCapsuleBackground: ViewModifier {
    func body(content: Content) -> some View {
        content.glassEffect(.regular.interactive(), in: .capsule)
    }
}

struct GlassCircleBackground: ViewModifier {
    func body(content: Content) -> some View {
        content.glassEffect(.regular.interactive(), in: .circle)
    }
}

/// Shared floating browser control button (44×44 glass capsule/circle inhabitant).
struct BrowserControlButton: View {
    let systemName: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .accessibilityLabel(browserControlLabel(for: systemName))
    }
}

private func browserControlLabel(for systemName: String) -> String {
    switch systemName {
    case "chevron.backward":
        return "Back"
    case "chevron.forward":
        return "Forward"
    case "arrow.clockwise":
        return "Reload"
    case "xmark":
        return "Stop"
    case "square.and.arrow.up":
        return "Share"
    case "safari":
        return "Open in Safari"
    case "doc.plaintext":
        return "Show Reader"
    case "doc.plaintext.fill":
        return "Hide Reader"
    default:
        return "Button"
    }
}

// Interpolate the sheet's travel before applying the fade curve. A tap and
// a drag then reveal the same content at the same height.
@Animatable
struct SheetHeaderTransition: ViewModifier {
    private var expansionProgress: CGFloat
    private let travel: CGFloat
    private let topInset: CGFloat

    init(layout: PostCommentsSheetLayout) {
        expansionProgress = layout.expansionProgress
        travel = layout.collapsedTop - layout.expandedTop
        topInset = layout.expandedCommentsTopInset
    }

    var summaryOpacity: CGFloat {
        // Finish fading the summary before the first comments come into view.
        let fraction = min(max(expansionProgress / 0.25, 0), 1)
        return 1 - fraction * fraction * (3 - 2 * fraction)
    }

    var titleBackdropOpacity: CGFloat {
        let distanceFromBar = (1 - expansionProgress) * travel
        return min(max(distanceFromBar / 12, 0), 1)
    }

    func body(content: Content) -> some View {
        ZStack(alignment: .top) {
            // Scrolled comments can extend behind the system bar. Keep them
            // clear of the travelling title until the bar takes over.
            LinearGradient(
                stops: [
                    .init(color: AppColors.background, location: 0.75),
                    .init(color: AppColors.background.opacity(0), location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: topInset + 12)
            .opacity(titleBackdropOpacity)
            .allowsHitTesting(false)

            ZStack(alignment: .top) {
                AppColors.background.allowsHitTesting(false)
                content
            }
            .opacity(summaryOpacity)
        }
    }
}

struct CollapsedPostHeaderView: View {
    @Environment(\.colorScheme) private var colorScheme
    let post: Post
    let votingState: VotingState?
    let isLoading: Bool
    let onUpvote: () -> Void
    let onExpand: () -> Void
    let disablesUpvote: Bool
    private static let collapsedVerticalPadding: CGFloat = 2
    private static let collapsedHorizontalPadding: CGFloat = 20
    private static let collapsedThumbnailSize: CGFloat = 28

    var body: some View {
        HStack(spacing: 12) {
            ThumbnailView(url: post.url, isEnabled: true)
                .frame(width: Self.collapsedThumbnailSize, height: Self.collapsedThumbnailSize)
                .clipShape(.rect(cornerRadius: min(16, Self.collapsedThumbnailSize * 0.3)))

            Text(domainText)
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Spacer(minLength: 8)

            HStack(spacing: 8) {
                upvoteButton
                commentsPill
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Self.collapsedHorizontalPadding)
        .padding(.vertical, Self.collapsedVerticalPadding)
        .contentShape(Rectangle())
        .onTapGesture(perform: onExpand)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityIdentifier.Browser.collapsedCommentsHeader)
    }

    private var domainText: String {
        let host = post.url.host ?? "Hackers"
        let trimmed = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        return trimmed.uppercased()
    }

    private var commentsPill: some View {
        let style = AppColors.PillStyle.comments
        let textColor = AppColors.pillForeground(for: style, colorScheme: colorScheme)
        let backgroundColor = AppColors.pillBackground(for: style, colorScheme: colorScheme)

        return PostPillView(
            iconName: "message",
            text: "\(post.commentsCount)",
            textColor: textColor,
            backgroundColor: backgroundColor,
            numericValue: post.commentsCount
        )
        .accessibilityLabel("\(post.commentsCount) comments")
    }

    private var upvoteButton: some View {
        let isUpvoted = votingState?.isUpvoted ?? post.upvoted
        let score = votingState?.score ?? post.score
        let canVote = votingState?.canVote ?? (post.voteLinks?.upvote != nil)
        let canUnvote = votingState?.canUnvote ?? (post.voteLinks?.unvote != nil)
        let isVoting = votingState?.isVoting ?? isLoading
        let canInteract = ((canVote && !isUpvoted) || (canUnvote && isUpvoted)) && !isVoting
        let iconName = isUpvoted ? "arrow.up.circle.fill" : "arrow.up"
        let style = AppColors.PillStyle.upvote(isActive: isUpvoted)
        let textColor = AppColors.pillForeground(for: style, colorScheme: colorScheme)
        let backgroundColor = AppColors.pillBackground(for: style, colorScheme: colorScheme)

        return Button(action: onUpvote) {
            PostPillView(
                iconName: iconName,
                text: "\(score)",
                textColor: textColor,
                backgroundColor: backgroundColor,
                isLoading: isVoting,
                numericValue: score
            )
        }
        .buttonStyle(.plain)
        .disabled(!canInteract || disablesUpvote)
        .opacity(canInteract ? 1 : 0.55)
        .accessibilityLabel(isUpvoted ? "Upvoted" : "Upvote")
    }
}

struct CollapsedPostHeaderLoadingView: View {
    var body: some View {
        HStack(spacing: 12) {
            Text("Loading...")
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Capsule()
                .fill(.secondary.opacity(0.2))
                .frame(width: 52, height: 22)
            Capsule()
                .fill(.secondary.opacity(0.2))
                .frame(width: 52, height: 22)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 2)
    }
}

enum ControlsHeightPreferenceKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

enum CollapsedHeaderHeightPreferenceKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct CommentsSheetTopChrome: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let post: Post?
    let showThumbnails: Bool
    let expansionProgress: CGFloat
    let isInteractiveMove: Bool
    let isBarTitleSuppressed: Bool
    /// Whether the comments are scrolled down far enough for the bar title
    /// pill to be showing; the morphing capsule stands in for that pill, so
    /// it must not appear when the pill itself is hidden at the top of the
    /// list.
    let isBarTitleVisible: Bool
    let barTitleFrame: CGRect
    let containerWidth: CGFloat
    let handleCenterY: CGFloat
    let handleWidth: CGFloat
    let handleThickness: CGFloat

    private var easedProgress: CGFloat {
        let progress = min(max(expansionProgress, 0), 1)
        return progress * progress * (3 - (2 * progress))
    }

    private var handleOpacity: CGFloat {
        isBarTitleVisible ? 1 - titleContentProgress : 1
    }

    private var titleContentProgress: CGFloat {
        min(max((easedProgress - 0.24) / 0.52, 0), 1)
    }

    /// The bar title's measured frame; while it is unavailable the capsule
    /// stays hidden, so the handoff always starts from the real geometry.
    private var barTitleSize: CGSize {
        barTitleFrame.size
    }

    private var morphWidth: CGFloat {
        interpolate(from: handleWidth, to: barTitleSize.width, progress: easedProgress)
    }

    private var morphHeight: CGFloat {
        interpolate(from: handleThickness, to: barTitleSize.height, progress: easedProgress)
    }

    /// Scale applied to the title content so it fits the morphing capsule.
    /// The text is laid out at the bar pill's full width and scaled as one,
    /// so it never re-wraps mid-drag.
    private var contentScale: CGFloat {
        guard barTitleSize.height > 0 else { return 1 }
        return min(morphHeight / barTitleSize.height, 1)
    }

    /// The title and handle share a center as the capsule shrinks.
    private var centerY: CGFloat {
        guard isBarTitleVisible, !barTitleFrame.isEmpty else { return handleCenterY }
        return interpolate(
            from: PostCommentsSheetMetrics.handleAreaHeight / 2,
            to: barTitleFrame.midY,
            progress: expansionProgress
        )
    }

    private var capsuleOffsetX: CGFloat {
        (barTitleFrame.midX - containerWidth / 2) * easedProgress
    }

    var body: some View {
        ZStack(alignment: .top) {
            dragTitleCapsule
                .offset(x: capsuleOffsetX, y: centerY - morphHeight / 2)

            grabHandle
                .offset(y: centerY - handleThickness / 2)
        }
        .frame(maxWidth: .infinity)
        .animation(isInteractiveMove || reduceMotion ? nil : WebViewAnimations.fast, value: isBarTitleVisible)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    /// Keep the capsule at the bar's measured frame even while the system
    /// title is visible, so a tap has the same starting geometry as a drag.
    @ViewBuilder
    private var dragTitleCapsule: some View {
        if isBarTitleVisible, barTitleSize.width > 1, let post {
            let glassSurfaceOpacity = min(max(easedProgress / 0.18, 0), 1)
            ZStack {
                CommentsHeaderTitlePillContent(
                    post: post,
                    showThumbnails: showThumbnails,
                    maximumWidth: barTitleSize.width
                )
                    .frame(width: barTitleSize.width)
                    .scaleEffect(contentScale, anchor: .center)
                    .opacity(titleContentProgress)
            }
            .frame(width: morphWidth, height: morphHeight)
            .clipped()
            .clipShape(.capsule)
            .glassEffect(.regular.interactive(), in: .capsule)
            .glassEffectTransition(.identity)
            .opacity(glassSurfaceOpacity)
            .animation(nil) { capsule in
                capsule.opacity(isBarTitleSuppressed ? 1 : 0)
            }
            .transition(.identity)
        }
    }

    private var grabHandle: some View {
        Capsule()
            .fill(.secondary.opacity(0.52))
            .frame(width: handleWidth, height: handleThickness)
            .opacity(handleOpacity)
    }

    private func interpolate(from start: CGFloat, to end: CGFloat, progress: CGFloat) -> CGFloat {
        start + ((end - start) * progress)
    }
}

struct StableCommentsHost: View, @preconcurrency Equatable {
    let navigationStore: ReadingNavigation
    /// Make the bar axis part of equality. The persistent split-view detail can otherwise
    /// skip this host during a display transfer and leave the navigation bar hidden.
    let usesVerticalBrowserControls: Bool
    let postID: Int
    let topContentInset: CGFloat
    let showsPostHeader: Bool
    let scrollDisabled: Bool
    let viewModel: CommentsViewModel
    let votingViewModel: VotingViewModel
    let titleVisibility: CommentsHeaderTitleVisibility
    let toolbarGeometry: CommentsToolbarGeometry
    let showsToolbar: Bool
    let dragExpandedTop: CGFloat
    let dragCollapsedTop: CGFloat
    let onPostLinkTap: () -> Void
    let onTitleDragChanged: (DragGesture.Value) -> Void
    let onTitleDragEnded: (DragGesture.Value) -> Void

    static func == (lhs: StableCommentsHost, rhs: StableCommentsHost) -> Bool {
        lhs.navigationStore === rhs.navigationStore
            && lhs.usesVerticalBrowserControls == rhs.usesVerticalBrowserControls
            && lhs.postID == rhs.postID
            && lhs.topContentInset == rhs.topContentInset
            && lhs.showsPostHeader == rhs.showsPostHeader
            && lhs.scrollDisabled == rhs.scrollDisabled
            && lhs.showsToolbar == rhs.showsToolbar
            && lhs.dragExpandedTop == rhs.dragExpandedTop
            && lhs.dragCollapsedTop == rhs.dragCollapsedTop
            && ObjectIdentifier(lhs.viewModel) == ObjectIdentifier(rhs.viewModel)
            && ObjectIdentifier(lhs.votingViewModel) == ObjectIdentifier(rhs.votingViewModel)
            && ObjectIdentifier(lhs.toolbarGeometry) == ObjectIdentifier(rhs.toolbarGeometry)
    }

    var body: some View {
        CommentsView<ReadingNavigation>(
            navigationStore: navigationStore,
            postID: postID,
            showsPostHeader: showsPostHeader,
            allowsRefresh: false,
            showsToolbar: showsToolbar,
            controlsNavigationBarVisibility: !AdaptiveBrowserControls.usesNativeStoryToolbar,
            presentationState: .customBrowser(topContentInset: topContentInset),
            headerTitleVisibility: titleVisibility,
            toolbarGeometry: toolbarGeometry,
            isInteractionEnabled: !scrollDisabled,
            onPostLinkTap: onPostLinkTap,
            onTitleDragChanged: onTitleDragChanged,
            onTitleDragEnded: onTitleDragEnded,
            onPostHeaderDragChanged: onTitleDragChanged,
            onPostHeaderDragEnded: onTitleDragEnded,
            viewModel: viewModel,
            votingViewModel: votingViewModel
        )
        .scrollDisabled(scrollDisabled)
    }
}

// Read the system's bar placement, rather than identifying hardware or guessing
// from size classes. A nil edge preserves the existing iPhone presentation.
private struct VerticalBrowserControlsEdgeKey: EnvironmentKey {
    static let defaultValue: HorizontalEdge? = nil
}

extension EnvironmentValues {
    var verticalBrowserControlsEdge: HorizontalEdge? {
        get { self[VerticalBrowserControlsEdgeKey.self] }
        set { self[VerticalBrowserControlsEdgeKey.self] = newValue }
    }

    var usesVerticalBrowserControls: Bool {
        verticalBrowserControlsEdge != nil
    }
}

struct AdaptiveBrowserControls: ViewModifier {
    static var usesNativeStoryToolbar: Bool {
        guard #available(iOS 27.1, *) else { return false }
        return DeviceLayout.isIPhoneDuo || UIDevice.current.userInterfaceIdiom != .phone
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 27.1, *), UIDevice.current.userInterfaceIdiom != .pad {
            content.modifier(VerticalBrowserControlsEnvironment())
        } else {
            content
        }
    }
}

@available(iOS 27.1, *)
private struct VerticalBrowserControlsEnvironment: ViewModifier {
    @Environment(\.toolbarVerticalEdge) private var verticalEdge

    func body(content: Content) -> some View {
        content.environment(\.verticalBrowserControlsEdge, verticalEdge)
    }
}
