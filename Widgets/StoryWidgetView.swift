import Data
import SwiftUI
import WidgetKit

struct StoryWidgetView: View {
    let entry: StoryEntry
    @Environment(\.widgetFamily) private var family
    var body: some View {
        StoryWidgetContent(entry: entry, family: family)
            .containerBackground(.background, for: .widget)
    }
}

struct StoryWidgetContent: View {
    let entry: StoryEntry
    let family: WidgetFamily
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize

    private var small: Bool { family == .systemSmall }
    private var bookmarks: Bool { entry.source == .bookmarks }
    private var heading: String {
        switch entry.source {
        case .news, .best, .newest: "\(entry.source.title) stories"
        case .ask, .show: "\(entry.source.title) HN"
        case .active, .pool, .jobs, .bookmarks: entry.source.title
        }
    }

    var body: some View {
        GeometryReader { geometry in
            let count = capacity(height: geometry.size.height)
            VStack(alignment: .leading, spacing: family == .systemLarge ? 0 : (small ? 5 : 4)) {
                header
                if let first = entry.stories.first {
                    if small {
                        StoryRow(story: first, lead: true, family: family)
                            .widgetURL(entry.link(first))
                    } else if family == .systemLarge {
                        ViewThatFits(in: .vertical) {
                            largeStories(limit: count)
                            largeStories(limit: count - 1)
                            if count > 2 { largeStories(limit: count - 2) }
                        }
                    } else {
                        ForEach(entry.stories.prefix(count)) { story in
                            if story.id != first.id { Divider() }
                            storyLink(story)
                        }
                    }
                } else {
                    Text(bookmarks ? "Save a story in Hackers to see it here."
                                   : "Stories unavailable. Open Hackers to try again.")
                        .font(.subheadline)
                        .foregroundStyle(Color.secondary)
                        .frame(maxHeight: .infinity, alignment: .center)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    // Measure each headline at its natural height and share only the leftover space.
    private func largeStories(limit: Int) -> some View {
        VStack(spacing: 0) {
            ForEach(entry.stories.prefix(limit)) { story in
                if story.id != entry.stories.first?.id { Divider() }
                Spacer(minLength: 2)
                storyLink(story)
                Spacer(minLength: 2)
            }
        }
    }

    @ViewBuilder private func storyLink(_ story: WidgetStory) -> some View {
        if let url = entry.link(story) {
            Link(destination: url) {
                StoryRow(story: story, lead: story.id == entry.stories.first?.id, family: family)
                    .padding(.vertical, family == .systemLarge ? 6 : 0)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func capacity(height: CGFloat) -> Int {
        if typeSize.isAccessibilitySize { return family == .systemLarge ? 2 : 1 }
        if family == .systemLarge { return height < 320 || typeSize >= .xxLarge ? 3 : 4 }
        return height < 120 || typeSize >= .xxLarge ? 1 : 2
    }

    private var header: some View {
        HStack(spacing: 5) {
            Group {
                if small && entry.shuffle {
                    Text(heading)
                } else {
                    Label(heading, systemImage: bookmarks ? "bookmark.fill" : "triangle.fill")
                        .labelStyle(.titleAndIcon)
                }
            }
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(scheme == .dark ? Color(red: 0.78, green: 0.65, blue: 1)
                                            : Color(red: 0.47, green: 0.27, blue: 0.74))
            .widgetAccentable()
            Spacer(minLength: 0)
            if entry.shuffle {
                Button(intent: ShuffleBookmarks()) {
                    Image(systemName: "shuffle")
                        .frame(width: 28, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Shuffle bookmarks")
            } else if !bookmarks && !small && !entry.stories.isEmpty {
                Text(entry.date, style: Calendar.current.isDateInToday(entry.date) ? .time : .date)
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
                    .accessibilityLabel("Updated \(entry.date.formatted())")
            }
        }
    }
}

private struct StoryRow: View {
    let story: WidgetStory
    let lead: Bool
    let family: WidgetFamily
    @Environment(\.dynamicTypeSize) private var typeSize

    private var small: Bool { family == .systemSmall }
    private var font: Font {
        guard lead else { return .subheadline.weight(.semibold) }
        if small { return .callout.bold() }
        return family == .systemLarge ? .title2.bold() : .headline.bold()
    }

    private var source: String {
        guard let host = story.url.host?.lowercased(), host != "news.ycombinator.com" else {
            return story.by.isEmpty ? "" : "by \(story.by)"
        }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    var body: some View {
        VStack(alignment: .leading, spacing: small ? 1 : 3) {
            Text(story.title)
                .font(font)
                .foregroundStyle(Color.primary)
                .lineLimit(small ? 4 : 2)
                .minimumScaleFactor(family == .systemLarge || typeSize.isAccessibilitySize ? 1 : 0.88)
                .multilineTextAlignment(.leading)
                .layoutPriority(1)
            if small { Spacer(minLength: 0) }
            if !typeSize.isAccessibilitySize {
                metadata
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
            }
        }
        .fixedSize(horizontal: false, vertical: family == .systemLarge)
        .frame(maxWidth: .infinity, maxHeight: family == .systemLarge ? nil : .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var metadata: some View {
        if small {
            if !source.isEmpty { Text(source) }
            if !story.isJob { statistics }
        } else {
            HStack(spacing: 6) {
                if !source.isEmpty { Text(source) }
                if !story.isJob {
                    if !source.isEmpty { separator }
                    statistics.fixedSize()
                }
            }
        }
    }

    private var statistics: some View {
        HStack(spacing: 6) {
            stat("arrow.up", story.score, label: "\(story.score) points")
            separator
            stat("message", story.comments, label: "\(story.comments) comments")
        }
    }

    private var separator: some View { Text("·").accessibilityHidden(true) }

    private func stat(_ icon: String, _ count: Int, label: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon).font(.caption2)
            Text(count, format: .number)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }
}
