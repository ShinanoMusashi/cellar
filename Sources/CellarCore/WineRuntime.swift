import Foundation

/// Which Wine stack a prefix uses.
/// - whisky: Whisky's bundled GPTK Wine (x86_64 `wine64`); graphics via DLL copy
///   (DXVK) or builtin (D3DMetal). Older (wine 7.7) but always present.
/// - metalsharp: MetalSharp Wine 12 app (x86_64 `wine`); graphics via the
///   `GRAPHICS_BACKEND` env (dxvk/vkd3d/mullion/d3dmetal), no DLL management.
///   Newer, matched graphics stack — the open chain actually renders on it.
public enum WineKind: String, Codable {
    case whisky
    case metalsharp
}

/// A usable Wine installation. Discovery order: $CELLAR_WINE_ROOT, then a
/// MetalSharp runtime under ./runtimes, then Whisky's bundle.
public struct WineRuntime {
    public let root: URL      // whisky: the Wine dir; metalsharp: the .app/Contents dir
    public let kind: WineKind
    public init(root: URL, kind: WineKind) { self.root = root; self.kind = kind }

    public var binDir: URL { root.appendingPathComponent("bin") }
    public var wineBin: URL {
        binDir.appendingPathComponent(kind == .metalsharp ? "wine" : "wine64")
    }
    public var wineserver: URL { binDir.appendingPathComponent("wineserver") }
    public var d3dMetalFramework: URL {
        root.appendingPathComponent("lib/external/D3DMetal.framework")
    }

    /// Graphics backends this runtime can select. Whisky only exposes D3DMetal:
    /// its bundled MoltenVK (1.2) can't drive the modern DXVK, and copying an
    /// incompatible DXVK into a bottle breaks games. The open DXVK/VKD3D/Mullion
    /// matrix lives on the MetalSharp runtime (matched MoltenVK).
    public var backends: [String] {
        kind == .metalsharp ? ["dxvk", "vkd3d", "mullion", "d3dmetal"] : ["d3dmetal"]
    }

    private static func fromRoot(_ root: URL) -> WineRuntime? {
        let fm = FileManager.default
        if fm.isExecutableFile(atPath: root.appendingPathComponent("bin/wine64").path) {
            return WineRuntime(root: root, kind: .whisky)
        }
        if fm.isExecutableFile(atPath: root.appendingPathComponent("bin/wine").path) {
            return WineRuntime(root: root, kind: .metalsharp)
        }
        return nil
    }

    /// A MetalSharp runtime under ./runtimes/*.app/Contents, if present.
    public static func metalsharp() -> WineRuntime? {
        let fm = FileManager.default
        let base = URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("runtimes")
        guard let apps = try? fm.contentsOfDirectory(at: base, includingPropertiesForKeys: nil) else { return nil }
        for app in apps where app.pathExtension == "app" {
            let contents = app.appendingPathComponent("Contents")
            if fm.isExecutableFile(atPath: contents.appendingPathComponent("bin/wine").path) {
                return WineRuntime(root: contents, kind: .metalsharp)
            }
        }
        return nil
    }

    /// Whisky's bundled GPTK Wine, if present.
    public static func whisky() -> WineRuntime? {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
            "Library/Application Support/com.isaacmarovitz.Whisky/Libraries/Wine")
        return fromRoot(dir)
    }

    /// Find a runtime. If `kind` is given, return that specific one; otherwise
    /// prefer MetalSharp (newer) then fall back to Whisky.
    public static func discover(kind: WineKind? = nil) -> WineRuntime? {
        if let p = ProcessInfo.processInfo.environment["CELLAR_WINE_ROOT"] {
            if let r = fromRoot(URL(fileURLWithPath: p)), kind == nil || r.kind == kind { return r }
        }
        switch kind {
        case .whisky:     return whisky()
        case .metalsharp: return metalsharp()
        case nil:         return metalsharp() ?? whisky()
        }
    }

    /// Base environment for running wine against a prefix.
    public func environment(for prefix: Prefix, extra: [String: String] = [:]) -> [String: String] {
        var e = ProcessInfo.processInfo.environment
        e["WINEPREFIX"] = prefix.root.path
        e["PATH"] = binDir.path + ":" + (e["PATH"] ?? "/usr/bin:/bin")
        e["WINEDEBUG"] = e["WINEDEBUG"] ?? "-all"
        // msync = Mach-semaphore synchronization; big win vs the default on macOS,
        // kills micro-stutter. Both runtimes support it (override with WINEMSYNC=0).
        e["WINEMSYNC"] = e["WINEMSYNC"] ?? "1"
        // Suppress Mono/Gecko install dialogs for a clean, non-interactive boot.
        e["WINEDLLOVERRIDES"] = e["WINEDLLOVERRIDES"] ?? "mscoree,mshtml="
        for (k, v) in extra { e[k] = v }
        return e
    }

    /// Run wine with args against a prefix. `workingDirectory` sets the child cwd
    /// (needed for games that use paths relative to their own folder).
    @discardableResult
    public func run(_ args: [String], prefix: Prefix,
                    extra: [String: String] = [:],
                    workingDirectory: URL? = nil) throws -> Int32 {
        let p = Process()
        p.executableURL = wineBin
        p.arguments = args
        p.environment = environment(for: prefix, extra: extra)
        if let wd = workingDirectory { p.currentDirectoryURL = wd }
        try p.run()
        p.waitUntilExit()
        return p.terminationStatus
    }

    /// `wine --version`, captured. nil if it can't run.
    public func versionString() -> String? {
        let p = Process()
        p.executableURL = wineBin
        p.arguments = ["--version"]
        var e = ProcessInfo.processInfo.environment
        e["WINEDEBUG"] = "-all"
        p.environment = e
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Graphics backend seam (how a backend id becomes behavior)

    /// Environment delta that applies the selected graphics backend at launch.
    /// MetalSharp routes d3d DLLs via `GRAPHICS_BACKEND`; Whisky uses native
    /// DLL overrides (the DLLs are copied in by `select`). The CLI never branches
    /// on `kind` — it just merges whatever this returns.
    public func launchEnv(backend: String?) -> [String: String] {
        guard let id = backend else { return [:] }
        switch kind {
        case .metalsharp:
            return ["GRAPHICS_BACKEND": id]
        case .whisky:
            guard let impl = graphicsBackend(id: id) else { return [:] }
            var e = impl.env()
            let frag = impl.wineDLLOverrides()
            if !frag.isEmpty { e["WINEDLLOVERRIDES"] = frag + ";mscoree,mshtml=" }
            return e
        }
    }

    /// Install / validate a backend selection in a prefix (side effects only).
    /// MetalSharp selects via env (no files). Whisky: dxvk copies DLLs in;
    /// d3dmetal removes them so the builtin (D3DMetal) DLLs load again — making
    /// the switch reversible and non-destructive to the prefix.
    public func select(backend id: String, in prefix: Prefix) throws {
        guard backends.contains(id) else {
            throw CellarError("Backend '\(id)' not valid for \(kind.rawValue). "
                + "Options: \(backends.joined(separator: " | ")).")
        }
        guard kind == .whisky else { return }   // metalsharp: GRAPHICS_BACKEND, nothing to install
        let fm = FileManager.default
        switch id {
        case "dxvk":
            try DXVKBackend().install(into: prefix)
        case "d3dmetal":
            // Use THIS runtime's framework (not global discovery), else a mixed
            // Whisky+MetalSharp setup checks the wrong path and falsely fails.
            guard fm.fileExists(atPath: d3dMetalFramework.path) else {
                throw CellarError("D3DMetal.framework not found in this Wine runtime "
                    + "(\(root.lastPathComponent)/lib/external); needs a GPTK-based Wine.")
            }
            let win = prefix.root.appendingPathComponent("drive_c/windows")
            for dir in ["system32", "syswow64"] {
                for name in ["d3d11", "d3d10core", "dxgi"] {
                    let f = win.appendingPathComponent("\(dir)/\(name).dll")
                    if fm.fileExists(atPath: f.path),
                       (try? String(contentsOf: f, encoding: .isoLatin1))?.contains("dxvk") == true {
                        try? fm.removeItem(at: f)   // drop the DXVK copy → builtin loads
                    }
                }
            }
        default:
            break
        }
    }
}
