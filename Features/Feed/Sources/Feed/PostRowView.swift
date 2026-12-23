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
    let showThumbnails: Bool
    let compactMode: Bool
    let dimReadPost: Bool
    let opensArticle: Bool
    let onRowTap: () -> Void
    let onLinkTap: () -> Void
    let onCommentsTap: () -> Void
    let onPostUpdated: (Domain.Post) -> Void
    let onBookmarkToggle: () async -> Bool

    var body: some View {
        Button(action: onRowTap) {
            PostDisplayView(
                post: post,
                votingState: votingViewModel.votingState(for: post),
                showPostText: false,
                showThumbnails: showThumbnails,
                compactMode: compactMode,
                dimReadPost: dimReadPost,
                onTitleTap: onRowTap,
                onThumbnailTap: onLinkTap,
                onUpvoteTap: { await handleUpvoteTap() },
                onUnvoteTap: { await handleUnvoteTap() },
                onBookmarkTap: onBookmarkToggle,
                onCommentsTap: onCommentsTap
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(AccessibilityIdentifier.Feed.post(post.id))
        .accessibilityHint(opensArticle ? Text("Open article") : Text("Open comments"))
        .accessibilityAction(named: "Open Comments", onCommentsTap)
    }

    private func handleUpvoteTap() async -> Bool {
        guard votingViewModel.canVote(item: post), !post.upvoted else { return false }

        var mutablePost = post
        await votingViewModel.upvote(post: &mutablePost)
        let wasUpvoted = mutablePost.upvoted

        if wasUpvoted {
            await MainActor.run {
                onPostUpdated(mutablePost)
            }
        }

        return wasUpvoted
    }

    private func handleUnvoteTap() async -> Bool {
        guard votingViewModel.canUnvote(item: post), post.upvoted else { return true }

        var mutablePost = post
        await votingViewModel.unvote(post: &mutablePost)
        let wasUnvoted = !mutablePost.upvoted

        if wasUnvoted {
            if let existingLinks = mutablePost.voteLinks {
                mutablePost.voteLinks = VoteLinks(upvote: existingLinks.upvote, unvote: nil)
            }
            await MainActor.run {
                onPostUpdated(mutablePost)
            }
        }

        return wasUnvoted
    }
}
