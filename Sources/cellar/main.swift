import ArgumentParser
import CellarCore
import Foundation

@main
struct Cellar: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "cellar",
        abstract: "Proton for macOS — run Windows games on Apple Silicon by translating, not emulating.",
        subcommands: [Doctor.self, Create.self, Run.self, Backend.self, Demo.self],
        defaultSubcommand: Doctor.self
    )
}

/// Demo the stack by running a benchmark/game in a prefix through a chosen backend.
/// Finds a known demo exe (GravityMark) under the prefix if no exe is given.
struct Demo: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Demo: launch a benchmark/game through a graphics backend and show where to read perf.")
    @Option(help: "Prefix to use.") var prefix: String = "ms1"
    @Option(help: "Backend: dxvk | vkd3d | mullion | d3dmetal.") var backend: String?
    @Argument(help: "Optional .exe path; defaults to GravityMark in the prefix.") var exe: String?
    @Argument(parsing: .captureForPassthrough, help: "Extra args for the exe.") var args: [String] = []

    func run() throws {
        let store = PrefixStore.makeDefault()
        guard store.isInitialized(prefix) else {
            throw CleanExit.message("Prefix '\(prefix)' not found. Create it first (cellar create \(prefix)).")
        }
        let p = store.prefix(prefix)
        var cfg = PrefixConfig.load(for: p)
        let wine = try runtime(for: cfg)

        if let b = backend {
            try wine.select(backend: b, in: p)
            cfg.graphics = b
            try cfg.save(for: p)
        }

        // Locate the demo exe (default: bundled GravityMark benchmark).
        let target: String
        if let e = exe { target = e }
        else if let g = findGravityMark(in: p) { target = g }
        else { throw CleanExit.message("No exe given and GravityMark not found in '\(prefix)'.") }

        let defaultArgs = exe == nil
            ? ["-d3d11", "-benchmark", "-width", "1280", "-height", "720", "-fullscreen", "0"]
            : args
        let extra = wine.launchEnv(backend: cfg.graphics)
            .merging(["MTL_HUD_ENABLED": "1"]) { a, _ in a }
        let workdir = URL(fileURLWithPath: target).deletingLastPathComponent()

        print("▶︎ demo: \(URL(fileURLWithPath: target).lastPathComponent)")
        print("   prefix=\(prefix)  runtime=\(wine.kind.rawValue)  backend=\(cfg.graphics ?? "default")")
        print("   read FPS on the on-screen HUD (Metal HUD + any in-app counter); Ctrl-C to stop.")
        if cfg.graphics == "dxvk" {
            print("   DXVK log → \(p.root.appendingPathComponent("dxvklogs").path) (set DXVK_LOG_PATH there)")
        }
        let code = try wine.run([target] + defaultArgs, prefix: p, extra: extra, workingDirectory: workdir)
        if code != 0 { throw ExitCode(code) }
    }

    private func findGravityMark(in prefix: Prefix) -> String? {
        let candidates = [
            "drive_c/Program Files/GravityMark/bin/GravityMark.exe",
            "drive_c/Program Files (x86)/GravityMark/bin/GravityMark.exe",
        ]
        for c in candidates {
            let u = prefix.root.appendingPathComponent(c)
            if FileManager.default.fileExists(atPath: u.path) { return u.path }
        }
        return nil
    }
}

/// Verify the whole stack is present: Rosetta, Wine runtimes, graphics.
struct Doctor: ParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Check that the translation stack is installed.")
    func run() throws {
        func line(_ ok: Bool, _ label: String, _ detail: String = "") {
            print("  \(ok ? "✅" : "❌") \(label)\(detail.isEmpty ? "" : "  — \(detail)")")
        }
        print("cellar doctor — translation stack")
        line(RosettaBackend().isAvailable(), "Rosetta 2 (CPU x86-64→arm64)")

        let ms = WineRuntime.metalsharp()
        line(ms != nil, "MetalSharp Wine (newer; FEX-less, GRAPHICS_BACKEND)",
             ms.map { "\($0.versionString() ?? "found") — backends: \($0.backends.joined(separator: "/"))" } ?? "not in ./runtimes")
        let wh = WineRuntime.whisky()
        line(wh != nil, "Whisky GPTK Wine (fallback)",
             wh.map { "\($0.versionString() ?? "found") — backends: \($0.backends.joined(separator: "/"))" } ?? "not installed")

        let mvk = ["/opt/homebrew/lib/libMoltenVK.dylib", "/usr/local/lib/libMoltenVK.dylib"]
            .first { FileManager.default.fileExists(atPath: $0) }
        line(mvk != nil, "MoltenVK (system, for DXVK on Whisky)", mvk ?? "not installed")

        if ms == nil && wh == nil {
            print("\nNo Wine found. Set $CELLAR_WINE_ROOT, add a MetalSharp app under ./runtimes, or install Whisky.")
        }
    }
}

/// Resolve the runtime a prefix should use (recorded in its config; old prefixes
/// predating the field are treated as Whisky).
private func runtime(for cfg: PrefixConfig) throws -> WineRuntime {
    let want = cfg.runtime ?? .whisky
    if let r = WineRuntime.discover(kind: want) { return r }
    if let r = WineRuntime.discover() { return r }   // any available
    throw CleanExit.message("No Wine runtime found. See 'cellar doctor'.")
}

/// Create (wineboot) a new game prefix with a chosen runtime.
struct Create: ParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Create a new prefix.")
    @Argument(help: "Prefix name.") var name: String
    @Option(help: "Wine runtime: metalsharp | whisky (default: metalsharp if present).") var runtime: String?
    func run() throws {
        let kind: WineKind = (runtime.map { WineKind(rawValue: $0) } ?? nil)
            ?? (WineRuntime.metalsharp() != nil ? .metalsharp : .whisky)
        guard let wine = WineRuntime.discover(kind: kind) else {
            throw CleanExit.message("Runtime '\(kind.rawValue)' not available. See 'cellar doctor'.")
        }
        let store = PrefixStore.makeDefault()
        if store.isInitialized(name) {
            print("Prefix '\(name)' already exists at \(store.prefix(name).root.path)")
            return
        }
        let prefix = store.prefix(name)
        try FileManager.default.createDirectory(at: prefix.root, withIntermediateDirectories: true)
        print("Initializing prefix '\(name)' (\(kind.rawValue), \(wine.versionString() ?? "?")) …")
        let code = try wine.run(["wineboot", "--init"], prefix: prefix)
        guard store.isInitialized(name) else {
            throw CleanExit.message("wineboot did not produce drive_c (exit \(code)).")
        }
        var cfg = PrefixConfig.load(for: prefix)
        cfg.runtime = kind
        try cfg.save(for: prefix)
        print("✅ prefix '\(name)' ready on \(kind.rawValue).")
    }
}

/// Run an executable inside a prefix (e.g. `cellar run poc cmd /c ver`).
struct Run: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Run/launch an .exe inside a prefix (applies the prefix's graphics backend).",
        aliases: ["launch"])
    @Argument(help: "Prefix name.") var prefix: String
    @Argument(help: "Executable, e.g. notepad or a .exe path.") var exe: String
    @Argument(parsing: .captureForPassthrough, help: "Arguments passed to the executable (dashes allowed).") var args: [String] = []
    func run() throws {
        let store = PrefixStore.makeDefault()
        guard store.isInitialized(prefix) else {
            throw CleanExit.message("Prefix '\(prefix)' not found. Run: cellar create \(prefix)")
        }
        let p = store.prefix(prefix)
        let cfg = PrefixConfig.load(for: p)
        let wine = try runtime(for: cfg)

        // Apply the prefix's selected graphics backend (runtime decides how).
        let extra = wine.launchEnv(backend: cfg.graphics)

        // Run the game from its own folder so relative data paths resolve.
        var workdir: URL? = nil
        if exe.contains("/"), FileManager.default.fileExists(atPath: exe) {
            workdir = URL(fileURLWithPath: exe).deletingLastPathComponent()
        }

        let code = try wine.run([exe] + args, prefix: p, extra: extra, workingDirectory: workdir)
        if code != 0 { throw ExitCode(code) }
    }
}

/// Select (and for Whisky, install) a graphics backend in a prefix.
struct Backend: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Select the graphics backend. MetalSharp: dxvk|vkd3d|mullion|d3dmetal; Whisky: dxvk|d3dmetal.")
    @Argument(help: "Prefix name.") var prefix: String
    @Argument(help: "Backend id.") var backend: String
    func run() throws {
        let store = PrefixStore.makeDefault()
        guard store.isInitialized(prefix) else {
            throw CleanExit.message("Prefix '\(prefix)' not found. Run: cellar create \(prefix)")
        }
        let p = store.prefix(prefix)
        var cfg = PrefixConfig.load(for: p)
        let wine = try runtime(for: cfg)
        print("Selecting '\(backend)' for '\(prefix)' (\(wine.kind.rawValue)) …")
        try wine.select(backend: backend, in: p)   // validates + installs if needed
        cfg.graphics = backend
        try cfg.save(for: p)
        print("✅ '\(backend)' selected. Launch env: \(wine.launchEnv(backend: backend)).")
    }
}
