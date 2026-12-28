//
//  PostRowView.swift
//  Feed
//
//  Extracted from FeedView to keep file size manageable.
//

import DesignSystem
import Domain
import Shared
import SwiftUI

struct PostRowView: View {
    let post: Domain.Post
    let votingViewModel: VotingViewModel
    let resolvesVoteOnTap: Bool
    let showThumbnails: Bool
    let compactMode: Bool
    let dimReadPost: Bool
    let opensArticle: Bool
    let onRowTap: () -> Void
    let onLinkTap: () -> Void
    let onCommentsTap: () -> Void
    let onUpvoteTap: () async -> Bool
    let onUnvoteTap: () async -> Bool
    let onBookmarkToggle: () async -> Bool
    var usesLayeredRowButton = false

    private var content: some View {
        PostDisplayView(
            post: post,
            votingState: votingViewModel.votingState(for: post),
            resolvesVoteOnTap: resolvesVoteOnTap,
            showPostText: false,
            showThumbnails: showThumbnails,
            compactMode: compactMode,
            dimReadPost: dimReadPost,
            onTitleTap: onRowTap,
            onThumbnailTap: onLinkTap,
            onUpvoteTap: onUpvoteTap,
            onUnvoteTap: onUnvoteTap,
            onBookmarkTap: onBookmarkToggle,
            onCommentsTap: onCommentsTap
        )
        .contentShape(Rectangle())
    }

    var body: some View {
        Group {
            if usesLayeredRowButton {
                layeredRow
            } else {
                Button(action: onRowTap) { content }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(AccessibilityIdentifier.Feed.post(post.id))
                    .accessibilityHint(opensArticle ? Text("Open article") : Text("Open comments"))
                    .accessibilityAction(named: "Open Comments", onCommentsTap)
            }
        }
    }

    private var layeredRow: some View {
        ZStack {
            Button(action: onRowTap) {
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(AccessibilityIdentifier.Feed.post(post.id))
            .accessibilityLabel(Text(post.title))
            .accessibilityHint(opensArticle ? Text("Open article") : Text("Open comments"))
            .accessibilityAction(named: "Open Comments", onCommentsTap)

            content
        }
    }
}
