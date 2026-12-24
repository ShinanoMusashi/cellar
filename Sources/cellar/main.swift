import ArgumentParser
import CellarCore
import Foundation

@main
struct Cellar: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "cellar",
        abstract: "Proton for macOS — run Windows games on Apple Silicon by translating, not emulating.",
        subcommands: [Doctor.self, Create.self, Run.self, Backend.self],
        defaultSubcommand: Doctor.self
    )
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
    static let configuration = CommandConfiguration(abstract: "Run an .exe inside a prefix.")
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

        // Apply the prefix's selected graphics backend.
        var extra: [String: String] = [:]
        if let g = cfg.graphics {
            switch wine.kind {
            case .metalsharp:
                // The MetalSharp Wine routes d3d DLLs by this env at process init.
                extra["GRAPHICS_BACKEND"] = g
            case .whisky:
                if let backend = graphicsBackend(id: g) {
                    let frag = backend.wineDLLOverrides()
                    if !frag.isEmpty { extra["WINEDLLOVERRIDES"] = frag + ";mscoree,mshtml=" }
                    for (k, v) in backend.env() { extra[k] = v }
                }
            }
        }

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
        guard wine.backends.contains(backend) else {
            throw CleanExit.message("Backend '\(backend)' not valid for \(wine.kind.rawValue). "
                + "Options: \(wine.backends.joined(separator: " | ")).")
        }
        switch wine.kind {
        case .metalsharp:
            // No files to move — the runtime selects via GRAPHICS_BACKEND at launch.
            print("Selecting '\(backend)' for '\(prefix)' (MetalSharp: GRAPHICS_BACKEND=\(backend)).")
        case .whisky:
            guard let impl = graphicsBackend(id: backend) else {
                throw CleanExit.message("Unknown backend '\(backend)'.")
            }
            print("Installing '\(backend)' into '\(prefix)' …")
            try impl.install(into: p)
            print("  WINEDLLOVERRIDES: \(impl.wineDLLOverrides()).")
        }
        cfg.graphics = backend
        try cfg.save(for: p)
        print("✅ '\(backend)' selected for '\(prefix)'.")
    }
}
