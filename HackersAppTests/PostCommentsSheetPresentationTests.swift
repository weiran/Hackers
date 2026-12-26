import CoreGraphics
@testable import Hackers
import SwiftUI
import Testing
import UIKit

@Suite("PostCommentsSheetPresentation Tests")
struct PostCommentsSheetPresentationTests {
    @Test("Sheet drag ignores edge back-gesture zone and mostly-horizontal movement")
    func sheetDragEligibilityRespectsEdgeAndVerticalBias() {
        var presentation = PostCommentsSheetPresentation(sheetState: .collapsed)

        presentation.updateSheetDrag(
            startX: 12,
            translation: CGSize(width: 0, height: -80),
            systemBackGestureEdgeWidth: 24
        )
        #expect(!presentation.isTrackingDrag)
        #expect(presentation.dragTranslation == 0)

        presentation.updateSheetDrag(
            startX: 100,
            translation: CGSize(width: 60, height: -50),
            systemBackGestureEdgeWidth: 24
        )
        #expect(!presentation.isTrackingDrag)

        presentation.updateSheetDrag(
            startX: 100,
            translation: CGSize(width: 10, height: -80),
            systemBackGestureEdgeWidth: 24
        )
        #expect(presentation.isTrackingDrag)
        #expect(presentation.dragTranslation == -80)
        #expect(presentation.suppressesCollapsedUpvote)
        #expect(!presentation.showsCollapsedControls)
    }

    @Test("Expanded sheet drag requires scroll drag started from resting top and clamps downward")
    func expandedSheetDragRequiresRestingTop() {
        var presentation = PostCommentsSheetPresentation(sheetState: .expanded)

        presentation.updateScrollDragEligibility(oldPhase: .idle, newPhase: .tracking, isAtRestingTop: false)
        presentation.updateSheetDrag(
            startX: 100,
            translation: CGSize(width: 0, height: 90),
            systemBackGestureEdgeWidth: 24
        )
        #expect(!presentation.isTrackingDrag)

        presentation.updateScrollDragEligibility(oldPhase: .idle, newPhase: .tracking, isAtRestingTop: true)
        presentation.updateSheetDrag(
            startX: 100,
            translation: CGSize(width: 0, height: -40),
            systemBackGestureEdgeWidth: 24
        )
        #expect(!presentation.isTrackingDrag)

        presentation.updateSheetDrag(
            startX: 100,
            translation: CGSize(width: 0, height: 90),
            systemBackGestureEdgeWidth: 24
        )
        #expect(presentation.isTrackingDrag)
        #expect(presentation.dragTranslation == 90)

        // Upward reversal during expanded drag clamps at zero.
        presentation.updateSheetDrag(
            startX: 100,
            translation: CGSize(width: 0, height: -20),
            systemBackGestureEdgeWidth: 24
        )
        #expect(presentation.dragTranslation == 0)
    }

    @Test("Handle drag, cancel, and upvote suppression lifecycle")
    func handleDragAndUpvoteSuppression() {
        var presentation = PostCommentsSheetPresentation(sheetState: .collapsed)
        #expect(presentation.showsCollapsedControls)

        presentation.updateHandleDrag(translationHeight: -120)
        #expect(presentation.isHandleDragActive)
        let canEndHandle = presentation.canEndHandleDrag()
        #expect(canEndHandle)
        #expect(presentation.suppressesCollapsedUpvote)
        #expect(!presentation.showsCollapsedControls)

        // While active, finishing upvote suppression does not clear the flag.
        presentation.finishUpvoteSuppressionIfIdle()
        #expect(presentation.suppressesCollapsedUpvote)

        presentation.cancelHandleDrag()
        #expect(!presentation.isHandleDragActive)
        #expect(presentation.dragTranslation == 0)

        presentation.finishUpvoteSuppressionIfIdle()
        #expect(!presentation.suppressesCollapsedUpvote)
        #expect(presentation.showsCollapsedControls)
    }

    @Test("Expanded toolbar downward drag settles based on midpoint prediction")
    func expandedToolbarDragAndMidpointSettle() {
        var presentation = PostCommentsSheetPresentation(sheetState: .expanded)
        presentation.updateExpandedToolbarDrag(
            startX: 120,
            translation: CGSize(width: 5, height: 140),
            systemBackGestureEdgeWidth: 24
        )
        let canEndToolbar = presentation.canEndExpandedToolbarDrag()
        #expect(canEndToolbar)

        #expect(
            presentation.targetState(forPredictedTranslation: 350, expandedTop: 0, collapsedTop: 600) == .collapsed
        )
        #expect(
            presentation.targetState(forPredictedTranslation: 250, expandedTop: 0, collapsedTop: 600) == .expanded
        )

        presentation.settle(predictedTranslation: 350, expandedTop: 0, collapsedTop: 600)
        #expect(presentation.isCollapsed)
        #expect(presentation.dragTranslation == 0)
        #expect(!presentation.isInteractiveMove)
    }

    @Test("PostCommentsSheetLayout computes clamped positions, insets, and expansion progress")
    func sheetLayoutComputesMetricsAndClampsBounds() {
        let collapsed = PostCommentsSheetLayout(
            safeInsets: UIEdgeInsets(top: 59, left: 0, bottom: 34, right: 0),
            containerSize: CGSize(width: 393, height: 852),
            commentsHorizontalInsets: (leading: 0, trailing: 0),
            collapsedHeight: 150,
            controlsHeight: 44,
            dragTranslation: 200,
            isExpanded: false,
            expandedCommentsTopInset: { $0 + 22 }
        )
        #expect(collapsed.expandedTop == 0)
        #expect(abs(collapsed.collapsedTop - 668) < 0.001)
        #expect(abs(collapsed.alignedTop - 668) < 0.001)
        #expect(collapsed.expansionProgress == 0)
        #expect(collapsed.handleTopInset == 0)
        #expect(collapsed.expandedCommentsTopInset == 81)

        let expanded = PostCommentsSheetLayout(
            safeInsets: UIEdgeInsets(top: 59, left: 0, bottom: 34, right: 0),
            containerSize: CGSize(width: 393, height: 852),
            commentsHorizontalInsets: (leading: 16, trailing: 16),
            collapsedHeight: 150,
            controlsHeight: 50,
            dragTranslation: -50,
            isExpanded: true,
            expandedCommentsTopInset: { $0 + 22 }
        )
        #expect(expanded.alignedTop == 0)
        #expect(expanded.expansionProgress == 1)
        #expect(expanded.handleTopInset == 59)
        #expect(expanded.commentsViewport == CGRect(x: 16, y: 0, width: 361, height: 852))
    }

    @Test("SheetSettleAnimation progress stays monotonic and bounded without overshoot")
    func settleAnimationProgressStaysBounded() {
        let stiffness = SheetSettleAnimation.defaultStiffness
        #expect(SheetSettleAnimation.progress(at: 0, stiffness: stiffness, initialVelocity: 0) == 0)

        let zeroVelocityMid = SheetSettleAnimation.progress(at: 0.05, stiffness: stiffness, initialVelocity: 0)
        let maxVelocityMid = SheetSettleAnimation.progress(at: 0.05, stiffness: stiffness, initialVelocity: stiffness)
        #expect(zeroVelocityMid > 0 && zeroVelocityMid < 1)
        #expect(maxVelocityMid > zeroVelocityMid)
        #expect(maxVelocityMid <= 1)

        let nearEnd = SheetSettleAnimation.progress(
            at: SheetSettleAnimation.maximumDuration,
            stiffness: stiffness,
            initialVelocity: stiffness
        )
        #expect(nearEnd > 0.99 && nearEnd <= 1.0)
    }
}
