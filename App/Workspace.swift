import SwiftUI

struct Workspace: View {
    @State private var library = Library()

    var body: some View {
        Group {
            if let error = library.error {
                ContentUnavailableView {
                    Label("Library unavailable", systemImage: "externaldrive.badge.exclamationmark")
                } description: { Text(error) } actions: {
                    Button("Try Again") { Task { await library.refresh() } }
                }
            } else if let api = library.api, !library.loading {
                NavigationStack {
                    ExperimentList()
                        .navigationDestination(for: UUID.self) { id in
                            ExperimentDetail(id: id, api: api.experiments)
                        }
                }
            } else {
                ProgressView("Opening your experiments…")
            }
        }
        .environment(library)
        .task { await library.refresh() }
    }
}
