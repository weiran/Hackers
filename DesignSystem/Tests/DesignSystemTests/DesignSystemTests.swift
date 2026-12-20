//
//  DesignSystemTests.swift
//  DesignSystemTests
//
//  Copyright © 2025 Weiran Zhang. All rights reserved.
//

@testable import DesignSystem
import Domain
import SwiftUI
import Testing
import UIKit

@Suite("DesignSystem Tests")
struct DesignSystemTests {
    @MainActor
    @Test("Vote button keeps its height while submitting")
    func voteButtonLoadingHeight() {
        let style = VoteButtonStyle(
            showScore: false,
            iconFont: .subheadline,
            spacing: 0,
            defaultIconName: "arrow.up.circle",
            upvotedIconName: "arrow.up.circle.fill",
            defaultColor: .secondary
        )
        let idleSize = voteButtonSize(
            state: VotingState(isUpvoted: false, canVote: true),
            style: style
        )
        let submittingSize = voteButtonSize(
            state: VotingState(isUpvoted: true, canVote: false, canUnvote: true, isVoting: true),
            style: style
        )

        #expect(submittingSize.height == idleSize.height)
    }

    @MainActor
    private func voteButtonSize(state: VotingState, style: VoteButtonStyle) -> CGSize {
        let controller = UIHostingController(
            rootView: VoteButton(votingState: state, style: style, action: {})
                .buttonStyle(.plain)
        )
        return controller.sizeThatFits(in: CGSize(width: 200, height: 200))
    }
}

@Suite("Post ages")
@MainActor
struct PostAgeTests {
    @Test(arguments: ["2023-01-01T10:00:00", "2023-01-01T10:00:00 1672567200"])
    func feedTimestamp(value: String) {
        let age = PostAge(value, now: Date(timeIntervalSince1970: 1672574400))
        #expect(age?.label == "2 hours ago")
        #expect(age?.short == "2h")
    }

    @Test func relativeText() {
        #expect(PostAge("1 minute ago")?.short == "1m")
        #expect(PostAge("3 months ago")?.short == "3mo")
        #expect(PostAge("just now")?.short == "just now")
        #expect(PostAge("  ") == nil)
        #expect(PostAge("2023-01-01Tbad") == nil)
    }
}
