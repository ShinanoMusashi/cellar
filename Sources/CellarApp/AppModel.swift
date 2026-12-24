import Foundation
import CellarCore

/// A prefix shown in the library (a cellar prefix or a Whisky bottle).
struct LibraryPrefix: Identifiable, Hashable {
    var id: String { prefix.root.path }
    let prefix: Prefix
    let source: String           // "cellar" | "whisky"
    var name: String { prefix.name }
    static func == (l: LibraryPrefix, r: LibraryPrefix) -> Bool { l.id == r.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

final class AppModel: ObservableObject {
    @Published var prefixes: [LibraryPrefix] = []
    @Published var selectedID: String?
    @Published var games: [GameEntry] = []
    @Published var config = PrefixConfig()
    @Published var runtimeLabel = "—"
    @Published var backends: [String] = []
    @Published var status = "ready"
    @Published var scanning = false
    @Published var running: Set<String> = []     // exe paths currently launched

    var selected: LibraryPrefix? { prefixes.first { $0.id == selectedID } }

    func reload() {
        var list: [LibraryPrefix] = []
        list += PrefixStore.makeDefault().listPrefixes().map { LibraryPrefix(prefix: $0, source: "cellar") }
        list += WhiskyBottles.list().map { LibraryPrefix(prefix: $0, source: "whisky") }
        prefixes = list
        if selectedID == nil || selected == nil { selectedID = list.first?.id }
        selectCurrent()
    }

    func selectCurrent() {
        guard let lp = selected else { games = []; backends = []; runtimeLabel = "—"; return }
        config = PrefixConfig.load(for: lp.prefix)
        let rt = resolveRuntime(for: config)
        runtimeLabel = rt.map { "\($0.kind.rawValue) · \($0.versionString() ?? "?")" } ?? "no runtime"
        backends = rt?.backends ?? []
        rescan()
    }

    func rescan() {
        guard let lp = selected else { return }
        scanning = true; games = []
        let prefix = lp.prefix
        DispatchQueue.global(qos: .userInitiated).async {
            let found = GameScanner.games(in: prefix)
            DispatchQueue.main.async {
                guard self.selected?.prefix.root == prefix.root else { return }
                self.games = found; self.scanning = false
                self.status = "\(found.count) game(s) in \(prefix.name)"
            }
        }
    }

    func setBackend(_ b: String) {
        guard let lp = selected, let rt = resolveRuntime(for: config) else { return }
        do {
            try rt.select(backend: b, in: lp.prefix)
            var c = config; c.graphics = b; if c.runtime == nil { c.runtime = rt.kind }
            try c.save(for: lp.prefix); config = c
            status = "backend → \(b)"
        } catch { status = "backend failed: \(error)" }
    }

    func launch(_ game: GameEntry) {
        guard let lp = selected, let rt = resolveRuntime(for: config) else { return }
        status = "launching \(game.name)…"
        running.insert(game.exePath)
        let prefix = lp.prefix, cfg = config
        DispatchQueue.global(qos: .userInitiated).async {
            var extra = rt.launchEnv(backend: cfg.graphics)
            extra["MTL_HUD_ENABLED"] = "1"
            let wd = URL(fileURLWithPath: game.exePath).deletingLastPathComponent()
            _ = try? rt.run([game.exePath], prefix: prefix, extra: extra, workingDirectory: wd)
            DispatchQueue.main.async {
                self.running.remove(game.exePath)
                self.status = "\(game.name) exited"
            }
        }
    }
}
