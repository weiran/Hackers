import Comments
import DesignSystem
import Domain
import Shared
import SwiftUI
import UIKit

// swiftlint:disable:next type_body_length
struct PostCommentsSheet: View {
    static let initialCollapsedHeight: CGFloat = PostCommentsSheetMetrics.initialCollapsedHeight
    static let collapsedTopCornerRadius: CGFloat = PostCommentsSheetMetrics.collapsedTopCornerRadius
    static let collapsedBrowserControlsHeight: CGFloat = PostCommentsSheetMetrics.collapsedBrowserControlsHeight
    static let collapsedBrowserControlsSpacing: CGFloat = PostCommentsSheetMetrics.collapsedBrowserControlsSpacing
    static let collapsedBrowserControlsMargin: CGFloat = PostCommentsSheetMetrics.collapsedBrowserControlsMargin
    static var collapsedBrowserBottomInset: CGFloat {
        PostCommentsSheetMetrics.collapsedBrowserBottomInset
    }

    private static let handleWidth: CGFloat = 36
    private static let handleThickness: CGFloat = 5
    private static let handleAreaHeight: CGFloat = PostCommentsSheetMetrics.handleAreaHeight
    private static let expandedHandleHitTargetHeight: CGFloat = 44
    private static let expandedHandleHitTargetWidth: CGFloat = 160
    private static let navigationBarHeight: CGFloat = 44
    private static let expandedContentSpacing: CGFloat = 8
    private static let expandedTopDragTrailingPassthroughWidth: CGFloat = 88
    private static let sheetAnimationDuration: TimeInterval = WebViewAnimations.panelDuration

    let onDismiss: @MainActor () -> Void
    let onCollapsedHeightChange: @MainActor (CGFloat) -> Void
    let onBrowserObscuredBottomInsetChange: @MainActor (CGFloat) -> Void
    let onMediaPlaybackSuspensionChange: @MainActor (Bool) -> Void
    let fallbackURL: URL
    private let navigationStore: ReadingNavigation
    @Binding private var requestedExpanded: Bool
    @ObservedObject private var browserController: BrowserController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.usesVerticalBrowserControls) private var usesVerticalBrowserControls
    @State private var viewModel: CommentsViewModel
    @State private var votingViewModel: VotingViewModel
    @State private var presentation: PostCommentsSheetPresentation
    @State private var collapsedHeight: CGFloat = initialCollapsedHeight
    @State private var controlsHeight: CGFloat = 0
    @State private var keyboardHeight: CGFloat = 0
    // The keyboard reports its target frame once, ahead of the slide; this is
    // the transaction the viewport resize rides so it tracks the system
    // keyboard instead of snapping to its final height.
    @State private var keyboardResizeAnimation = Animation.easeInOut(duration: 0.25)
    @State private var expandedTitleVisibility = CommentsHeaderTitleVisibility()
    @State private var toolbarGeometry = CommentsToolbarGeometry()
    @State private var isPostHeaderMatchedGeometryEnabled = false
    @Namespace private var postHeaderNamespace

    init(
        navigationStore: ReadingNavigation,
        post: Post,
        controller: BrowserController,
        viewModel: CommentsViewModel? = nil,
        isExpanded: Binding<Bool>,
        initialPresentation: PostLinkPresentation = .collapsedBrowser,
        onDismiss: @MainActor @escaping () -> Void,
        onCollapsedHeightChange: @MainActor @escaping (CGFloat) -> Void = { _ in },
        onBrowserObscuredBottomInsetChange: @MainActor @escaping (CGFloat) -> Void = { _ in },
        onMediaPlaybackSuspensionChange: @MainActor @escaping (Bool) -> Void = { _ in }
    ) {
        self.navigationStore = navigationStore
        let initialSheetState: SheetState = switch initialPresentation {
        case .collapsedBrowser:
            .collapsed
        case .expandedComments:
            .expanded
        }

        _viewModel = State(initialValue: viewModel ?? CommentsViewModel(post: post))
        let container = DependencyContainer.shared
        _votingViewModel = State(initialValue: VotingViewModel(
            votingStateProvider: container.getVotingStateProvider(),
            commentVotingStateProvider: container.getCommentVotingStateProvider(),
            authenticationUseCase: container.getAuthenticationUseCase()
        ))
        _browserController = ObservedObject(wrappedValue: controller)
        _requestedExpanded = isExpanded
        _presentation = State(initialValue: PostCommentsSheetPresentation(sheetState: initialSheetState))
        self.onDismiss = onDismiss
        self.onCollapsedHeightChange = onCollapsedHeightChange
        self.onBrowserObscuredBottomInsetChange = onBrowserObscuredBottomInsetChange
        self.onMediaPlaybackSuspensionChange = onMediaPlaybackSuspensionChange
        fallbackURL = post.url
    }

    var body: some View {
        GeometryReader { proxy in
            let safeInsets = resolvedSafeAreaInsets(for: proxy)
            let containerSize = resolvedContainerSize(for: proxy)
            let keyboardAdjustedContainerSize = adjustedContainerSize(
                containerSize,
                keyboardHeight: keyboardHeight
            )
            let expandedHandleAreaHeight = usesVerticalBrowserControls
                ? Self.handleAreaHeight
                : max(proxy.safeAreaInsets.top - safeInsets.top, Self.navigationBarHeight)
            let layout = PostCommentsSheetLayout(
                safeInsets: safeInsets,
                containerSize: keyboardAdjustedContainerSize,
                commentsHorizontalInsets: (
                    usesVerticalBrowserControls ? 0 : proxy.safeAreaInsets.leading,
                    usesVerticalBrowserControls ? 0 : proxy.safeAreaInsets.trailing
                ),
                collapsedHeight: collapsedHeight,
                controlsHeight: controlsHeight,
                dragTranslation: presentation.dragTranslation,
                isExpanded: presentation.isExpanded,
                expandedCommentsTopInset: expandedCommentsTopInset(handleTopInset:)
            )
            // Keep the sheet's occluding surface at the full container height
            // while the inner comments viewport makes room for the keyboard.
            // Otherwise the browser underneath can become visible between the
            // sheet's new bottom edge and the keyboard during its animation.
            let sheetContainerSize = CGSize(
                width: layout.containerSize.width,
                height: presentation.isExpanded ? containerSize.height : layout.containerSize.height
            )
            let currentChromeAreaHeight = Self.handleAreaHeight
                + ((expandedHandleAreaHeight - Self.handleAreaHeight) * layout.expansionProgress)
            let showsExpandedPresentation = viewModel.post != nil
            let commentsBottomSafeInset = if presentation.isExpanded, keyboardHeight > 0 {
                0 as CGFloat
            } else {
                safeInsets.bottom
            }

            ZStack(alignment: .topLeading) {
                Color.clear.allowsHitTesting(false)

                sheetContent(
                    layout: layout,
                    isInteractiveMove: presentation.isInteractiveMove,
                    chromeAreaHeight: currentChromeAreaHeight,
                    showsExpandedPresentation: showsExpandedPresentation,
                    commentsBottomSafeInset: commentsBottomSafeInset
                )
                .frame(width: sheetContainerSize.width, height: sheetContainerSize.height, alignment: .top)
                .background(sheetShape(expansionProgress: layout.expansionProgress).fill(AppColors.background))
                .clipShape(sheetShape(expansionProgress: layout.expansionProgress))
                .shadow(
                    color: .black.opacity(0.12),
                    radius: 10,
                    x: 0,
                    y: -5
                )
                .offset(y: layout.alignedTop)

                if !AdaptiveBrowserControls.usesNativeStoryToolbar {
                    CollapsedBrowserControlsOverlay(
                        isVisible: presentation.showsCollapsedControls,
                        fallbackURL: fallbackURL,
                        onDismiss: onDismiss,
                        controller: browserController
                    )
                    .frame(width: layout.containerSize.width, alignment: .center)
                    .offset(y: layout.controlsTop)
                    .background(
                        GeometryReader { controlsProxy in
                            Color.clear.preference(
                                key: ControlsHeightPreferenceKey.self,
                                value: controlsProxy.size.height
                            )
                        }
                    )
                }
            }
            .frame(width: containerSize.width, height: containerSize.height, alignment: .topLeading)
            // Extend the sheet through the top and horizontal container
            // insets. The sheet also owns the keyboard adjustment below:
            // keeping the outer geometry stable prevents SwiftUI's keyboard
            // safe-area resize from being applied a second time while the
            // keyboard is animating in.
            .ignoresSafeArea(edges: usesVerticalBrowserControls ? [.top] : [.top, .leading, .trailing])
            .overlay {
                ExpandedCommentsTopDragHitArea(
                    isEnabled: showsExpandedPresentation && presentation.isExpanded,
                    hitAreaTop: layout.alignedTop,
                    hitAreaHeight: expandedTopDragHitAreaHeight(handleTopInset: layout.handleTopInset),
                    leadingPassthroughWidth: systemBackGestureEdgeWidth,
                    trailingPassthroughWidth: Self.expandedTopDragTrailingPassthroughWidth,
                    onTap: collapseSheet,
                    onDragChanged: { translation in
                        presentation.updateHandleDrag(translationHeight: max(0, translation.height))
                        toolbarGeometry.setBarTitleSuppressed(true)
                    },
                    onDragEnded: { translation, predictedTranslationHeight, velocity in
                        presentation.updateHandleDrag(
                            translationHeight: max(0, translation.height, predictedTranslationHeight)
                        )
                        guard presentation.canEndHandleDrag() else {
                            scheduleCollapsedUpvoteReenable()
                            return
                        }
                        settleSheet(
                            predictedTranslation: predictedTranslationHeight,
                            releaseVelocity: velocity,
                            layout.expandedTop,
                            layout.collapsedTop
                        )
                    },
                    onDragCancelled: {
                        animateSheet(WebViewAnimations.fast) {
                            presentation.cancelHandleDrag()
                        }
                        scheduleCollapsedUpvoteReenable()
                    }
                )
                .frame(width: 0, height: 0)
            }
            .animation(WebViewAnimations.fast, value: collapsedHeight)
            .onAppear {
                DispatchQueue.main.async { @MainActor in
                    // The comments page can be inserted inside a navigation
                    // transition. Keep the initial post header static and
                    // enable matched geometry only after that first frame;
                    // subsequent collapsed/expanded sheet changes still use
                    // the shared namespace for their intentional animation.
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        isPostHeaderMatchedGeometryEnabled = true
                    }
                    onMediaPlaybackSuspensionChange(presentation.isExpanded)
                    onCollapsedHeightChange(collapsedHeight)
                    updateBrowserObscuredBottomInset()
                }
            }
            .onChange(of: presentation.isExpanded) { _, isExpanded in
                DispatchQueue.main.async { @MainActor in
                    onMediaPlaybackSuspensionChange(isExpanded)
                }
            }
            .onPreferenceChange(CollapsedHeaderHeightPreferenceKey.self) { newHeight in
                DispatchQueue.main.async { @MainActor in
                    updateCollapsedHeight(newHeight)
                }
            }
            .onPreferenceChange(ControlsHeightPreferenceKey.self) { newHeight in
                DispatchQueue.main.async { @MainActor in
                    updateControlsHeight(newHeight)
                }
            }
            .onChange(of: controlsHeight) { _, _ in
                DispatchQueue.main.async { @MainActor in
                    updateBrowserObscuredBottomInset()
                }
            }
            .onReceive(
                NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)
            ) { notification in
                keyboardResizeAnimation = keyboardAnimation(from: notification)
                updateKeyboardHeight(keyboardHeight(for: notification))
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { notification in
                keyboardResizeAnimation = keyboardAnimation(from: notification)
                updateKeyboardHeight(0)
            }
        }
        .tint(AppColors.appTintColor)
        .onChange(of: usesVerticalBrowserControls) { _, _ in
            updateBrowserObscuredBottomInset()
        }
        .onChange(of: requestedExpanded) { _, shouldExpand in
            guard shouldExpand != isExpanded else { return }
            if shouldExpand {
                animateSheet { presentation.expand() }
            } else {
                collapseSheet()
            }
        }
        .onChange(of: isExpanded) { _, expanded in
            if requestedExpanded != expanded {
                requestedExpanded = expanded
            }
        }
    }

    private var isExpanded: Bool {
        presentation.isExpanded
    }

    private var isCollapsed: Bool {
        presentation.isCollapsed
    }

    private var handleAreaHeight: CGFloat {
        Self.handleAreaHeight
    }

    private func sheetShape(expansionProgress: CGFloat) -> UnevenRoundedRectangle {
        // Follow the same progress as the sheet's position during both drags
        // and animated settling. The Duo panel seals the web view at full height.
        let radius = usesVerticalBrowserControls
            ? Self.collapsedTopCornerRadius * (1 - min(max(expansionProgress, 0), 1))
            : Self.collapsedTopCornerRadius
        return UnevenRoundedRectangle(
            topLeadingRadius: radius,
            bottomLeadingRadius: 0,
            bottomTrailingRadius: 0,
            topTrailingRadius: radius
        )
    }

    private func sheetContent(
        layout: PostCommentsSheetLayout,
        isInteractiveMove: Bool,
        chromeAreaHeight: CGFloat,
        showsExpandedPresentation: Bool,
        commentsBottomSafeInset: CGFloat
    ) -> some View {
        ZStack(alignment: .top) {
            if showsExpandedPresentation {
                expandedCommentsView(
                    layout: layout,
                    showsPostHeader: true,
                    bottomSafeInset: commentsBottomSafeInset
                )
                .overlay {
                    if layout.contentFadeProgress < 0.01 {
                        Rectangle()
                            .fill(AppColors.background)
                            .allowsHitTesting(false)
                    } else if !isInteractiveMove, layout.contentFadeProgress < 1 {
                        Rectangle()
                            .fill(AppColors.background)
                            .opacity(1 - layout.contentFadeProgress)
                            .allowsHitTesting(false)
                    }
                }
                .allowsHitTesting(layout.contentFadeProgress >= 0.5)
                .accessibilityHidden(layout.contentFadeProgress < 0.5)
                .simultaneousGesture(
                    sheetDragGesture(expandedTop: layout.expandedTop, collapsedTop: layout.collapsedTop)
                )
            }

            VStack(spacing: 0) {
                Color.clear
                    .frame(height: Self.handleAreaHeight + layout.handleTopInset)

                collapsedHeader
                    .allowsHitTesting(true)
                    .simultaneousGesture(
                        sheetDragGesture(expandedTop: layout.expandedTop, collapsedTop: layout.collapsedTop)
                    )
            }
            .opacity(1 - layout.contentFadeProgress)
            .allowsHitTesting(layout.contentFadeProgress < 0.5)
            .accessibilityHidden(layout.contentFadeProgress >= 0.5)

            sheetHandle(
                layout: layout,
                chromeAreaHeight: chromeAreaHeight,
                toolbarGeometry: toolbarGeometry
            )
        }
    }

    private func expandedCommentsView(
        layout: PostCommentsSheetLayout,
        showsPostHeader: Bool,
        bottomSafeInset: CGFloat
    ) -> some View {
        let viewport = layout.commentsViewport

        return StableCommentsHost(
            navigationStore: navigationStore,
            usesVerticalBrowserControls: usesVerticalBrowserControls,
            postID: viewModel.postID,
            topContentInset: layout.expandedCommentsTopInset,
            showsPostHeader: showsPostHeader,
            scrollDisabled: !isExpanded || presentation.isInteractiveMove,
            viewModel: viewModel,
            votingViewModel: votingViewModel,
            postHeaderMatchedGeometryNamespace: postHeaderNamespace,
            isPostHeaderMatchedGeometryEnabled: isPostHeaderMatchedGeometryEnabled,
            isPostHeaderMatchedGeometrySource: isExpanded,
            titleVisibility: expandedTitleVisibility,
            toolbarGeometry: toolbarGeometry,
            showsToolbar: isExpanded,
            dragExpandedTop: layout.expandedTop,
            dragCollapsedTop: layout.collapsedTop,
            onPostLinkTap: collapseSheet,
            onTitleDragChanged: { value in
                presentation.updateExpandedToolbarDrag(
                    startX: value.startLocation.x,
                    translation: value.translation,
                    systemBackGestureEdgeWidth: systemBackGestureEdgeWidth
                )
                if presentation.isTrackingDrag {
                    toolbarGeometry.setBarTitleSuppressed(true)
                }
            },
            onTitleDragEnded: { value in
                guard presentation.canEndExpandedToolbarDrag() else {
                    scheduleCollapsedUpvoteReenable()
                    return
                }
                settleSheet(
                    predictedTranslation: value.predictedEndTranslation.height,
                    releaseVelocity: value.velocity.height,
                    layout.expandedTop,
                    layout.collapsedTop
                )
            }
        )
        .equatable()
        // The embedded sheet spans the full window, so its hosted comments
        // view does not inherit the system bottom safe area. Mirror that inset
        // here; when the keyboard is present, the viewport already ends at its
        // top edge and needs no additional spacing.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear
                .frame(height: bottomSafeInset)
                .allowsHitTesting(false)
        }
        .frame(width: viewport.width, height: viewport.height, alignment: .topLeading)
        .onScrollPhaseChange { oldPhase, newPhase, context in
            let offsetY = context.geometry.contentOffset.y + context.geometry.contentInsets.top
            DispatchQueue.main.async { @MainActor in
                presentation.updateScrollDragEligibility(
                    oldPhase: oldPhase,
                    newPhase: newPhase,
                    isAtRestingTop: offsetY <= 1
                )
            }
        }
        .offset(x: viewport.minX, y: viewport.minY)
        .frame(
            width: layout.containerSize.width,
            height: layout.containerSize.height,
            alignment: .topLeading
        )
        // The comments host sits above a live WKWebView. Keep this whole
        // viewport opaque during keyboard-safe layout changes so the WebView
        // cannot flash through before the inner scroll view redraws.
        .background(AppColors.background)
    }

    private var expandedChromeHeight: CGFloat {
        usesVerticalBrowserControls ? Self.handleAreaHeight : Self.navigationBarHeight
    }

    private func expandedCommentsTopInset(handleTopInset: CGFloat) -> CGFloat {
        handleTopInset + expandedChromeHeight + Self.expandedContentSpacing
    }

    private func expandedTopDragHitAreaHeight(handleTopInset: CGFloat) -> CGFloat {
        handleTopInset + expandedChromeHeight + Self.expandedContentSpacing
    }

    private func sheetHandle(
        layout: PostCommentsSheetLayout,
        chromeAreaHeight: CGFloat,
        toolbarGeometry: CommentsToolbarGeometry
    ) -> some View {
        let handleTopInset = layout.handleTopInset
        let titleProgress = titleChromeProgress(contentFadeProgress: layout.contentFadeProgress)
        let handleHitTargetHeight = handleTopInset > 0 ? Self.expandedHandleHitTargetHeight : Self.handleAreaHeight

        return ZStack(alignment: .top) {
            CommentsSheetTopChrome(
                post: viewModel.post,
                showThumbnails: viewModel.showThumbnails,
                titleProgress: titleProgress,
                morphProgress: layout.contentFadeProgress,
                isInteractiveMove: presentation.isInteractiveMove,
                isBarTitleSuppressed: toolbarGeometry.isBarTitleSuppressed,
                isBarTitleVisible: expandedTitleVisibility.isVisible,
                barTitleFrame: toolbarGeometry.barTitleFrame,
                containerWidth: layout.containerSize.width,
                handleTopInset: handleTopInset,
                chromeAreaHeight: chromeAreaHeight,
                handleWidth: Self.handleWidth,
                handleThickness: Self.handleThickness,
                navigationBarHeight: expandedChromeHeight
            )

            HStack {
                Spacer()

                Rectangle()
                    .fill(.background.opacity(0.001))
                    .frame(width: Self.expandedHandleHitTargetWidth, height: handleHitTargetHeight)
                    .contentShape(Rectangle())
                    .highPriorityGesture(
                        handleDragGesture(
                            expandedTop: layout.expandedTop,
                            collapsedTop: layout.collapsedTop
                        )
                    )
                    .allowsHitTesting(titleProgress <= 0.5)
                    .accessibilityElement()
                    .accessibilityLabel("Comments sheet handle")
                    .accessibilityIdentifier(AccessibilityIdentifier.Browser.commentsSheetHandle)
                    .accessibilityHidden(titleProgress > 0.5)

                Spacer()
            }
            .padding(.top, handleTopInset)
        }
        .frame(maxWidth: .infinity)
        .frame(height: expandedChromeHeight + handleTopInset, alignment: .top)
    }

    private func titleChromeProgress(contentFadeProgress: CGFloat) -> CGFloat {
        guard expandedTitleVisibility.isVisible else { return 0 }
        return min(max(contentFadeProgress, 0), 1)
    }

    private var collapsedHeader: some View {
        collapsedHeaderView(onExpand: {
            animateSheet {
                presentation.expand()
                // The collapsed header expands the sheet directly, bypassing
                // settleSheet(), so return title ownership to the system bar.
                toolbarGeometry.setBarTitleSuppressed(false)
            }
        })
        .background(
            GeometryReader { proxy in
                Color.clear.preference(key: CollapsedHeaderHeightPreferenceKey.self, value: proxy.size.height)
            }
        )
    }

    @ViewBuilder
    private func collapsedHeaderView(onExpand: @escaping () -> Void) -> some View {
        if let post = viewModel.post {
            CollapsedPostHeaderView(
                post: post,
                votingState: votingViewModel.votingState(for: post),
                isLoading: viewModel.isLoading,
                onUpvote: { handleCollapsedUpvote(for: post) },
                onExpand: onExpand,
                disablesUpvote: presentation.suppressesCollapsedUpvote,
                matchedGeometryNamespace: postHeaderNamespace,
                isMatchedGeometrySource: isCollapsed
            )
        } else {
            CollapsedPostHeaderLoadingView()
        }
    }

    private func handleCollapsedUpvote(for post: Post) {
        guard !presentation.suppressesCollapsedUpvote else { return }
        let state = votingViewModel.votingState(for: post)
        guard !state.isVoting else { return }
        let canUpvote = state.canVote && !state.isUpvoted
        let canUnvote = state.canUnvote && state.isUpvoted
        guard canUpvote || canUnvote else { return }

        Task {
            var updatedPost = post
            if updatedPost.upvoted {
                await votingViewModel.unvote(post: &updatedPost)
            } else {
                await votingViewModel.upvote(post: &updatedPost)
            }
            await MainActor.run {
                viewModel.applyPostVoteOutcome(from: updatedPost)
            }
        }
    }

    private func animateSheet(_ animation: Animation = WebViewAnimations.panel, _ updates: () -> Void) {
        withAnimation(animation) {
            updates()
        }
    }

    private func collapseSheet() {
        guard isExpanded else { return }
        animateSheet {
            presentation.collapse()
            toolbarGeometry.setBarTitleSuppressed(true)
        }
    }
}

private extension PostCommentsSheet {
    private func updateCollapsedHeight(_ newValue: CGFloat) {
        let updated = ceil(newValue)
        guard updated.isFinite, updated > 0 else { return }
        let totalHeight = updated + handleAreaHeight
        guard abs(totalHeight - collapsedHeight) > 0.5 else { return }
        collapsedHeight = totalHeight
        onCollapsedHeightChange(totalHeight)
    }

    private func updateControlsHeight(_ newValue: CGFloat) {
        let updated = ceil(newValue)
        guard updated.isFinite, updated > 0 else { return }
        guard abs(updated - controlsHeight) > 0.5 else { return }
        controlsHeight = updated
    }

    private func updateBrowserObscuredBottomInset() {
        onBrowserObscuredBottomInsetChange(
            usesVerticalBrowserControls
                ? collapsedHeight
                : PostCommentsSheetMetrics.browserObscuredBottomInset(controlsHeight: controlsHeight)
        )
    }

    private func adjustedContainerSize(_ containerSize: CGSize, keyboardHeight: CGFloat) -> CGSize {
        guard isExpanded, keyboardHeight > 0 else { return containerSize }
        return CGSize(
            width: containerSize.width,
            height: max(containerSize.height - keyboardHeight, 0)
        )
    }

    private func keyboardHeight(for notification: Notification) -> CGFloat {
        guard let keyboardFrame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else {
            return 0
        }

        let window = PresentationContextProvider.shared.keyWindow
        let frameInWindow = window?.convert(keyboardFrame, from: nil) ?? keyboardFrame
        let windowBottom = window?.bounds.maxY ?? keyboardFrame.maxY
        return max(0, windowBottom - frameInWindow.minY)
    }

    private func keyboardAnimation(from notification: Notification) -> Animation {
        if reduceMotion {
            return .easeInOut(duration: 0.1)
        }
        // Mirror ComposerMotion.animation so the composer capsule grows on
        // the same curve the viewport rides, keeping it visually glued to
        // the keyboard's leading edge throughout the slide.
        return .easeInOut(duration: 0.25)
    }

    private func updateKeyboardHeight(_ newHeight: CGFloat) {
        let resolvedHeight = newHeight.isFinite ? max(newHeight, 0) : 0
        guard abs(keyboardHeight - resolvedHeight) > 0.5 else { return }
        // Animate the resize so the comments viewport (and the floating
        // composer with it) tracks the keyboard slide instead of jumping to
        // its final height in a single frame and masking the morph.
        withAnimation(keyboardResizeAnimation) {
            keyboardHeight = resolvedHeight
        }
    }

    private func resolvedSafeAreaInsets(for proxy: GeometryProxy) -> UIEdgeInsets {
        if let insets = PresentationContextProvider.shared.keyWindow?.safeAreaInsets {
            return insets
        }
        let insets = proxy.safeAreaInsets
        if insets.top != 0 || insets.leading != 0 || insets.bottom != 0 || insets.trailing != 0 {
            return UIEdgeInsets(
                top: insets.top,
                left: insets.leading,
                bottom: insets.bottom,
                right: insets.trailing
            )
        }
        return .zero
    }

    private func resolvedContainerSize(for proxy: GeometryProxy) -> CGSize {
        let size = proxy.size
        let insets = proxy.safeAreaInsets
        if usesVerticalBrowserControls {
            return CGSize(width: size.width, height: size.height + insets.top + insets.bottom)
        }
        let fullSize = CGSize(
            width: size.width + insets.leading + insets.trailing,
            height: size.height + insets.top + insets.bottom
        )
        if fullSize.width > 0, fullSize.height > 0 {
            return fullSize
        }
        return PresentationContextProvider.shared.keyWindow?.bounds.size ?? fullSize
    }

    private func sheetDragGesture(expandedTop: CGFloat, collapsedTop: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { value in
                presentation.updateSheetDrag(
                    startX: value.startLocation.x,
                    translation: value.translation,
                    systemBackGestureEdgeWidth: systemBackGestureEdgeWidth
                )
                if presentation.isInteractiveMove {
                    toolbarGeometry.setBarTitleSuppressed(true)
                }
            }
            .onEnded { value in
                guard presentation.canEndSheetDrag(
                    startX: value.startLocation.x,
                    systemBackGestureEdgeWidth: systemBackGestureEdgeWidth
                ) else {
                    scheduleCollapsedUpvoteReenable()
                    return
                }
                settleSheet(
                    predictedTranslation: value.predictedEndTranslation.height,
                    releaseVelocity: value.velocity.height,
                    expandedTop,
                    collapsedTop
                )
            }
    }

    private func handleDragGesture(expandedTop: CGFloat, collapsedTop: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                presentation.updateHandleDrag(translationHeight: value.translation.height)
                toolbarGeometry.setBarTitleSuppressed(true)
            }
            .onEnded { value in
                if !presentation.canEndHandleDrag() {
                    let endTranslation = value.translation.height > 0
                        ? value.translation.height
                        : value.predictedEndTranslation.height
                    presentation.updateHandleDrag(translationHeight: endTranslation)
                }
                guard presentation.canEndHandleDrag() else {
                    scheduleCollapsedUpvoteReenable()
                    return
                }
                settleSheet(
                    predictedTranslation: value.predictedEndTranslation.height,
                    releaseVelocity: value.velocity.height,
                    expandedTop,
                    collapsedTop
                )
            }
    }

    private var systemBackGestureEdgeWidth: CGFloat {
        let leadingInset = PresentationContextProvider.shared.keyWindow?.safeAreaInsets.left ?? 0
        return leadingInset + 56
    }

    private func settleSheet(
        predictedTranslation: CGFloat,
        releaseVelocity: CGFloat,
        _ expandedTop: CGFloat,
        _ collapsedTop: CGFloat
    ) {
        // Hand the sheet to the settle animation at the finger's release
        // velocity so the gesture and animation velocities match at the
        // handoff; a flick keeps flying while a slow release glides.
        let baseTop = presentation.isExpanded ? expandedTop : collapsedTop
        let releaseTop = min(max(baseTop + presentation.dragTranslation, expandedTop), collapsedTop)
        let targetTop = presentation.targetState(
            forPredictedTranslation: predictedTranslation,
            expandedTop: expandedTop,
            collapsedTop: collapsedTop
        ) == .expanded ? expandedTop : collapsedTop
        withAnimation(Animation(SheetSettleAnimation(
            velocity: releaseVelocity,
            distance: targetTop - releaseTop
        ))) {
            presentation.settle(
                predictedTranslation: predictedTranslation,
                expandedTop: expandedTop,
                collapsedTop: collapsedTop
            )
            // Once settled expanded the real bar title owns the top again;
            // while collapsed the bar is hidden anyway.
            toolbarGeometry.setBarTitleSuppressed(!presentation.isExpanded)
        }
        scheduleCollapsedUpvoteReenable()
    }

    private func scheduleCollapsedUpvoteReenable() {
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.sheetAnimationDuration) {
            presentation.finishUpvoteSuppressionIfIdle()
        }
    }
}

// SwiftUI toolbar items can sit above the sheet content, so this installs a
// transparent window hit area that handles the title zone while leaving the
// leading and trailing toolbar button zones tappable.
private struct ExpandedCommentsTopDragHitArea: UIViewRepresentable {
    let isEnabled: Bool
    let hitAreaTop: CGFloat
    let hitAreaHeight: CGFloat
    let leadingPassthroughWidth: CGFloat
    let trailingPassthroughWidth: CGFloat
    let onTap: () -> Void
    let onDragChanged: (_ translation: CGSize) -> Void
    let onDragEnded: (_ translation: CGSize, _ predictedTranslationHeight: CGFloat, _ velocity: CGFloat) -> Void
    let onDragCancelled: () -> Void

    func makeUIView(context: Context) -> WindowAttachmentObserverView {
        let view = WindowAttachmentObserverView()
        view.isUserInteractionEnabled = false
        view.onWindowChange = { [weak coordinator = context.coordinator] window in
            coordinator?.attach(to: window)
        }
        return view
    }

    func updateUIView(_ uiView: WindowAttachmentObserverView, context: Context) {
        context.coordinator.update(self)
        context.coordinator.attach(to: uiView.window)
    }

    static func dismantleUIView(_ uiView: WindowAttachmentObserverView, coordinator: Coordinator) {
        coordinator.detach()
        uiView.onWindowChange = nil
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private var recognizer: UIPanGestureRecognizer?
        private var tapRecognizer: UITapGestureRecognizer?
        private weak var installedWindow: UIWindow?
        private weak var hitAreaView: WindowTopDragHitAreaView?
        private var configuration: ExpandedCommentsTopDragHitArea
        private var hasActiveDrag = false

        init(_ configuration: ExpandedCommentsTopDragHitArea) {
            self.configuration = configuration
            super.init()
        }

        func update(_ configuration: ExpandedCommentsTopDragHitArea) {
            self.configuration = configuration
            updateHitAreaConfiguration()
        }

        func attach(to window: UIWindow?) {
            guard installedWindow !== window else { return }
            detach()
            guard let window else { return }

            let hitAreaView = WindowTopDragHitAreaView()
            hitAreaView.backgroundColor = .clear
            hitAreaView.frame = window.bounds
            hitAreaView.autoresizingMask = [.flexibleWidth, .flexibleHeight]

            let recognizer = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
            recognizer.cancelsTouchesInView = false
            recognizer.delaysTouchesBegan = false
            recognizer.delaysTouchesEnded = false
            recognizer.delegate = self
            hitAreaView.addGestureRecognizer(recognizer)

            let tapRecognizer = UITapGestureRecognizer(target: self, action: #selector(handleTap))
            tapRecognizer.cancelsTouchesInView = false
            hitAreaView.addGestureRecognizer(tapRecognizer)
            window.addSubview(hitAreaView)

            installedWindow = window
            self.hitAreaView = hitAreaView
            self.recognizer = recognizer
            self.tapRecognizer = tapRecognizer
            updateHitAreaConfiguration()
        }

        func detach() {
            hitAreaView?.removeFromSuperview()
            recognizer = nil
            tapRecognizer = nil
            installedWindow = nil
            hitAreaView = nil
            hasActiveDrag = false
        }

        private func updateHitAreaConfiguration() {
            recognizer?.isEnabled = configuration.isEnabled
            tapRecognizer?.isEnabled = configuration.isEnabled
            hitAreaView?.isDragHitTestingEnabled = configuration.isEnabled
            hitAreaView?.hitAreaTop = configuration.hitAreaTop
            hitAreaView?.hitAreaHeight = configuration.hitAreaHeight
            hitAreaView?.leadingPassthroughWidth = configuration.leadingPassthroughWidth
            hitAreaView?.trailingPassthroughWidth = configuration.trailingPassthroughWidth
            if let installedWindow, let hitAreaView {
                hitAreaView.frame = installedWindow.bounds
                installedWindow.bringSubviewToFront(hitAreaView)
            }
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard configuration.isEnabled,
                  let pan = gestureRecognizer as? UIPanGestureRecognizer,
                  let view = gestureRecognizer.view
            else { return false }

            let velocity = pan.velocity(in: view)
            let verticalMovement = abs(velocity.y)
            let horizontalMovement = abs(velocity.x)
            let isMostlyVertical = verticalMovement > horizontalMovement * PostCommentsSheetMetrics.verticalDragBias
            return velocity.y > 0 && isMostlyVertical
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }

        @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
            guard let view = recognizer.view else { return }

            switch recognizer.state {
            case .began:
                hasActiveDrag = true
                configuration.onDragChanged(.zero)

            case .changed:
                guard hasActiveDrag else { return }
                configuration.onDragChanged(recognizer.translation(in: view).size)

            case .ended:
                guard hasActiveDrag else { return }
                let translation = recognizer.translation(in: view)
                let velocity = recognizer.velocity(in: view)
                let predictedTranslationHeight = translation.y + (velocity.y * 0.2)
                configuration.onDragEnded(
                    translation.size,
                    max(translation.y, predictedTranslationHeight),
                    velocity.y
                )
                hasActiveDrag = false

            case .cancelled, .failed:
                guard hasActiveDrag else { return }
                configuration.onDragCancelled()
                hasActiveDrag = false

            default:
                break
            }
        }

        @objc private func handleTap() {
            configuration.onTap()
        }
    }
}

private final class WindowAttachmentObserverView: UIView {
    var onWindowChange: ((UIWindow?) -> Void)?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        onWindowChange?(window)
    }
}

private final class WindowTopDragHitAreaView: UIView {
    var isDragHitTestingEnabled = false
    var hitAreaTop: CGFloat = 0
    var hitAreaHeight: CGFloat = 0
    var leadingPassthroughWidth: CGFloat = 0
    var trailingPassthroughWidth: CGFloat = 0

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard isDragHitTestingEnabled else { return false }
        let trailingStart = bounds.width - trailingPassthroughWidth
        return point.y >= hitAreaTop
            && point.y <= hitAreaTop + hitAreaHeight
            && point.x > leadingPassthroughWidth
            && point.x < trailingStart
    }
}

private extension CGPoint {
    var size: CGSize {
        CGSize(width: x, height: y)
    }
}
