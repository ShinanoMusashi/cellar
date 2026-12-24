import SwiftUI
import CellarCore

struct ContentView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        NavigationSplitView {
            List(model.prefixes, selection: $model.selectedID) { lp in
                HStack {
                    Image(systemName: lp.source == "whisky" ? "shippingbox" : "cube.box")
                        .foregroundStyle(lp.source == "whisky" ? .orange : .accentColor)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(lp.name).lineLimit(1)
                        Text(lp.source).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .tag(lp.id)
            }
            .navigationTitle("Library")
            .frame(minWidth: 220)
            .onChange(of: model.selectedID) { _ in model.selectCurrent() }
        } detail: {
            detail
        }
        .onAppear { if model.prefixes.isEmpty { model.reload() } }
    }

    @ViewBuilder private var detail: some View {
        if let lp = model.selected {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading) {
                        Text(lp.name).font(.title2).bold()
                        Text("runtime: \(model.runtimeLabel)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { model.rescan() } label: { Label("Rescan", systemImage: "arrow.clockwise") }
                }

                if !model.backends.isEmpty {
                    HStack(spacing: 8) {
                        Text("Graphics").font(.callout).foregroundStyle(.secondary)
                        Picker("", selection: Binding(
                            get: { model.config.graphics ?? model.backends.first ?? "" },
                            set: { model.setBackend($0) })) {
                            ForEach(model.backends, id: \.self) { Text($0).tag($0) }
                        }
                        .pickerStyle(.segmented).labelsHidden().fixedSize()
                    }
                }

                Divider()

                if model.scanning {
                    HStack { ProgressView().controlSize(.small); Text("scanning games…") }
                } else if model.games.isEmpty {
                    Text("No games found in this prefix.").foregroundStyle(.secondary)
                } else {
                    List(model.games) { g in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(g.name)
                                Text(g.exePath.replacingOccurrences(of: lp.prefix.root.path + "/drive_c/", with: ""))
                                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                            }
                            if g.kind == "UE" { Text("UE").font(.caption2).padding(.horizontal, 5).padding(.vertical, 1).background(.quaternary, in: Capsule()) }
                            Spacer()
                            Button {
                                model.launch(g)
                            } label: {
                                if model.running.contains(g.exePath) { ProgressView().controlSize(.small) }
                                else { Label("Launch", systemImage: "play.fill") }
                            }
                            .disabled(model.running.contains(g.exePath))
                        }
                        .padding(.vertical, 2)
                    }
                }
                Spacer()
                Text(model.status).font(.caption).foregroundStyle(.secondary)
            }
            .padding()
        } else {
            Text("Select a prefix").foregroundStyle(.secondary)
        }
    }
}
