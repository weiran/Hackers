import Data
import Shared
import SwiftUI
import WidgetKit

/// The app owns the iCloud stores. Only publish snapshots after committed changes.
struct WidgetSync: ViewModifier {
    @Environment(\.scenePhase) private var phase
    @State private var bookmarkRevision = 0

    func body(content: Content) -> some View {
        content
            .onChange(of: phase) { _, phase in
                if phase == .active {
                    bookmarkRevision += 1
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .bookmarksDidChange)) { _ in
                bookmarkRevision += 1
            }
            .task(id: bookmarkRevision) {
                guard enabled else { return }
                let posts = await DependencyContainer.shared.getBookmarksUseCase().bookmarkedPosts()
                guard !Task.isCancelled else { return }
                let snapshot = WidgetSnapshot(posts: posts)
                guard WidgetSnapshot.load(.bookmarks)?.stories != snapshot.stories,
                      snapshot.save(.bookmarks) else { return }
                WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.bookmarksKind)
            }
            .task {
                guard enabled, WidgetSnapshot.removeLegacyReadCache() else { return }
                WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.storiesKind)
            }
    }

    private var enabled: Bool {
        #if DEBUG
        !UITestingBootstrap.isEnabled
        #else
        true
        #endif
    }
}
