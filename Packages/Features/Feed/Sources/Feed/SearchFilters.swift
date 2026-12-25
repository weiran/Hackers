import DesignSystem
import Domain
import Shared
import SwiftUI

struct SearchFilters: View {
    let viewModel: FeedViewModel
    @Binding var editingAuthor: Bool

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                menus
                authorFilter
            }
            .fixedSize(horizontal: true, vertical: false)

            VStack(alignment: .leading, spacing: 4) {
                ViewThatFits(in: .horizontal) {
                    menus.fixedSize(horizontal: true, vertical: false)
                    ScrollView(.horizontal) { menus }
                        .scrollIndicators(.hidden)
                }
                authorFilter
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .tint(AppColors.appTintColor)
        .background(.bar)
    }

    private var menus: some View {
        HStack(spacing: 10) {
            searchSortMenu
            searchDateRangeMenu
        }
    }

    private var authorFilter: some View {
        AuthorFilter(author: viewModel.searchAuthor, onChange: viewModel.updateSearchAuthor, editing: $editingAuthor)
    }

    private var searchSortMenu: some View {
        Menu {
            ForEach(SearchSort.allCases, id: \.self) { sort in
                Button {
                    viewModel.updateSearchSort(sort)
                } label: {
                    HStack {
                        Text(sort.displayName)
                        if sort == viewModel.searchSort {
                            Spacer()
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            Label(viewModel.searchSort.displayName, systemImage: "arrow.up.arrow.down")
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .accessibilityIdentifier(AccessibilityIdentifier.Feed.searchSortMenu)
    }

    private var searchDateRangeMenu: some View {
        Menu {
            ForEach(SearchDateRange.allCases, id: \.self) { dateRange in
                Button {
                    viewModel.updateSearchDateRange(dateRange)
                } label: {
                    HStack {
                        Text(dateRange.displayName)
                        if dateRange == viewModel.searchDateRange {
                            Spacer()
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            Label(viewModel.searchDateRange.displayName, systemImage: "calendar")
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .accessibilityIdentifier(AccessibilityIdentifier.Feed.searchDateMenu)
    }
}

private struct AuthorFilter: View {
    let author: String?
    let onChange: (String?) -> Void
    @Binding var editing: Bool
    @State private var draftUsername = ""

    private var trimmedDraft: String {
        draftUsername.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        Group {
            if let author {
                HStack(spacing: 0) {
                    Button {
                        draftUsername = author
                        editing = true
                    } label: {
                        Label(author, systemImage: "person")
                            .foregroundStyle(.tint)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .padding(.leading, 10)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Author")
                    .accessibilityValue(author)
                    .accessibilityIdentifier(AccessibilityIdentifier.Feed.searchAuthor)
                    Button {
                        onChange(nil)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.tint)
                            .frame(width: 36, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Clear author")
                    .accessibilityIdentifier(AccessibilityIdentifier.Feed.clearSearchAuthor)
                }
                .font(.subheadline)
                .background { Capsule().fill(.tint.opacity(0.15)).padding(.vertical, 7) }
            } else {
                Button {
                    draftUsername = ""
                    editing = true
                } label: {
                    Label("Author", systemImage: "person")
                        .lineLimit(1)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel("Author")
                .accessibilityValue("")
                .accessibilityIdentifier(AccessibilityIdentifier.Feed.searchAuthor)
            }
        }
        .alert("Filter by Author", isPresented: $editing) {
            TextField("Username", text: $draftUsername)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier(AccessibilityIdentifier.Feed.authorField)
            Button("Cancel", role: .cancel) {}
            Button("Apply") {
                guard User.isValidUsername(trimmedDraft) else { return }
                onChange(trimmedDraft)
            }
            .disabled(!User.isValidUsername(trimmedDraft))
        } message: {
            Text("Usernames are case sensitive.")
        }
    }
}

private extension SearchSort {
    var displayName: String {
        switch self {
        case .popular:
            "Popular"
        case .recent:
            "Recent"
        }
    }
}

private extension SearchDateRange {
    var displayName: String {
        switch self {
        case .allTime:
            "All Time"
        case .last24Hours:
            "Last 24 Hours"
        case .pastWeek:
            "Past Week"
        case .pastMonth:
            "Past Month"
        case .pastYear:
            "Past Year"
        }
    }
}
