import BlackBoxApplication
import SwiftUI

struct ExperimentPicker<Content: View>: View {
    @Binding var selection: UUID?
    @Environment(Library.self) private var library
    @Environment(Navigation.self) private var route
    let title: LocalizedStringKey
    @ViewBuilder let content: (UUID) -> Content

    var body: some View {
        let rows = library.readable
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text(title).font(.largeTitle.bold())
                if rows.isEmpty {
                    ContentUnavailableView("No readable experiments", systemImage: "tray")
                } else {
                    Picker("Experiment", selection: Binding(get: { selection ?? rows[0].id }, set: { selection = $0; route.focus = $0 })) {
                        ForEach(rows, id: \.id) { row in
                            (row.name.map { Text(verbatim: $0) } ?? Text("Untitled")).tag(row.id)
                        }
                    }.controlSize(.large).frame(maxWidth: 440, alignment: .leading)
                    if let selection { content(selection) }
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(Lab.inset)
        }
        .onChange(of: rows.map(\.id), initial: true) { _, ids in
            if let focus = route.focus, ids.contains(focus) { selection = focus }
            else if !ids.contains(where: { $0 == selection }) { selection = ids.first }
        }
    }
}
