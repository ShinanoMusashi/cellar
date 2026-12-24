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

/// Verify the whole stack is present: Rosetta, Wine, graphics backends.
struct Doctor: ParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Check that the translation stack is installed.")
    func run() throws {
        func line(_ ok: Bool, _ label: String, _ detail: String = "") {
            print("  \(ok ? "✅" : "❌") \(label)\(detail.isEmpty ? "" : "  — \(detail)")")
        }
        print("cellar doctor — translation stack")

        // CPU layer
        let rosetta = RosettaBackend()
        line(rosetta.isAvailable(), "Rosetta 2 (CPU x86-64→arm64)")

        // OS-API layer
        let wine = WineRuntime.discover()
        line(wine != nil, "Wine (OS API)", wine.map { "\($0.versionString() ?? "found") @ \($0.root.path)" } ?? "not found")

        // GPU layer — Backend A (D3DMetal) presence is local-only (never shipped)
        if let wine {
            let d3dm = FileManager.default.fileExists(atPath: wine.d3dMetalFramework.path)
            line(d3dm, "Backend A: D3DMetal (DX→Metal)", d3dm ? "present (local)" : "not fetched")
        }
        // GPU layer — Backend B (open): MoltenVK provides Vulkan→Metal
        let mvk = ["/opt/homebrew/lib/libMoltenVK.dylib", "/usr/local/lib/libMoltenVK.dylib"]
            .first { FileManager.default.fileExists(atPath: $0) }
        line(mvk != nil, "Backend B: MoltenVK (Vulkan→Metal)", mvk ?? "not installed")

        if wine == nil {
            print("\nNo Wine found. Set $CELLAR_WINE_ROOT or install one (see tools/bootstrap.sh).")
        }
    }
}

/// Create (wineboot) a new game prefix — a fake C:\ drive.
struct Create: ParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Create a new prefix.")
    @Argument(help: "Prefix name.") var name: String
    func run() throws {
        let wine = try requireWine()
        let store = PrefixStore.makeDefault()
        if store.isInitialized(name) {
            print("Prefix '\(name)' already exists at \(store.prefix(name).root.path)")
            return
        }
        let prefix = store.prefix(name)
        try FileManager.default.createDirectory(at: prefix.root, withIntermediateDirectories: true)
        print("Initializing prefix '\(name)' at \(prefix.root.path) …")
        let code = try wine.run(["wineboot", "--init"], prefix: prefix)
        guard store.isInitialized(name) else {
            throw CleanExit.message("wineboot did not produce drive_c (exit \(code)).")
        }
        print("✅ prefix '\(name)' ready.")
    }
}

/// Run an executable inside a prefix (e.g. `cellar run poc cmd /c ver`).
struct Run: ParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Run an .exe inside a prefix.")
    @Argument(help: "Prefix name.") var prefix: String
    @Argument(help: "Executable, e.g. notepad or a .exe path.") var exe: String
    @Argument(parsing: .captureForPassthrough, help: "Arguments passed to the executable (dashes allowed).") var args: [String] = []
    func run() throws {
        let wine = try requireWine()
        let store = PrefixStore.makeDefault()
        guard store.isInitialized(prefix) else {
            throw CleanExit.message("Prefix '\(prefix)' not found. Run: cellar create \(prefix)")
        }
        let p = store.prefix(prefix)

        // Apply the prefix's selected graphics backend (overrides + env).
        var extra: [String: String] = [:]
        let cfg = PrefixConfig.load(for: p)
        if let id = cfg.graphics, let backend = graphicsBackend(id: id) {
            let frag = backend.wineDLLOverrides()
            if !frag.isEmpty {
                // Backend's d3d overrides, plus keep mono/gecko suppressed.
                extra["WINEDLLOVERRIDES"] = frag + ";mscoree,mshtml="
            }
            for (k, v) in backend.env() { extra[k] = v }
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

/// Install/select a graphics backend in a prefix.
struct Backend: ParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Install or switch the graphics backend (d3dmetal | dxvk).")
    @Argument(help: "Prefix name.") var prefix: String
    @Argument(help: "Backend id: d3dmetal | dxvk.") var backend: String
    func run() throws {
        let store = PrefixStore.makeDefault()
        guard store.isInitialized(prefix) else {
            throw CleanExit.message("Prefix '\(prefix)' not found. Run: cellar create \(prefix)")
        }
        guard let impl = graphicsBackend(id: backend) else {
            throw CleanExit.message("Unknown backend '\(backend)'. Options: dxvk | d3dmetal.")
        }
        let p = store.prefix(prefix)
        print("Installing '\(impl.id)' backend into prefix '\(prefix)' …")
        try impl.install(into: p)
        var cfg = PrefixConfig.load(for: p)
        cfg.graphics = impl.id
        try cfg.save(for: p)
        print("✅ '\(impl.id)' selected. WINEDLLOVERRIDES: \(impl.wineDLLOverrides()).")
    }
}

private func requireWine() throws -> WineRuntime {
    guard let wine = WineRuntime.discover() else {
        throw CleanExit.message("No Wine found. Set $CELLAR_WINE_ROOT or see tools/bootstrap.sh.")
    }
    return wine
}
