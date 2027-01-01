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
        #expect(presentation.suppressesCollapsedUpvote)
        #expect(!presentation.showsCollapsedControls)

        // While active, finishing upvote suppression does not clear the flag.
        presentation.finishSettling(at: .collapsed)
        #expect(presentation.suppressesCollapsedUpvote)

        presentation.settle(at: presentation.sheetState)
        #expect(!presentation.isHandleDragActive)
        #expect(presentation.dragTranslation == 0)

        presentation.finishSettling(at: .collapsed)
        #expect(!presentation.suppressesCollapsedUpvote)
        #expect(presentation.showsCollapsedControls)
    }

    @Test("The comments toolbar appears after opening and stays put during a cancelled pull")
    func toolbarFollowsSettledPresentation() {
        var sheet = PostCommentsSheetPresentation(sheetState: .collapsed)
        #expect(!sheet.showsExpandedToolbar)
        sheet.updateHandleDrag(translationHeight: -400)
        sheet.settle(at: .expanded)
        #expect(!sheet.showsExpandedToolbar)
        sheet.finishSettling(at: .expanded)
        #expect(sheet.showsExpandedToolbar)
        sheet.updateHandleDrag(translationHeight: 50)
        #expect(sheet.showsExpandedToolbar)
        sheet.settle(at: .expanded)
        #expect(sheet.showsExpandedToolbar)
        sheet.settle(at: .collapsed)
        #expect(!sheet.showsExpandedToolbar)
        sheet.finishSettling(at: .collapsed)
        #expect(!sheet.showsExpandedToolbar)
    }

    @Test("Finishing an interrupted close cannot advance the next opening")
    func interruptedCloseDoesNotRestoreControls() {
        var sheet = PostCommentsSheetPresentation(sheetState: .expanded)
        #expect(sheet.showsExpandedToolbar)
        sheet.updateHandleDrag(translationHeight: 480)
        sheet.settle(at: .collapsed)
        sheet.settle(at: .expanded)
        sheet.finishSettling(at: .collapsed)
        #expect(!sheet.showsExpandedToolbar)
        #expect(sheet.suppressesCollapsedUpvote)
        sheet.finishSettling(at: .expanded)
        #expect(sheet.showsExpandedToolbar)
        #expect(!sheet.suppressesCollapsedUpvote)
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
            presentation.release(prediction: 350, velocity: 0, expandedTop: 0, collapsedTop: 600).target == .collapsed
        )
        #expect(
            presentation.release(prediction: 250, velocity: 0, expandedTop: 0, collapsedTop: 600).target == .expanded
        )

        presentation.settle(at: .collapsed)
        #expect(presentation.isCollapsed)
        #expect(presentation.dragTranslation == 0)
        #expect(!presentation.isInteractiveMove)
    }

    @Test("Short pulls return to the starting end, while a flick can cross the midpoint")
    func shortPullAndFlick() {
        for start in [SheetState.collapsed, .expanded] {
            let direction: CGFloat = start == .collapsed ? -1 : 1
            var sheet = PostCommentsSheetPresentation(sheetState: start)
            sheet.updateHandleDrag(translationHeight: direction * 100)
            let pull = sheet.release(
                prediction: direction * 130,
                velocity: direction * 150,
                expandedTop: 0,
                collapsedTop: 600
            )
            #expect(pull.initialVelocity == 0)
            sheet.settle(at: pull.target)
            #expect(sheet.sheetState == start)
            #expect(!sheet.isInteractiveMove)
            #expect(sheet.dragTranslation == 0)

            sheet.updateHandleDrag(translationHeight: direction * 100)
            let flick = sheet.release(
                prediction: direction * 500,
                velocity: direction * 2000,
                expandedTop: 0,
                collapsedTop: 600
            )
            // 500 points remain at release, irrespective of the predicted end.
            #expect(flick.initialVelocity == 4)
            sheet.settle(at: flick.target)
            #expect(sheet.sheetState != start)
            #expect(!sheet.isInteractiveMove)
            #expect(sheet.dragTranslation == 0)
        }
    }

    @Test("A toolbar pull keeps following the finger when it reverses past its start")
    func toolbarPullReversesWithoutSticking() {
        var sheet = PostCommentsSheetPresentation(sheetState: .expanded)
        for translation in [CGSize(width: 0, height: 80), CGSize(width: 18, height: 6), CGSize(width: 0, height: -8)] {
            sheet.updateExpandedToolbarDrag(
                startX: 120,
                translation: translation,
                systemBackGestureEdgeWidth: 24
            )
            #expect(sheet.dragTranslation == max(translation.height, 0))
        }
        let canEnd = sheet.canEndExpandedToolbarDrag()
        #expect(canEnd)
        let motion = sheet.release(prediction: -35, velocity: -250, expandedTop: 0, collapsedTop: 600)
        #expect(motion.target == .expanded)
        #expect(motion.initialVelocity == 0)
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
            expandedChromeHeight: 44
        )
        #expect(collapsed.expandedTop == 0)
        #expect(abs(collapsed.collapsedTop - 668) < 0.001)
        #expect(abs(collapsed.alignedTop - 668) < 0.001)
        #expect(collapsed.expansionProgress == 0)
        #expect(collapsed.handleTopInset == 0)
        #expect(collapsed.handleCenterY == 11)
        #expect(collapsed.expandedCommentsTopInset == 111)

        let expanded = PostCommentsSheetLayout(
            safeInsets: UIEdgeInsets(top: 59, left: 0, bottom: 34, right: 0),
            containerSize: CGSize(width: 393, height: 852),
            commentsHorizontalInsets: (leading: 16, trailing: 16),
            collapsedHeight: 150,
            controlsHeight: 50,
            dragTranslation: -50,
            isExpanded: true,
            expandedChromeHeight: 44
        )
        #expect(expanded.alignedTop == 0)
        #expect(expanded.expansionProgress == 1)
        #expect(expanded.handleTopInset == 59)
        #expect(expanded.handleCenterY == 81)
        #expect(expanded.commentsViewport == CGRect(x: 16, y: 0, width: 361, height: 852))
    }

    @Test("The article controls stay put and the discussion is legible before the sheet is halfway open")
    @MainActor
    func contentRevealFollowsTravelInBothDirections() {
        func layout(expanded: Bool, drag: CGFloat) -> PostCommentsSheetLayout {
            PostCommentsSheetLayout(
                safeInsets: UIEdgeInsets(top: 60, left: 0, bottom: 34, right: 0),
                containerSize: CGSize(width: 402, height: 874),
                commentsHorizontalInsets: (leading: 0, trailing: 0),
                collapsedHeight: 54,
                controlsHeight: 44,
                dragTranslation: drag,
                isExpanded: expanded,
                expandedChromeHeight: 44
            )
        }
        let closed = layout(expanded: false, drag: 0)
        let start = layout(expanded: false, drag: -48)
        let opening = layout(expanded: false, drag: -250)
        let closing = layout(expanded: true, drag: closed.collapsedTop - 250)
        let partial = SheetHeaderTransition(layout: start).summaryOpacity
        #expect(SheetHeaderTransition(layout: closed).summaryOpacity == 1)
        #expect(partial > 0 && partial < 1)
        #expect(SheetHeaderTransition(layout: opening).summaryOpacity == 0)
        #expect(opening.alignedTop == closing.alignedTop)
        #expect(opening.handleCenterY == closing.handleCenterY)
        #expect(SheetHeaderTransition(layout: closing).summaryOpacity == 0)
        #expect(opening.controlsTop == closed.controlsTop)
        #expect(closing.controlsTop == closed.controlsTop)

        let halfway = layout(expanded: true, drag: closed.collapsedTop / 2)
        #expect(halfway.handleCenterY == (11 + 82) / 2.0)

        // When the title leaves the navigation bar, scrolled text must stay behind it.
        let resting = SheetHeaderTransition(layout: layout(expanded: true, drag: 0))
        let pulled = SheetHeaderTransition(layout: layout(expanded: true, drag: 16))
        #expect(resting.titleBackdropOpacity == 0)
        #expect(pulled.titleBackdropOpacity == 1)
    }

    @Test("Taps start gently and even a fast release near the end stays within the panel bounds")
    func settleAnimationStaysBounded() {
        let tap = SheetMotion(target: .expanded)
        #expect(tap.initialVelocity == 0)
        #expect(tap.animation(reduceMotion: true) == nil)
        let spring = SheetMotion.spring
        let firstFrame = spring.value(target: 1.0, time: 1.0 / 60)
        #expect(firstFrame > 0 && firstFrame < 0.1)

        var sheet = PostCommentsSheetPresentation(sheetState: .expanded)
        sheet.updateHandleDrag(translationHeight: 596)
        let flick = sheet.release(prediction: 980, velocity: 2600, expandedTop: 0, collapsedTop: 600)
        #expect(flick.initialVelocity > 0)
        #expect(flick.animation(reduceMotion: true) == nil)
        for motion in [tap, flick] {
            var previous = 0.0
            for frame in 1 ... 60 {
                let progress = spring.value(target: 1.0, initialVelocity: motion.initialVelocity, time: Double(frame) / 120)
                #expect(progress >= previous && progress <= 1)
                previous = progress
            }
            #expect(previous > 0.999)
        }
        sheet.updateHandleDrag(translationHeight: 640)
        let atEnd = sheet.release(prediction: 980, velocity: 2600, expandedTop: 0, collapsedTop: 600)
        #expect(atEnd.initialVelocity == 0)
    }
}
