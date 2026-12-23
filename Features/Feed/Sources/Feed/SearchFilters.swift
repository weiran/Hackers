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

    var body: some View {
        HStack(spacing: 0) {
            Button {
                editing = true
            } label: {
                Label(author ?? "Author", systemImage: "person")
                    .foregroundStyle(AppColors.appTintColor)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.leading, 10)
                    .padding(.trailing, author == nil ? 10 : 0)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Author")
            .accessibilityValue(author ?? "")
            .accessibilityIdentifier(AccessibilityIdentifier.Feed.searchAuthor)
            .popover(isPresented: $editing) {
                AuthorEntry(username: author ?? "") { username in
                    editing = false
                    onChange(username)
                }
                .presentationCompactAdaptation(.popover)
            }
            if author != nil {
                Button {
                    onChange(nil)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(AppColors.appTintColor)
                        .frame(width: 36, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Clear author")
                .accessibilityIdentifier(AccessibilityIdentifier.Feed.clearSearchAuthor)
            }
        }
        .font(.subheadline)
        .background { Capsule().fill(.background).padding(.vertical, 7) }
    }
}

private struct AuthorEntry: View {
    @State private var username: String
    let apply: (String) -> Void

    init(username: String, apply: @escaping (String) -> Void) {
        _username = State(initialValue: username)
        self.apply = apply
    }

    @FocusState private var focused: Bool

    private var value: String { username.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Author").font(.headline)
            TextField("Username", text: $username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .submitLabel(.search)
                .onSubmit { if User.isValidUsername(value) { apply(value) } }
                .accessibilityIdentifier(AccessibilityIdentifier.Feed.authorField)
            if !value.isEmpty && !User.isValidUsername(value) {
                Text("Use letters, numbers, dashes or underscores.")
                    .font(.footnote)
            }
            Button("Apply") { apply(value) }
                .buttonStyle(.borderedProminent)
                .disabled(!User.isValidUsername(value))
        }
        .frame(idealWidth: 240)
        .padding()
        .onAppear { focused = true }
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
