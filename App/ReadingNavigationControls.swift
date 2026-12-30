import Shared
import SwiftUI

struct ReadingToolbar: ToolbarContent {
    let navigation: ReadingNavigation
    let username: String?
    let unreadCount: Int
    let filterCount: Int?

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Menu {
                if let username {
                    Button {
                        navigation.showListSheet(.profile)
                    } label: {
                        Label(username, systemImage: "person.crop.circle.fill")
                        Text("View Profile")
                    }
                    .accessibilityIdentifier("View Profile")
                    Button {
                        navigation.showListSheet(.replies)
                    } label: {
                        Label(
                            unreadCount > 0 ? "Replies (\(unreadCount))" : "Replies",
                            systemImage: "arrowshape.turn.up.left"
                        )
                    }
                    .accessibilityIdentifier("Replies")
                } else {
                    Button("Sign In", systemImage: "person.crop.circle", action: navigation.showLogin)
                }
                Divider()
                Button("Settings", systemImage: "gearshape", action: navigation.showSettings)
                    .accessibilityIdentifier(AccessibilityIdentifier.Feed.settingsButton)
            } label: {
                Image(systemName: "person.fill")
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "gearshape.fill")
                            .font(.caption)
                            .background(.background, in: Circle())
                            .offset(x: 5, y: 2)
                    }
            }
            .menuOrder(.fixed)
            .badge(unreadCount)
            .accessibilityLabel("Profile and Settings")
            .accessibilityValue(unreadDescription)
            .accessibilityIdentifier(AccessibilityIdentifier.Feed.accountMenu)
        }
        if let filterCount {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    navigation.showListSheet(.filters)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "line.3.horizontal.decrease")
                        Text("Filters")
                        if filterCount > 0 {
                            Text(filterCount, format: .number)
                                .font(.caption.bold())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .frame(minWidth: 19, minHeight: 19)
                                .background(Color.accentColor, in: Capsule())
                        }
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(filterCount > 0 ? Color.accentColor : .primary)
                    .fixedSize()
                }
                .accessibilityLabel("Story Filters")
                .accessibilityValue(filterCount == 1 ? Text("1 active rule") : Text("\(filterCount) active rules"))
                .accessibilityIdentifier(AccessibilityIdentifier.Feed.filtersButton)
            }
        }
    }

    private var unreadDescription: Text {
        switch unreadCount {
        case 0: Text("")
        case 1: Text("1 unread reply")
        default: Text("\(unreadCount) unread replies")
        }
    }
}

struct DestinationSidebar: View {
    let store: NavigationStore

    var body: some View {
        List(AppDestination.allCases) { place in
            Button {
                withAnimation { store.select(place) }
            } label: {
                Label {
                    Text(place.title)
                } icon: {
                    Image(systemName: place.symbol).foregroundStyle(.tint)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .accessibilityAddTraits(store.destination == place ? .isSelected : [])
            .listRowBackground(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(store.destination == place ? Color(uiColor: .tertiarySystemFill) : .clear)
            )
        }
        .listStyle(.sidebar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Hide Sidebar", systemImage: "sidebar.left") {
                    withAnimation { store.select(store.destination) }
                }
            }
        }
    }
}
