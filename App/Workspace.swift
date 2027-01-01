import SwiftUI
import BlackBoxApplication

enum Page: String, CaseIterable, Identifiable {
    case dashboard = "Dashboard"
    case explore = "Explore Network"
    case library = "Experiments"
    case builder = "Create Experiment"
    case monitor = "Training Monitor"
    case researcher = "Researcher"

    var id: Self { self }
    var icon: String {
        switch self {
        case .dashboard: "square.grid.2x2"
        case .explore: "point.3.connected.trianglepath.dotted"
        case .library: "tray.full"
        case .builder: "plus.square"
        case .monitor: "waveform.path.ecg"
        case .researcher: "sparkles"
        }
    }
}

@MainActor @Observable
final class Navigation {
    var page: Page = .dashboard
    var path: [UUID] = []
    var focus: UUID?

    func show(_ page: Page, experiment: UUID? = nil) {
        path = []
        if let experiment { focus = experiment }
        self.page = page
    }
}

struct Workspace: View {
    @Binding var language: InterfaceLanguage
    @State private var library = Library()
    @State private var monitor = MonitorModel()
    @Bindable var route: Navigation

    var body: some View {
        NavigationSplitView {
            List(selection: Binding<Page?>(get: { route.page }, set: { value in
                if let value, value != route.page { route.show(value) }
            })) {
                Section("Workspace") {
                    link(.dashboard)
                    link(.library).badge(library.rows.count)
                }
                Section("Lab") {
                    link(.explore)
                    link(.builder)
                    link(.monitor)
                    link(.researcher)
                }
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
            .background(.background)
            .navigationSplitViewColumnWidth(min: 176, ideal: 198, max: 245)
            .safeAreaInset(edge: .bottom) {
                LanguagePicker(language: $language, title: language.string("Language"))
                    .padding(14)
            }
        } detail: {
            NavigationStack(path: $route.path) {
                Group {
                    if let error = library.error {
                        ContentUnavailableView {
                            Label("Library unavailable", systemImage: "externaldrive.badge.exclamationmark")
                        } description: { Text(LocalizedStringKey(error)) } actions: {
                            Button("Try Again") { Task { await library.refresh() } }
                        }
                    } else if let api = library.api {
                        switch route.page {
                        case .dashboard: Dashboard(api: api.experiments)
                        case .library: ExperimentList(language: language)
                        case .explore: NetworkExplorer(api: api)
                        case .builder: NetworkBuilder(api: api.experiments)
                        case .monitor: TrainingMonitor(api: api)
                        case .researcher: ResearcherView(api: api.analysis)
                        }
                    } else {
                        ProgressView("Opening your experiments…")
                    }
                }
                .navigationTitle(language.string(route.page.rawValue))
                .navigationDestination(for: UUID.self) { id in
                    if let api = library.api {
                        ExperimentDetail(id: id, api: api.experiments)
                    }
                }
            }
            .toolbar {
                if route.page != .builder || !route.path.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Create Experiment", systemImage: "plus") { route.show(.builder) }
                            .labelStyle(.titleAndIcon)
                    }
                }
            }
        }
        .navigationSplitViewStyle(.balanced)
        .environment(library)
        .environment(monitor)
        .environment(route)
        .task { await library.refresh() }
    }

    private func link(_ page: Page) -> some View {
        Button {
            route.show(page)
        } label: {
            Label(LocalizedStringKey(page.rawValue), systemImage: page.icon)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .tag(page)
        .listRowSeparator(.hidden)
    }
}
