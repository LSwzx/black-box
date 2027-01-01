import SwiftUI
import BlackBoxApplication

enum Page: String, CaseIterable, Identifiable {
    case dashboard = "Dashboard"
    case library = "Experiments"
    case builder = "Network Builder"
    case monitor = "Training Monitor"
    case researcher = "Researcher"

    var id: Self { self }
    var icon: String {
        switch self {
        case .dashboard: "square.grid.2x2"
        case .library: "tray.full"
        case .builder: "point.3.connected.trianglepath.dotted"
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
        focus = experiment
        self.page = page
    }
}

struct Workspace: View {
    @Binding var language: InterfaceLanguage
    @State private var library = Library()
    @State private var route = Navigation()

    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 9) {
                    Image(nsImage: NSApplication.shared.applicationIconImage)
                        .resizable().frame(width: 38, height: 38)
                    Text("Black Box").font(.system(size: 19, weight: .bold))
                }.padding(.top, 12).padding(.bottom, 18)
                groupTitle("Workspace")
                link(.dashboard)
                link(.library)
                groupTitle("Lab").padding(.top, 18)
                link(.builder)
                link(.monitor)
                link(.researcher)
                Spacer()
                LanguagePicker(language: $language, title: language.string("Language"))
                    .padding(.horizontal, 8)
                Label("Local workspace", systemImage: "internaldrive")
                    .font(.callout).foregroundStyle(.secondary).padding(10)
            }
            .padding(.horizontal, 12).padding(.bottom, 10)
            .navigationSplitViewColumnWidth(min: 200, ideal: 214, max: 265)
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
                        case .builder: NetworkBuilder(api: api.experiments)
                        case .monitor: TrainingMonitor(api: api.training)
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
                        Button("New Experiment", systemImage: "plus") { route.show(.builder) }
                            .labelStyle(.titleAndIcon).keyboardShortcut("n", modifiers: .command)
                    }
                }
            }
        }
        .navigationSplitViewStyle(.balanced)
        .environment(library)
        .environment(route)
        .task { await library.refresh() }
    }

    private func groupTitle(_ title: LocalizedStringKey) -> some View {
        Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            .padding(.leading, 10).padding(.bottom, 3)
    }

    private func link(_ page: Page) -> some View {
        let selected = route.page == page
        return Button { route.show(page) } label: {
            HStack(spacing: 9) {
                Image(systemName: page.icon).frame(width: 18)
                    .foregroundStyle(selected ? Color.white : Color.accentColor)
                Text(LocalizedStringKey(page.rawValue)).lineLimit(1)
                Spacer(minLength: 0)
                if page == .library {
                    Text(String(library.rows.count)).font(.caption.monospacedDigit())
                        .opacity(0.8)
                }
            }
            .font(.system(size: 13, weight: selected ? .semibold : .regular))
            .padding(.horizontal, 10).frame(height: 35)
            .foregroundStyle(selected ? Color.white : Color.primary)
            .background(selected ? Lab.blue : Color.clear, in: .rect(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
