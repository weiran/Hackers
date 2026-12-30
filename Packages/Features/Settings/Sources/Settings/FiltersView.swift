//
//  FiltersView.swift
//  Settings
//

import DesignSystem
import Domain
import Shared
import SwiftUI

public struct FiltersView: View {
    @State private var viewModel: FiltersViewModel
    @State private var showingAddPhrase = false
    @State private var showingAddDomain = false
    @State private var draftPhrase = ""
    @State private var draftDomain = ""

    public init(viewModel: FiltersViewModel = FiltersViewModel()) {
        _viewModel = State(initialValue: viewModel)
    }

    public var body: some View {
        List {
            Section {
                ForEach(viewModel.phrases, id: \.self) { phrase in
                    Text(phrase)
                        .accessibilityIdentifier(AccessibilityIdentifier.Filters.phrase(phrase))
                }
                .onDelete { offsets in
                    Task { await viewModel.removePhrases(at: offsets) }
                }

                Button {
                    draftPhrase = ""
                    showingAddPhrase = true
                } label: {
                    Label("Add Word or Phrase", systemImage: "plus")
                        .foregroundStyle(AppColors.appTintColor)
                }
                .accessibilityIdentifier(AccessibilityIdentifier.Filters.addPhrase)
            } header: {
                Text("Words and Phrases")
                    .textCase(nil)
            }

            Section {
                ForEach(viewModel.domains, id: \.self) { domain in
                    Text(domain)
                        .accessibilityIdentifier(AccessibilityIdentifier.Filters.domain(domain))
                }
                .onDelete { offsets in
                    Task { await viewModel.removeDomains(at: offsets) }
                }

                Button {
                    draftDomain = ""
                    showingAddDomain = true
                } label: {
                    Label("Add Domain", systemImage: "plus")
                        .foregroundStyle(AppColors.appTintColor)
                }
                .accessibilityIdentifier(AccessibilityIdentifier.Filters.addDomain)
            } header: {
                Text("Domains")
                    .textCase(nil)
            } footer: {
                Text("Matching stories are hidden from your feeds.")
            }
        }
        .listStyle(.insetGrouped)
        .accessibilityIdentifier(AccessibilityIdentifier.Filters.list)
        .navigationTitle("Filters")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await viewModel.load()
        }
        .alert("Add Word or Phrase", isPresented: $showingAddPhrase) {
            TextField("Word or phrase", text: $draftPhrase)
                .accessibilityIdentifier(AccessibilityIdentifier.Filters.phraseField)
            Button("Cancel", role: .cancel) {}
            Button("Add") {
                let value = draftPhrase
                draftPhrase = ""
                Task { _ = await viewModel.addPhrase(value) }
            }
            .disabled(!viewModel.canAddPhrase(draftPhrase))
        } message: {
            Text("Matches whole words in story titles.")
        }
        .alert("Add Domain", isPresented: $showingAddDomain) {
            TextField("example.com", text: $draftDomain)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .accessibilityIdentifier(AccessibilityIdentifier.Filters.domainField)
            Button("Cancel", role: .cancel) {}
            Button("Add") {
                let value = draftDomain
                draftDomain = ""
                Task { _ = await viewModel.addDomain(value) }
            }
            .disabled(!viewModel.canAddDomain(draftDomain))
        } message: {
            Text("Includes subdomains. You can also paste a URL.")
        }
        .alert(
            "Filters Error",
            isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: { if !$0 { viewModel.clearError() } }
            )
        ) {
            Button("OK") { viewModel.clearError() }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }
}

public struct FiltersSheet: View {
    @Environment(\.dismiss) private var dismiss
    private let viewModel: FiltersViewModel

    public init(viewModel: FiltersViewModel = FiltersViewModel()) {
        self.viewModel = viewModel
    }

    public var body: some View {
        NavigationStack {
            FiltersView(viewModel: viewModel)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                        }
                        .accessibilityLabel("Close")
                        .accessibilityIdentifier(AccessibilityIdentifier.Filters.close)
                    }
                }
        }
    }
}
