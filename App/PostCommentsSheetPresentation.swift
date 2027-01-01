import CoreGraphics
import SwiftUI
import UIKit

enum SheetState {
    case collapsed
    case expanded
}

enum PostCommentsSheetMetrics {
    static let initialCollapsedHeight: CGFloat = 150
    static let collapsedTopCornerRadius: CGFloat = 24
    static let collapsedBrowserControlsHeight: CGFloat = 44
    static let collapsedBrowserControlsSpacing: CGFloat = 12
    static let collapsedBrowserControlsMargin: CGFloat = 24
    static let handleAreaHeight: CGFloat = 22
    static let expandedContentSpacing: CGFloat = 8
    static let verticalDragBias: CGFloat = 1.2

    static var collapsedBrowserBottomInset: CGFloat {
        collapsedBrowserControlsHeight
            + collapsedBrowserControlsSpacing
            + collapsedBrowserControlsMargin
    }

    static func browserObscuredBottomInset(controlsHeight: CGFloat) -> CGFloat {
        max(controlsHeight, collapsedBrowserControlsHeight)
            + collapsedBrowserControlsSpacing
            + collapsedBrowserControlsMargin
    }
}

struct PostCommentsSheetPresentation {
    private(set) var sheetState: SheetState
    private(set) var showsExpandedToolbar: Bool
    var dragTranslation: CGFloat = 0
    var isTrackingDrag = false
    var dragStartAllowsSheetDrag = false
    var scrollDragStartedFromSettledTop = false
    var isHandleDragActive = false
    var suppressesCollapsedUpvote = false

    var isExpanded: Bool {
        sheetState == .expanded
    }

    var isCollapsed: Bool {
        !isExpanded
    }

    var isInteractiveMove: Bool {
        isTrackingDrag || isHandleDragActive
    }

    var showsCollapsedControls: Bool {
        isCollapsed && !isInteractiveMove
    }

    init(sheetState: SheetState) {
        self.sheetState = sheetState
        showsExpandedToolbar = sheetState == .expanded
    }

    mutating func updateScrollDragEligibility(
        oldPhase: ScrollPhase,
        newPhase: ScrollPhase,
        isAtRestingTop: Bool
    ) {
        switch (oldPhase, newPhase) {
        case (.idle, .tracking), (.idle, .interacting):
            scrollDragStartedFromSettledTop = isAtRestingTop
        case (_, .interacting):
            break
        default:
            scrollDragStartedFromSettledTop = false
        }
    }

    mutating func updateSheetDrag(
        startX: CGFloat,
        translation: CGSize,
        systemBackGestureEdgeWidth: CGFloat
    ) {
        guard !isHandleDragActive else { return }
        guard startX > systemBackGestureEdgeWidth else { return }

        let verticalMovement = abs(translation.height)
        let horizontalMovement = abs(translation.width)
        let isMostlyVertical = verticalMovement > horizontalMovement * PostCommentsSheetMetrics.verticalDragBias

        if !isTrackingDrag {
            let startsSheetDrag = (isCollapsed && isMostlyVertical)
                || (isExpanded && scrollDragStartedFromSettledTop && isMostlyVertical && translation.height > 0)
            guard startsSheetDrag else { return }
            dragStartAllowsSheetDrag = true
            isTrackingDrag = true
            suppressesCollapsedUpvote = true
        }

        guard dragStartAllowsSheetDrag else { return }
        dragTranslation = isExpanded ? max(0, translation.height) : translation.height
    }

    mutating func canEndSheetDrag(
        startX: CGFloat,
        systemBackGestureEdgeWidth: CGFloat
    ) -> Bool {
        guard !isHandleDragActive else { return false }
        guard startX > systemBackGestureEdgeWidth, dragStartAllowsSheetDrag else {
            resetDragTracking()
            return false
        }
        return true
    }

    mutating func updateHandleDrag(translationHeight: CGFloat) {
        if !isHandleDragActive {
            suppressesCollapsedUpvote = true
        }
        isHandleDragActive = true
        dragTranslation = translationHeight
    }

    mutating func updateExpandedToolbarDrag(
        startX: CGFloat,
        translation: CGSize,
        systemBackGestureEdgeWidth: CGFloat
    ) {
        guard isExpanded, !isHandleDragActive else { return }
        guard startX > systemBackGestureEdgeWidth else { return }

        if !isTrackingDrag {
            guard translation.height > abs(translation.width) * PostCommentsSheetMetrics.verticalDragBias else {
                return
            }
            isTrackingDrag = true
            dragStartAllowsSheetDrag = true
            suppressesCollapsedUpvote = true
        }
        dragTranslation = max(0, translation.height)
    }

    mutating func canEndExpandedToolbarDrag() -> Bool {
        guard isTrackingDrag, dragStartAllowsSheetDrag else {
            resetDragTracking()
            return false
        }
        return true
    }

    func release(
        prediction: CGFloat,
        velocity: CGFloat,
        expandedTop: CGFloat,
        collapsedTop: CGFloat
    ) -> SheetMotion {
        let baseTop = isExpanded ? expandedTop : collapsedTop
        let midpoint = (expandedTop + collapsedTop) / 2
        let target: SheetState = baseTop + prediction <= midpoint ? .expanded : .collapsed
        // Prediction chooses the destination. The spring starts where the finger actually left the sheet.
        let releaseTop = min(max(baseTop + dragTranslation, expandedTop), collapsedTop)
        let targetTop = target == .expanded ? expandedTop : collapsedTop
        return SheetMotion(target: target, velocity: velocity, distance: targetTop - releaseTop)
    }

    mutating func settle(at target: SheetState) {
        sheetState = target
        // Building the navigation bar at release can stall the spring's first frames.
        // Keep the existing bar through an aborted pull and hide it as we close.
        if isCollapsed { showsExpandedToolbar = false }
        resetDragTracking()
        scrollDragStartedFromSettledTop = false
        isHandleDragActive = false
    }

    mutating func resetDragTracking() {
        isTrackingDrag = false
        dragStartAllowsSheetDrag = false
        dragTranslation = 0
    }

    mutating func finishSettling(at target: SheetState) {
        guard sheetState == target, !isInteractiveMove else { return }
        showsExpandedToolbar = isExpanded
        suppressesCollapsedUpvote = false
    }
}

struct PostCommentsSheetLayout {
    let containerSize: CGSize
    let commentsViewport: CGRect
    let expandedTop: CGFloat
    let collapsedTop: CGFloat
    let alignedTop: CGFloat
    let controlsTop: CGFloat
    let expansionProgress: CGFloat
    let handleTopInset: CGFloat
    let handleCenterY: CGFloat
    let expandedCommentsTopInset: CGFloat

    init(
        safeInsets: UIEdgeInsets,
        containerSize: CGSize,
        commentsHorizontalInsets: (leading: CGFloat, trailing: CGFloat),
        collapsedHeight: CGFloat,
        controlsHeight: CGFloat,
        dragTranslation: CGFloat,
        isExpanded: Bool,
        expandedChromeHeight: CGFloat
    ) {
        self.containerSize = containerSize
        commentsViewport = CGRect(
            x: commentsHorizontalInsets.leading,
            y: 0,
            width: max(
                containerSize.width - commentsHorizontalInsets.leading - commentsHorizontalInsets.trailing,
                0
            ),
            height: containerSize.height
        )
        expandedTop = 0
        collapsedTop = max(containerSize.height - (collapsedHeight + safeInsets.bottom), expandedTop)

        let baseTop = isExpanded ? expandedTop : collapsedTop
        let proposedTop = baseTop + dragTranslation
        alignedTop = min(max(proposedTop, expandedTop), collapsedTop)

        let controlsOffset = max(controlsHeight, PostCommentsSheetMetrics.collapsedBrowserControlsHeight)
            + PostCommentsSheetMetrics.collapsedBrowserControlsSpacing
        controlsTop = collapsedTop - controlsOffset

        if collapsedTop > expandedTop {
            expansionProgress = 1 - ((alignedTop - expandedTop) / (collapsedTop - expandedTop))
        } else {
            expansionProgress = isExpanded ? 1 : 0
        }

        // The navigation bar changes the proxy's safe area as it appears.
        // Interpolate between fixed centers so the handle never jumps ahead.
        let collapsedCenter = PostCommentsSheetMetrics.handleAreaHeight / 2
        let expandedCenter = safeInsets.top + expandedChromeHeight / 2
        handleCenterY = collapsedCenter + (expandedCenter - collapsedCenter) * expansionProgress
        handleTopInset = safeInsets.top * expansionProgress
        expandedCommentsTopInset = safeInsets.top + expandedChromeHeight
            + PostCommentsSheetMetrics.expandedContentSpacing
    }
}

struct SheetMotion {
    static let spring = Spring.smooth(duration: 0.32)

    let target: SheetState
    let initialVelocity: Double

    init(target: SheetState, velocity: CGFloat = 0, distance: CGFloat = 0) {
        self.target = target
        // A critically damped spring overshoots if it starts faster than its
        // natural frequency in units of the remaining distance per second.
        let limit = sqrt(Self.spring.stiffness / Self.spring.mass)
        let normalized = abs(distance) > 0.5 ? velocity / distance : 0
        initialVelocity = normalized.isFinite ? min(max(normalized, 0), limit) : 0
    }

    func animation(reduceMotion: Bool) -> Animation? {
        guard !reduceMotion else { return nil }
        return .interpolatingSpring(Self.spring, initialVelocity: initialVelocity)
    }
}
