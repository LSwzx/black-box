import SwiftUI
import BlackBoxApplication

struct Dashboard: View {
    let api: Experiments
    @Environment(Library.self) private var library
    @Environment(Navigation.self) private var route
    @State private var model = DashboardModel()

    var body: some View {
        let latestID = library.readable.first?.id
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Black Box").font(.system(size: 32, weight: .bold))
                    Spacer()
                    Group {
                        if library.rows.count == 1 { Text("1 local experiment") }
                        else { Text("\(library.rows.count) local experiments") }
                    }
                    .foregroundStyle(.secondary)
                }
                if let latest = model.latest {
                    NetworkPanel(widths: latest.config.widths) {
                        VStack(alignment: .leading, spacing: 13) {
                            HStack(spacing: 9) {
                                Text(latest.id == library.exampleID ? LocalizedStringKey("Bundled example") : "Latest experiment")
                                    .overline().foregroundStyle(.white.opacity(0.7))
                                StatusLabel(status: latest.status.rawValue)
                            }
                            Text(latest.name).font(.system(size: 28, weight: .semibold)).lineLimit(2)
                            Text("\(latest.history.count) of \(latest.config.training.epochs) epochs   ·   \(Text(LocalizedStringKey(latest.optimizerTitle)))")
                                .foregroundStyle(.white.opacity(0.76))
                            NavigationLink(value: latest.id) {
                                Label("Open experiment", systemImage: "arrow.right")
                                    .labelStyle(.titleAndIcon)
                                    .font(.headline).foregroundStyle(Lab.ink)
                                    .padding(.horizontal, 16).padding(.vertical, 9)
                                    .background(.white, in: .capsule)
                            }.buttonStyle(.plain).padding(.top, 5)
                        }
                    }
                } else if model.failed || latestID == nil {
                    ContentUnavailableView {
                        Label(model.failed ? LocalizedStringKey("Experiment unavailable") : "Start an experiment", systemImage: "square.stack.3d.up")
                    } actions: {
                        Button("New Experiment") { route.show(.builder) }
                    }.frame(minHeight: 210).surface()
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 210)
                }
                HStack(alignment: .top, spacing: 18) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Recent experiments").font(.title3.bold())
                            Spacer()
                            Button("View all") { route.show(.library) }.buttonStyle(.link)
                        }.padding(.horizontal, 18).padding(.top, 18)
                        ForEach(library.rows.prefix(3), id: \.id) { item in
                            Divider().padding(.horizontal, 16)
                            ExperimentRow(item: item)
                        }
                        Spacer(minLength: 0)
                        Button { route.show(.builder) } label: {
                            Label("New experiment", systemImage: "plus.circle")
                        }.buttonStyle(.link).padding([.horizontal, .bottom], 18)
                    }.frame(maxWidth: .infinity, minHeight: 238, alignment: .topLeading).surface()
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text("Training loss").font(.title3.bold())
                            Spacer()
                            Image(systemName: "chart.xyaxis.line").foregroundStyle(.secondary)
                        }
                        if let record = model.latest, !record.history.isEmpty {
                            LossPlot(points: record.history.map { LossPoint(epoch: $0.epoch, loss: $0.training.dataLoss) })
                        } else {
                            Text("Loss will appear after training.").foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, minHeight: 110)
                        }
                        Button { route.show(.researcher, experiment: latestID) } label: {
                            Label("Open Researcher", systemImage: "sparkles")
                        }.buttonStyle(.link)
                    }.padding(18).frame(maxWidth: .infinity, minHeight: 238).surface()
                }
            }.padding(30)
        }
        .task(id: latestID) { await model.load(latestID, from: api) }
    }
}
