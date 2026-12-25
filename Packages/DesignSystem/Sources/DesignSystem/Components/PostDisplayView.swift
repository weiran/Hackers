//
//  PostDisplayView.swift
//  DesignSystem
//
//  Copyright © 2025 Weiran Zhang. All rights reserved.
//

import Domain
import Shared
import SwiftUI

public struct PostDisplayView: View {
    @Environment(\.colorScheme) var colorScheme
    let post: Post
    let votingState: VotingState?
    let resolvesVoteOnTap: Bool
    let showPostText: Bool
    let showThumbnails: Bool
    let compactMode: Bool
    let dimReadPost: Bool
    let titleLineLimit: Int?
    let showsTitle: Bool
    let thumbnailSize: CGFloat
    let onTitleTap: (() -> Void)?
    let onThumbnailTap: (() -> Void)?
    let onUpvoteTap: (() async -> Bool)?
    let onUnvoteTap: (() async -> Bool)?
    let onBookmarkTap: (() async -> Bool)?
    let onCommentsTap: (() -> Void)?
    let matchedGeometryNamespace: Namespace.ID?
    let isMatchedGeometrySource: Bool
    @State var isSubmittingUpvote = false
    @State var isSubmittingBookmark = false
    @State var displayedScore: Int
    @State var displayedUpvoted: Bool
    @State var displayedBookmarked: Bool
    @State var displayedVoteLinks: VoteLinks?

    public init(
        post: Post,
        votingState: VotingState? = nil,
        resolvesVoteOnTap: Bool = false,
        showPostText: Bool = false,
        showThumbnails: Bool = true,
        compactMode: Bool = false,
        dimReadPost: Bool = false,
        titleLineLimit: Int? = nil,
        showsTitle: Bool = true,
        thumbnailSize: CGFloat = 55,
        onTitleTap: (() -> Void)? = nil,
        onThumbnailTap: (() -> Void)? = nil,
        onUpvoteTap: (() async -> Bool)? = nil,
        onUnvoteTap: (() async -> Bool)? = nil,
        onBookmarkTap: (() async -> Bool)? = nil,
        onCommentsTap: (() -> Void)? = nil,
        matchedGeometryNamespace: Namespace.ID? = nil,
        isMatchedGeometrySource: Bool = true
    ) {
        self.post = post
        self.votingState = votingState
        self.resolvesVoteOnTap = resolvesVoteOnTap
        self.showPostText = showPostText
        self.showThumbnails = showThumbnails
        self.compactMode = compactMode
        self.dimReadPost = dimReadPost
        self.titleLineLimit = titleLineLimit
        self.showsTitle = showsTitle
        self.thumbnailSize = thumbnailSize
        self.onTitleTap = onTitleTap
        self.onThumbnailTap = onThumbnailTap
        self.onUpvoteTap = onUpvoteTap
        self.onUnvoteTap = onUnvoteTap
        self.onBookmarkTap = onBookmarkTap
        self.onCommentsTap = onCommentsTap
        self.matchedGeometryNamespace = matchedGeometryNamespace
        self.isMatchedGeometrySource = isMatchedGeometrySource
        _displayedScore = State(initialValue: post.score)
        _displayedUpvoted = State(initialValue: post.upvoted)
        _displayedBookmarked = State(initialValue: post.isBookmarked)
        _displayedVoteLinks = State(initialValue: post.voteLinks)
    }

    private var metadataSeparator: some View {
        Text("•")
            .scaledFont(.caption)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
    }

    private func ageText(_ age: PostAge) -> some View {
        Text(age.short)
            .scaledFont(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .accessibilityLabel(age.label)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                // Thumbnail with proper loading
                Button(action: { onThumbnailTap?() }, label: {
                    ThumbnailView(url: post.url, isEnabled: showThumbnails)
                        .postHeaderMatchedGeometry(
                            PostHeaderMatchedGeometryElement.thumbnail(postID: post.id),
                            namespace: matchedGeometryNamespace,
                            isSource: isMatchedGeometrySource
                        )
                        .frame(width: thumbnailSize, height: thumbnailSize)
                        .clipShape(.rect(cornerRadius: min(16, thumbnailSize * 0.3)))
                        .contentShape(Rectangle())
                })
                .buttonStyle(.plain)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(HackerNewsConstants.isItemURL(post.url) ? Text("Open comments") : Text("Open link"))
                .accessibilityHidden(HackerNewsConstants.isItemURL(post.url) && onCommentsTap == nil)

                VStack(alignment: .leading, spacing: 6) {
                    let age = PostAge(post.age)
                    let host = HackerNewsConstants.isItemURL(post.url) ? nil : post.url.host
                    if host != nil || age != nil || compactMode {
                        HStack(spacing: 6) {
                            if let host {
                                Text(truncatedHost(host).uppercased())
                                    .scaledFont(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .postHeaderMatchedGeometry(
                                        PostHeaderMatchedGeometryElement.domain(postID: post.id),
                                        namespace: compactMode ? nil : matchedGeometryNamespace,
                                        isSource: isMatchedGeometrySource
                                    )
                                if age != nil || compactMode {
                                    metadataSeparator
                                }
                            }
                            // Only the domain gives way in a tight row, so counts never wrap.
                            Group {
                                if compactMode {
                                    inlineUpvoteStat
                                    metadataSeparator
                                    inlineCommentsStat
                                }
                                if let age {
                                    if compactMode {
                                        metadataSeparator
                                    }
                                    ageText(age)
                                }
                            }
                            .fixedSize(horizontal: true, vertical: false)
                        }
                    }

                    // Title
                    if showsTitle {
                        let title = Text(post.title)
                            .scaledFont(.headline)
                            .foregroundStyle(.primary)
                            .lineLimit(titleLineLimit)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        // Give the title its own hit area so a nearby count cannot
                        // capture taps on the title in a narrow sidebar.
                        if let onTitleTap {
                            title.contentShape(Rectangle()).onTapGesture(perform: onTitleTap)
                        } else {
                            title
                        }
                    }

                    // Metadata row (only in normal mode)
                    if !compactMode {
                        HStack(spacing: 8) {
                            upvotePill
                                .postHeaderMatchedGeometry(
                                    PostHeaderMatchedGeometryElement.upvote(postID: post.id),
                                    namespace: matchedGeometryNamespace,
                                    isSource: isMatchedGeometrySource
                                )
                            commentsPill
                                .postHeaderMatchedGeometry(
                                    PostHeaderMatchedGeometryElement.comments(postID: post.id),
                                    namespace: matchedGeometryNamespace,
                                    isSource: isMatchedGeometrySource
                                )
                            if onBookmarkTap != nil {
                                bookmarkPill
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                            }
                        }
                        .scaledFont(.caption)
                        .padding(.top, 4)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(dimReadPost && post.isRead ? 0.55 : 1.0)
        .onChange(of: post.id) { _, _ in
            displayedScore = post.score
            displayedUpvoted = post.upvoted
            displayedBookmarked = post.isBookmarked
            displayedVoteLinks = post.voteLinks
        }
        .onChange(of: post.score) { _, newValue in
            displayedScore = newValue
        }
        .onChange(of: post.upvoted) { _, newValue in
            displayedUpvoted = newValue
        }
        .onChange(of: post.isBookmarked) { _, newValue in
            displayedBookmarked = newValue
        }
        .onChange(of: post.voteLinks) { _, newValue in
            displayedVoteLinks = newValue
        }
        .onChange(of: votingState?.score) { _, newValue in
            if let newValue {
                displayedScore = newValue
            }
        }
        .onChange(of: votingState?.isUpvoted) { _, newValue in
            if let newValue {
                displayedUpvoted = newValue
            }
        }
    }
}

public enum PostHeaderMatchedGeometryElement {
    public static func thumbnail(postID: Int) -> String {
        "post-header-\(postID)-thumbnail"
    }

    public static func domain(postID: Int) -> String {
        "post-header-\(postID)-domain"
    }

    public static func upvote(postID: Int) -> String {
        "post-header-\(postID)-upvote"
    }

    public static func comments(postID: Int) -> String {
        "post-header-\(postID)-comments"
    }
}

private extension View {
    @ViewBuilder
    func postHeaderMatchedGeometry(
        _ id: String,
        namespace: Namespace.ID?,
        isSource: Bool
    ) -> some View {
        if let namespace {
            matchedGeometryEffect(id: id, in: namespace, isSource: isSource)
        } else {
            self
        }
    }
}

public struct PostContextMenu: View {
    let post: Post
    let onVote: () -> Void
    let onUnvote: () -> Void
    let onOpenLink: () -> Void
    let onShare: () -> Void

    public init(
        post: Post,
        onVote: @escaping () -> Void,
        onUnvote: @escaping () -> Void = {},
        onOpenLink: @escaping () -> Void,
        onShare: @escaping () -> Void,
    ) {
        self.post = post
        self.onVote = onVote
        self.onUnvote = onUnvote
        self.onOpenLink = onOpenLink
        self.onShare = onShare
    }

    public var body: some View {
        Group {
            if post.voteLinks?.upvote != nil, !post.upvoted {
                Button {
                    onVote()
                } label: {
                    Label("Upvote", systemImage: "arrow.up")
                }
            }

            if post.voteLinks?.unvote != nil, post.upvoted {
                Button {
                    onUnvote()
                } label: {
                    Label("Unvote", systemImage: "arrow.uturn.down")
                }
            }

            Divider()

            if !HackerNewsConstants.isItemURL(post.url) {
                Button {
                    onOpenLink()
                } label: {
                    Label("Open Link", systemImage: "safari")
                }
            }

            Button {
                onShare()
            } label: {
                Label("Share", systemImage: "square.and.arrow.up")
            }
        }
    }
}

private func truncatedHost(_ host: String) -> String {
    guard host.hasPrefix("www.") else { return host }
    return String(host.dropFirst(4))
}
