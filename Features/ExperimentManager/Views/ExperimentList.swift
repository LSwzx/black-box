import SwiftUI
import BlackBoxApplication

struct ExperimentList: View {
    let language: InterfaceLanguage
    @Environment(Library.self) private var library
    @State private var model = ExperimentListModel()

    var body: some View {
        let visible = model.matching(library.rows)
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("Experiments").font(.largeTitle.bold())
                if visible.isEmpty {
                    ContentUnavailableView(model.query.isEmpty ? LocalizedStringKey("No experiments yet") : "No matching experiments",
                                           systemImage: "tray")
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(visible, id: \.id) { item in
                            ExperimentRow(item: item)
                            if item.id != visible.last?.id { Divider().padding(.leading, 66) }
                        }
                    }.surface()
                }
            }.padding(32)
        }
        .searchable(text: $model.query, prompt: Text(verbatim: language.string("Search experiments")))
    }
}

struct ExperimentRow: View {
    let item: LibraryRow
    @Environment(Library.self) private var library

    var body: some View {
        NavigationLink(value: item.id) {
            HStack(spacing: 14) {
                Image(systemName: item.issue == nil ? "square.stack.3d.up" : "exclamationmark.triangle")
                    .font(.title3).foregroundStyle(Color.accentColor)
                    .frame(width: 36, height: 36).background(Color.accentColor.opacity(0.1), in: .rect(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 4) {
                    (item.name.map { Text(verbatim: $0) } ?? Text("Unavailable experiment")).font(.headline).lineLimit(1)
                    if let created = item.created {
                        Text(created, format: .dateTime.month().day().year().hour().minute())
                            .foregroundStyle(.secondary).font(.caption)
                    } else {
                        Text("The saved files could not be read.").foregroundStyle(.secondary)
                    }
                }
                if item.id == library.exampleID { Text("Example").font(.caption).foregroundStyle(.secondary) }
                Spacer()
                StatusLabel(status: item.status?.rawValue ?? "unavailable")
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
            }.padding(16).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(item.issue != nil)
    }
}

struct StatusLabel: View {
    let status: String
    var body: some View {
        let color: Color = switch status {
        case "completed": Lab.mint
        case "failed", "unavailable": .orange
        default: .secondary
        }
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(LocalizedStringKey(status.capitalized)).font(.caption.weight(.medium))
        }.fixedSize()
    }
}
