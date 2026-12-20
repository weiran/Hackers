import Data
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
        List {
            ProfileSummary(username: username, repository: repository)
            Section {
                Picker("History", selection: $kind) {
                    Text("Posts").tag(ProfileHistory.posts)
                    Text("Comments").tag(ProfileHistory.comments)
                }
                .pickerStyle(.segmented)
                .listRowSeparator(.hidden)
                HistoryRows(
                    username: username,
                    repository: repository,
                    kind: kind,
                    history: kind == .posts ? $posts : $comments
                )
                .id(kind)
            }
        }
        .navigationTitle(username)
        .navigationBarTitleDisplayMode(.inline)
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
        VStack(alignment: .leading, spacing: 12) {
            if let profile {
                Label("\(profile.user.karma) karma", systemImage: "star.fill")
                    .font(.headline)
                Label("Joined \(profile.user.joined.formatted(date: .abbreviated, time: .omitted))",
                      systemImage: "calendar")
                    .foregroundStyle(.secondary)
                    .font(.subheadline)
                if !profile.about.isEmpty {
                    let preview = profile.about.prefix(240)
                    Text(expanded ? profile.about : String(preview))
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
            .accessibilityIdentifier("profile.item.\(item.id)")
        }
        if history.loading {
            ProgressView("Loading history")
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
        } else if history.items.isEmpty {
            Text(kind == .posts ? "No posts found." : "No comments found.")
                .foregroundStyle(.secondary)
        }
    }
}

private struct HistoryLabel: View {
    let item: ProfileItem

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(item.title).font(.headline)
            if let comment = item.comment {
                Text(comment).lineLimit(5)
            }
            HStack {
                if let points = item.points {
                    Label("\(points)", systemImage: "arrow.up")
                        .accessibilityLabel("\(points) points")
                }
                if let replies = item.replies {
                    Label("\(replies)", systemImage: "bubble.right")
                        .accessibilityLabel("\(replies) comments")
                }
                Text(item.date, format: .relative(presentation: .numeric))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 5)
    }
}
