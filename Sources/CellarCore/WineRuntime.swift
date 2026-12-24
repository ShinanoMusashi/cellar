import Foundation

/// A usable Wine installation (bin/wine64 + wineserver + libs).
/// For the PoC we reuse Whisky's bundled GPTK Wine; later Cellar can manage its
/// own runtime. Discovery order: $CELLAR_WINE_ROOT, then Whisky's bundle.
public struct WineRuntime {
    public let root: URL
    public init(root: URL) { self.root = root }

    public var binDir: URL { root.appendingPathComponent("bin") }
    public var wine64: URL { binDir.appendingPathComponent("wine64") }
    public var d3dMetalFramework: URL {
        root.appendingPathComponent("lib/external/D3DMetal.framework")
    }

    public static func discover() -> WineRuntime? {
        let fm = FileManager.default
        if let p = ProcessInfo.processInfo.environment["CELLAR_WINE_ROOT"] {
            let r = WineRuntime(root: URL(fileURLWithPath: p))
            if fm.isExecutableFile(atPath: r.wine64.path) { return r }
        }
        let home = fm.homeDirectoryForCurrentUser
        let whisky = home.appendingPathComponent(
            "Library/Application Support/com.isaacmarovitz.Whisky/Libraries/Wine")
        let r = WineRuntime(root: whisky)
        if fm.isExecutableFile(atPath: r.wine64.path) { return r }
        return nil
    }

    /// Base environment for running wine against a prefix.
    public func environment(for prefix: Prefix, extra: [String: String] = [:]) -> [String: String] {
        var e = ProcessInfo.processInfo.environment
        e["WINEPREFIX"] = prefix.root.path
        e["PATH"] = binDir.path + ":" + (e["PATH"] ?? "/usr/bin:/bin")
        e["WINEDEBUG"] = e["WINEDEBUG"] ?? "-all"
        // msync = Mach-semaphore synchronization; big win vs the default on macOS,
        // kills micro-stutter. This Wine supports it (override with WINEMSYNC=0).
        e["WINEMSYNC"] = e["WINEMSYNC"] ?? "1"
        // Suppress Mono/Gecko install dialogs for a clean, non-interactive boot.
        e["WINEDLLOVERRIDES"] = e["WINEDLLOVERRIDES"] ?? "mscoree,mshtml="
        for (k, v) in extra { e[k] = v }
        return e
    }

    /// Run wine64 with args against a prefix, inheriting stdio. Returns exit code.
    /// `workingDirectory` sets the child's cwd — important for games that use
    /// paths relative to their own folder (e.g. Valley's `-data_path ../`).
    @discardableResult
    public func run(_ args: [String], prefix: Prefix,
                    extra: [String: String] = [:],
                    workingDirectory: URL? = nil) throws -> Int32 {
        let p = Process()
        p.executableURL = wine64
        p.arguments = args
        p.environment = environment(for: prefix, extra: extra)
        if let wd = workingDirectory { p.currentDirectoryURL = wd }
        try p.run()
        p.waitUntilExit()
        return p.terminationStatus
    }

    /// `wine64 --version`, captured. nil if it can't run.
    public func versionString() -> String? {
        let p = Process()
        p.executableURL = wine64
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
}
