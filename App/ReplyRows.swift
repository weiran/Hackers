import Data
import DesignSystem
import SwiftUI

struct StoryReplyPicker: View {
    @Environment(ReplyInbox.self) private var inbox
    let story: Int

    var body: some View {
        Section("Story Replies") {
            Picker("Story Replies", selection: Binding(
                get: { inbox.mode(story) }, set: { inbox.setMode($0, story: story) }
            )) {
                ForEach(StoryReplies.allCases, id: \.self) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.inline)
        }
    }
}

struct ReplyOptions: View {
    @Environment(ReplyInbox.self) private var inbox
    @Binding var unreadOnly: Bool

    var body: some View {
        Menu("Reply options", systemImage: "ellipsis") {
            Toggle("Unread Only", isOn: $unreadOnly)
            Button("Mark All as Read", systemImage: "checkmark", action: inbox.markAllRead)
                .disabled(inbox.unread.isEmpty)
        }
    }
}

struct ReplyRows: View {
    @Environment(ReplyInbox.self) private var inbox
    let navigation: ReadingNavigation
    let unreadOnly: Bool
    let canPage: Bool
    let fromList: Bool
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let visible = inbox.replies.filter { !unreadOnly || inbox.unread.contains($0.id) }
        ForEach(visible) { reply in
            ReplyRow(reply: reply, navigation: navigation, fromList: fromList)
                .background {
                    if fromList, sizeClass == .regular,
                       navigation.detailRoot == .comments(postID: reply.storyID, target: reply.id) {
                        RoundedRectangle(cornerRadius: 14)
                            .fill(Color(uiColor: .tertiarySystemFill))
                            .padding(.horizontal, -8)
                    }
                }
                .overlay(alignment: .bottom) { Rectangle().fill(.separator).frame(height: 0.5) }
                .padding(.horizontal, 16)
        }
        if inbox.failed {
            Button("Couldn’t load all replies. Retry") { Task { await inbox.refresh() } }.padding()
        } else if canPage, inbox.hasMore, !unreadOnly {
            if inbox.emptyPages >= 3 {
                Button("Load older replies") { Task { await inbox.refresh(more: true) } }
                    .padding()
            } else {
                ProgressView("Loading replies")
                    .padding()
                    .id(inbox.page)
                    .task { await inbox.refresh(more: true) }
            }
        } else if inbox.loading {
            ProgressView("Checking replies").padding()
        } else if visible.isEmpty {
            Text(unreadOnly ? "No unread replies." : "No replies yet.")
                .foregroundStyle(.secondary)
                .padding()
        }
    }
}

private struct ReplyRow: View {
    @Environment(ReplyInbox.self) private var inbox
    @State private var expanded = false
    let reply: InboxReply
    let navigation: ReadingNavigation
    let fromList: Bool

    private var age: String {
        if reply.date.timeIntervalSinceNow > -60 { return "now" }
        let relative = Date.RelativeFormatStyle(presentation: .numeric).locale(Locale(identifier: "en_US"))
        return abbreviatedAge(reply.date.formatted(relative))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Button(reply.author) { navigation.showProfile(reply.author, fromFeed: fromList) }
                    .fontWeight(.semibold)
                    .accessibilityIdentifier("reply.author.\(reply.id)")
                Spacer()
                Text(age).foregroundStyle(.secondary)
                    .accessibilityLabel(Text(reply.date, format: .relative(presentation: .numeric)))
            }
            .scaledFont(.subheadline)
            .padding(.top, 15)
            .overlay(alignment: .leading) {
                if inbox.unread.contains(reply.id) {
                    Circle().fill(.tint).frame(width: 7, height: 7).offset(x: -11, y: 7)
                }
            }
            Button {
                inbox.markRead(reply.id)
                navigation.showDiscussion(postID: reply.storyID, target: reply.id, fromList: fromList)
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(reply.text).scaledFont(.callout).lineLimit(5)
                    Text(reply.title).scaledFont(.footnote).foregroundStyle(.secondary).lineLimit(2)
                }
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("reply.\(reply.id)")
            .accessibilityValue(inbox.unread.contains(reply.id) ? "Unread" : "")
            if let original = reply.original {
                DisclosureGroup("Your comment", isExpanded: $expanded) {
                    Text(original).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
                }
                .scaledFont(.footnote)
                .foregroundStyle(.secondary)
                .tint(.secondary)
            }
        }
        .buttonStyle(.plain)
        .padding(.bottom, 10)
        .contextMenu {
            if inbox.owns(reply.storyID) { StoryReplyPicker(story: reply.storyID) }
        }
    }
}
