//
//  PostDisplayView+Pills.swift
//  DesignSystem
//
//  Copyright © 2025 Weiran Zhang. All rights reserved.
//

import Domain
import SwiftUI

private struct PillConfiguration {
    let iconName: String?
    let text: String
    let textColor: Color
    let backgroundColor: Color
    let accessibilityLabel: String
    let accessibilityHint: String?
    let isLoading: Bool
    let isEnabled: Bool
    let numericValue: Int?
}

public struct PostPillView: View {
    let iconName: String?
    let text: String
    let textColor: Color
    let backgroundColor: Color
    let isLoading: Bool
    let numericValue: Int?

    public init(
        iconName: String?,
        text: String,
        textColor: Color,
        backgroundColor: Color,
        isLoading: Bool = false,
        numericValue: Int? = nil
    ) {
        self.iconName = iconName
        self.text = text
        self.textColor = textColor
        self.backgroundColor = backgroundColor
        self.isLoading = isLoading
        self.numericValue = numericValue
    }

    public var body: some View {
        let iconDimension: CGFloat = 12
        HStack(spacing: 4) {
            if let iconName {
                ZStack {
                    // Without a label, stay as tall as the other pills and 44pt wide to tap.
                    Text(" ").scaledFont(.caption).hidden()
                    Image(systemName: iconName)
                        .scaledFont(.caption2)
                        .foregroundStyle(textColor)
                        .frame(width: iconDimension, height: iconDimension)
                }
                .frame(minWidth: text.isEmpty ? 24 : nil)
            }
            if let numericValue {
                Text(text)
                    .scaledFont(.caption)
                    .foregroundStyle(textColor)
                    .contentTransition(.numericText())
                    .animation(.easeInOut(duration: 0.2), value: numericValue)
            } else if !text.isEmpty {
                Text(text)
                    .scaledFont(.caption)
                    .foregroundStyle(textColor)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .background(Capsule().fill(backgroundColor))
        .overlay {
            if isLoading {
                Capsule()
                    .fill(backgroundColor.opacity(0.6))
            }
        }
        .overlay {
            if isLoading {
                ProgressView()
                    .scaleEffect(0.6)
                    .tint(textColor)
            }
        }
    }
}

extension PostDisplayView {
    var inlineUpvoteStat: some View {
        let score = displayedScore
        let isUpvoted = displayedUpvoted
        let iconName = isUpvoted ? "arrow.up.circle.fill" : "arrow.up"
        let color: Color = isUpvoted
            ? AppColors.pillForeground(for: .upvote(isActive: true), colorScheme: colorScheme)
            : .secondary

        return HStack(spacing: 3) {
            Image(systemName: iconName)
                .scaledFont(.caption2)
                .foregroundStyle(color)
            Text("\(score)")
                .scaledFont(.caption)
                .foregroundStyle(color)
                .contentTransition(.numericText())
                .animation(.easeInOut(duration: 0.2), value: score)
        }
    }

    @ViewBuilder
    var inlineCommentsStat: some View {
        if let onCommentsTap {
            Button(action: onCommentsTap) {
                inlineCommentsLabel
                    .padding(.horizontal, 10)
                    .frame(minWidth: 44, minHeight: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // Take the tap area's padding back out so the count is spaced like its neighbours.
            .padding(.horizontal, -10)
            .padding(.vertical, -8)
            .accessibilityLabel("\(post.commentsCount) comments")
        } else {
            inlineCommentsLabel
        }
    }

    private var inlineCommentsLabel: some View {
        HStack(spacing: 3) {
            Image(systemName: "message")
                .scaledFont(.caption2)
                .foregroundStyle(.secondary)
            Text("\(post.commentsCount)")
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
        }
    }

    var upvotePill: some View {
        let score = displayedScore
        let isUpvoted = displayedUpvoted
        let isLoading = isSubmittingUpvote
        let currentVoteLinks = displayedVoteLinks ?? post.voteLinks
        let canVote = currentVoteLinks?.upvote != nil || resolvesVoteOnTap
        let canUnvote = currentVoteLinks?.unvote != nil
        let canInteract = ((canVote && !isUpvoted) || (canUnvote && isUpvoted)) && !isLoading
        // Avoid keeping a disabled Button so the upvoted state retains the bright tint
        let (backgroundColor, textColor): (Color, Color) = {
            let style = AppColors.PillStyle.upvote(isActive: isUpvoted)
            let background = AppColors.pillBackground(for: style, colorScheme: colorScheme)
            let foreground = AppColors.pillForeground(for: style, colorScheme: colorScheme)
            return (background, foreground)
        }()
        let iconName = isUpvoted ? "arrow.up.circle.fill" : "arrow.up"
        let accessibilityLabel: String
        let accessibilityHint: String?
        if isLoading {
            accessibilityLabel = "Submitting vote"
            accessibilityHint = nil
        } else if isUpvoted && canUnvote {
            accessibilityLabel = "\(score) points, upvoted"
            accessibilityHint = "Double tap to unvote"
        } else if isUpvoted {
            accessibilityLabel = "\(score) points, upvoted"
            accessibilityHint = nil
        } else {
            accessibilityLabel = "\(score) points"
            accessibilityHint = canVote ? "Double tap to upvote" : nil
        }

        let configuration = PillConfiguration(
            iconName: iconName,
            text: "\(score)",
            textColor: textColor,
            backgroundColor: backgroundColor,
            accessibilityLabel: accessibilityLabel,
            accessibilityHint: accessibilityHint,
            isLoading: isLoading,
            isEnabled: canInteract,
            numericValue: score
        )

        return pillView(
            configuration: configuration,
            action: canInteract ? makeUpvoteAction() : nil
        )
    }

    var commentsPill: some View {
        let style = AppColors.PillStyle.comments
        let commentTextColor = AppColors.pillForeground(for: style, colorScheme: colorScheme)
        let commentBackgroundColor = AppColors.pillBackground(for: style, colorScheme: colorScheme)
        // Brighter styling keeps the comments count from reading as a disabled control
        let configuration = PillConfiguration(
            iconName: "message",
            text: "\(post.commentsCount)",
            textColor: commentTextColor,
            backgroundColor: commentBackgroundColor,
            accessibilityLabel: "\(post.commentsCount) comments",
            accessibilityHint: nil,
            isLoading: false,
            isEnabled: true,
            numericValue: post.commentsCount
        )

        return pillView(configuration: configuration, action: onCommentsTap)
    }

    /// Drops its label when the counts need the room.
    var bookmarkPill: some View {
        ViewThatFits(in: .horizontal) {
            bookmarkPill(text: displayedBookmarked ? "Saved" : "Save")
            bookmarkPill(text: "")
        }
    }

    private func bookmarkPill(text: String) -> some View {
        let isBookmarked = displayedBookmarked
        let style = AppColors.PillStyle.bookmark(isSaved: isBookmarked)
        let backgroundColor = AppColors.pillBackground(for: style, colorScheme: colorScheme)
        let textColor = AppColors.pillForeground(for: style, colorScheme: colorScheme)
        let iconName = isBookmarked ? "bookmark.fill" : "bookmark"
        let accessibilityLabel = isBookmarked ? "Remove bookmark" : "Save for later"
        let accessibilityHint = isBookmarked
            ? "Double tap to remove from bookmarks"
            : "Double tap to add to bookmarks"

        let configuration = PillConfiguration(
            iconName: iconName,
            text: text,
            textColor: textColor,
            backgroundColor: backgroundColor,
            accessibilityLabel: accessibilityLabel,
            accessibilityHint: accessibilityHint,
            isLoading: isSubmittingBookmark,
            isEnabled: !isSubmittingBookmark,
            numericValue: nil
        )

        return pillView(configuration: configuration, action: makeBookmarkAction())
    }

    func makeUpvoteAction() -> (() -> Void)? {
        return {
            guard !isSubmittingUpvote else { return }

            let isCurrentlyUpvoted = displayedUpvoted
            let currentVoteLinks = displayedVoteLinks ?? post.voteLinks
            let canUnvote = currentVoteLinks?.unvote != nil

            // If already upvoted and can unvote, perform unvote
            if isCurrentlyUpvoted && canUnvote {
                guard let onUnvoteTap else { return }
                isSubmittingUpvote = true
                let previousScore = displayedScore
                let previousUpvoted = displayedUpvoted
                let previousVoteLinks = currentVoteLinks
                displayedUpvoted = false
                displayedScore -= 1
                displayedVoteLinks = VoteLinks(upvote: previousVoteLinks?.upvote, unvote: nil)
                Task {
                    let success = await onUnvoteTap()
                    await MainActor.run {
                        if !success {
                            displayedScore = previousScore
                            displayedUpvoted = previousUpvoted
                            displayedVoteLinks = previousVoteLinks
                        }
                        isSubmittingUpvote = false
                    }
                }
            } else {
                // Perform upvote
                guard let onUpvoteTap else { return }
                isSubmittingUpvote = true
                let previousScore = displayedScore
                let previousUpvoted = displayedUpvoted
                let previousVoteLinks = currentVoteLinks
                displayedUpvoted = true
                displayedScore += 1
                displayedVoteLinks = derivedVoteLinks(afterUpvoteFrom: previousVoteLinks)
                Task {
                    let success = await onUpvoteTap()
                    await MainActor.run {
                        if !success {
                            displayedScore = previousScore
                            displayedUpvoted = previousUpvoted
                            displayedVoteLinks = previousVoteLinks
                        }
                        isSubmittingUpvote = false
                    }
                }
            }
        }
    }

    func derivedVoteLinks(afterUpvoteFrom voteLinks: VoteLinks?) -> VoteLinks? {
        guard let voteLinks else { return nil }
        if voteLinks.unvote != nil {
            return voteLinks
        }
        guard let upvoteURL = voteLinks.upvote else {
            return voteLinks
        }
        let absolute = upvoteURL.absoluteString
        if absolute.contains("how=up"),
           let unvoteURL = URL(string: absolute.replacingOccurrences(of: "how=up", with: "how=un")) {
            return VoteLinks(upvote: upvoteURL, unvote: unvoteURL)
        }
        if absolute.contains("how%3Dup"),
           let unvoteURL = URL(string: absolute.replacingOccurrences(of: "how%3Dup", with: "how%3Dun")) {
            return VoteLinks(upvote: upvoteURL, unvote: unvoteURL)
        }
        return voteLinks
    }

    func makeBookmarkAction() -> (() -> Void)? {
        guard let onBookmarkTap else { return nil }
        return {
            guard !isSubmittingBookmark else { return }
            isSubmittingBookmark = true
            let previousState = displayedBookmarked
            let optimisticState = !previousState
            displayedBookmarked = optimisticState

            Task {
                let result = await onBookmarkTap()
                await MainActor.run {
                    if result != optimisticState {
                        displayedBookmarked = result
                    }
                    isSubmittingBookmark = false
                }
            }
        }
    }

    @ViewBuilder
    fileprivate func pillView(
        configuration: PillConfiguration,
        action: (() -> Void)? = nil
    ) -> some View {
        let content = pillContent(configuration: configuration)
        let shouldDisable = !configuration.isEnabled || configuration.isLoading
        let shouldBeInteractive = configuration.isEnabled && !configuration.isLoading && action != nil

        // If enabled but no action, render as static view to avoid disabled styling
        if configuration.isEnabled && !configuration.isLoading && action == nil {
            content
                .accessibilityElement(children: .combine)
                .accessibilityLabel(configuration.accessibilityLabel)
                .accessibilityHint(configuration.accessibilityHint ?? "")
        } else {
            Button(action: action ?? {}, label: {
                content
            })
            .buttonStyle(.plain)
            .disabled(!shouldBeInteractive)
            .allowsHitTesting(shouldBeInteractive)
            .opacity(shouldDisable ? 0.6 : 1.0)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(configuration.accessibilityLabel)
            .accessibilityHint(configuration.accessibilityHint ?? "")
        }
    }

    @ViewBuilder
    fileprivate func pillContent(configuration: PillConfiguration) -> some View {
        PostPillView(
            iconName: configuration.iconName,
            text: configuration.text,
            textColor: configuration.textColor,
            backgroundColor: configuration.backgroundColor,
            isLoading: configuration.isLoading,
            numericValue: configuration.numericValue
        )
    }
}
