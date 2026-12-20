import Data
import DesignSystem
import SwiftUI

extension ProfileRepository {
    @MainActor
    static func appRepository() -> ProfileRepository {
        #if DEBUG
        if UITestingBootstrap.isEnabled {
            return ProfileRepository(fetch: profileFixture)
        }
        #endif
        return ProfileRepository()
    }
}

struct ProfileView: View {
    let username: String
    let repository: ProfileRepository
    @State private var posts = HistoryState()
    @State private var comments = HistoryState()
    @State private var kind = ProfileHistory.posts

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                ProfileSummary(username: username, repository: repository)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 18)
                Section {
                    HistoryRows(
                        username: username,
                        repository: repository,
                        kind: kind,
                        history: kind == .posts ? $posts : $comments
                    )
                    .id(kind)
                } header: {
                    HistoryTabs(selection: $kind)
                }
            }
        }
        .navigationTitle("Profile")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let url = URL(string: "https://news.ycombinator.com/user?id=\(username)") {
                ShareLink(item: url)
            }
        }
    }
}

private struct HistoryTabs: View {
    @Binding var selection: ProfileHistory

    var body: some View {
        HStack(spacing: 0) {
            tab(.posts, title: "Posts")
            tab(.comments, title: "Comments")
        }
        .background(.background)
        .overlay(alignment: .bottom) {
            Rectangle().fill(.separator).frame(height: 0.5)
        }
    }

    private func tab(_ kind: ProfileHistory, title: LocalizedStringKey) -> some View {
        let selected = selection == kind
        return Button {
            selection = kind
        } label: {
            Text(title)
                .scaledFont(.callout)
                .fontWeight(.semibold)
                .foregroundStyle(selected ? .primary : .secondary)
                .padding(.vertical, 14)
                .overlay(alignment: .bottom) {
                    if selected {
                        Capsule().fill(AppColors.appTintColor).frame(height: 3)
                    }
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct ProfileIcon: View {
    let username: String

    var body: some View {
        Canvas { context, size in
            // A stable mirrored pixel pattern, generated locally from the username.
            let bits = username.utf8.reduce(UInt32(2166136261)) { ($0 ^ UInt32($1)) &* 16777619 }
            let unit = size.width / 7
            for row in 0..<5 {
                for column in 0..<5 {
                    let offset = row * 3 + min(column, 4 - column)
                    guard bits & (1 << offset) != 0 || (row == 2 && column == 2) else { continue }
                    let rect = CGRect(x: CGFloat(column + 1) * unit, y: CGFloat(row + 1) * unit,
                                      width: unit, height: unit)
                    context.fill(Path(rect), with: .color(AppColors.appTintColor))
                }
            }
        }
        .frame(width: 70, height: 70)
        .background(AppColors.appTintColor.opacity(0.13), in: .rect(cornerRadius: 19))
        .accessibilityHidden(true)
    }
}

private struct ProfileSummary: View {
    let username: String
    let repository: ProfileRepository
    @State private var profile: PublicProfile?
    @State private var missing = false
    @State private var failed = false
    @State private var expanded = false
    @State private var attempt = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                ProfileIcon(username: username)
                VStack(alignment: .leading, spacing: 5) {
                    Text(username)
                        .font(.title.bold())
                        .accessibilityAddTraits(.isHeader)
                    if let user = profile?.user {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 6) {
                                Text("\(user.karma) karma").fontWeight(.medium)
                                Text("·")
                                Text("Joined \(user.joined.formatted(.dateTime.month().year()))")
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text("\(user.karma) karma").fontWeight(.medium)
                                Text("Joined \(user.joined.formatted(.dateTime.month().year()))")
                            }
                        }
                        .scaledFont(.subheadline)
                        .foregroundStyle(.secondary)
                    }
                }
            }
            if let profile {
                if !profile.about.isEmpty {
                    let preview = profile.about.prefix(240)
                    Text(expanded ? profile.about : String(preview))
                        .scaledFont(.body)
                        .textSelection(.enabled)
                    if preview.endIndex != profile.about.endIndex {
                        Button(expanded ? "Show Less" : "Show More") { expanded.toggle() }
                            .buttonStyle(.borderless)
                    }
                }
            } else if missing {
                Text("No public profile available.")
            } else if failed {
                Text("Couldn’t load profile.")
                Button("Retry") { attempt += 1 }
            } else {
                ProgressView("Loading profile")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: attempt) {
            guard profile == nil, !missing else { return }
            failed = false
            do {
                profile = try await repository.profile(for: username)
                missing = profile == nil
            } catch {
                failed = !Task.isCancelled
            }
        }
    }
}

private struct HistoryState {
    var items: [ProfileItem] = []
    var nextPage: Int? = 0
    var failed = false
    var loading = true

    mutating func append(_ page: ProfilePage) {
        var seen = Set(items.map(\.id))
        items.append(contentsOf: page.items.filter { seen.insert($0.id).inserted })
        nextPage = page.nextPage
        failed = false
    }
}

private struct HistoryRows: View {
    let username: String
    let repository: ProfileRepository
    let kind: ProfileHistory
    @Binding var history: HistoryState

    var body: some View {
        ForEach(history.items) { item in
            NavigationLink(value: NavigationDetailDestination.comments(
                postID: item.storyID ?? item.id,
                target: item.comment == nil ? nil : item.id
            )) {
                HistoryLabel(item: item)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("profile.item.\(item.id)")
        }
        if history.loading {
            ProgressView("Loading history")
                .padding()
                .task {
                    guard let nextPage = history.nextPage else { return }
                    do {
                        let page = try await repository.history(for: username, kind: kind, page: nextPage)
                        try Task.checkCancellation()
                        history.append(page)
                    } catch {
                        guard !Task.isCancelled else { return }
                        history.failed = true
                    }
                    history.loading = false
                }
        } else if history.failed {
            Button("Couldn’t load history. Retry") { history.loading = true }
        } else if history.nextPage != nil {
            Button("Load More") { history.loading = true }
                .buttonStyle(.borderless)
                .padding()
        } else if history.items.isEmpty {
            Text(kind == .posts ? "No posts found." : "No comments found.")
                .padding()
                .foregroundStyle(.secondary)
        }
    }
}

private struct HistoryLabel: View {
    let item: ProfileItem

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let comment = item.comment {
                HStack(spacing: 6) {
                    Image(systemName: "bubble.left")
                    Text(item.title).lineLimit(2)
                }
                .scaledFont(.subheadline)
                .foregroundStyle(.secondary)
                Text(comment).scaledFont(.body).lineLimit(5)
            } else {
                if let domain = item.domain {
                    Text(domain)
                        .textCase(.uppercase)
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(item.title).scaledFont(.headline)
            }
            HStack(spacing: 16) {
                if let points = item.points {
                    Label("\(points)", systemImage: "arrow.up")
                        .accessibilityLabel("\(points) points")
                }
                if let replies = item.replies {
                    Label("\(replies)", systemImage: "bubble.right")
                        .accessibilityLabel("\(replies) comments")
                }
                if item.comment == nil { Spacer(minLength: 0) }
                Text(item.date, format: .relative(presentation: .numeric))
            }
            .scaledFont(.footnote)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 17)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) {
            Rectangle().fill(.separator).frame(height: 0.5)
        }
        .padding(.horizontal, 20)
        .contentShape(Rectangle())
    }
}
