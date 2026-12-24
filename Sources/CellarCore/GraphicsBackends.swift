import Foundation

/// Per-prefix settings persisted at <prefix>/.cellar/config.json.
public struct PrefixConfig: Codable {
    public var graphics: String?     // backend id (dxvk | vkd3d | mullion | d3dmetal)
    public var runtime: WineKind?    // which Wine stack created/owns this prefix
    public init(graphics: String? = nil, runtime: WineKind? = nil) {
        self.graphics = graphics
        self.runtime = runtime
    }

    private static func url(for prefix: Prefix) -> URL {
        prefix.root.appendingPathComponent(".cellar/config.json")
    }
    public static func load(for prefix: Prefix) -> PrefixConfig {
        let u = url(for: prefix)
        guard let data = try? Data(contentsOf: u),
              let cfg = try? JSONDecoder().decode(PrefixConfig.self, from: data)
        else { return PrefixConfig() }
        return cfg
    }
    public func save(for prefix: Prefix) throws {
        let u = Self.url(for: prefix)
        try FileManager.default.createDirectory(
            at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: u)
    }
}

public func graphicsBackend(id: String) -> GraphicsBackend? {
    switch id.lowercased() {
    case "dxvk":      return DXVKBackend()
    case "d3dmetal":  return D3DMetalBackend()
    default:          return nil
    }
}

// MARK: - Backend B: DXVK + VKD3D → MoltenVK → Metal (open)

/// Drops DXVK's PE DLLs into the prefix's system32 and overrides the matching
/// Wine builtins. DX11/10 calls then go DXVK → Vulkan → (Wine's bundled
/// MoltenVK) → Metal — the open twin of the Asahi graphics chain.
public struct DXVKBackend: GraphicsBackend {
    public let id = "dxvk"
    public init() {}

    /// The DLLs this backend provides (names without .dll).
    static let dlls = ["d3d11", "d3d10core", "dxgi"]

    /// DXVK root containing x64/ and x32/ subdirs. Order: $CELLAR_DXVK_DIR,
    /// Whisky's bundle.
    public static func discoverSource() -> URL? {
        let fm = FileManager.default
        func valid(_ root: URL) -> Bool {
            fm.fileExists(atPath: root.appendingPathComponent("x64/d3d11.dll").path)
                || fm.fileExists(atPath: root.appendingPathComponent("x32/d3d11.dll").path)
        }
        if let p = ProcessInfo.processInfo.environment["CELLAR_DXVK_DIR"] {
            let u = URL(fileURLWithPath: p)
            if valid(u) { return u }
        }
        // Repo-managed DXVK builds (backends/dxvk/dist/<ver>/x64,x32), newest wins.
        let dist = URL(fileURLWithPath: fm.currentDirectoryPath)
            .appendingPathComponent("backends/dxvk/dist")
        if let subs = try? fm.contentsOfDirectory(at: dist, includingPropertiesForKeys: nil) {
            if let newest = subs.filter({ valid($0) })
                .sorted(by: { $0.lastPathComponent > $1.lastPathComponent }).first {
                return newest
            }
        }
        // Fallback: Whisky's (older) bundled DXVK.
        let whisky = fm.homeDirectoryForCurrentUser.appendingPathComponent(
            "Library/Application Support/com.isaacmarovitz.Whisky/Libraries/DXVK")
        if valid(whisky) { return whisky }
        return nil
    }

    public func isInstalled(in prefix: Prefix) -> Bool {
        let fm = FileManager.default
        let sys32 = prefix.root.appendingPathComponent("drive_c/windows/system32")
        let wow64 = prefix.root.appendingPathComponent("drive_c/windows/syswow64")
        return Self.dlls.allSatisfy {
            fm.fileExists(atPath: sys32.appendingPathComponent("\($0).dll").path)
                || fm.fileExists(atPath: wow64.appendingPathComponent("\($0).dll").path)
        }
    }

    /// 64-bit DXVK DLLs go to system32, 32-bit to syswow64. A game uses whichever
    /// matches its own bitness (Valley 1.0 is 32-bit → syswow64).
    public func install(into prefix: Prefix) throws {
        guard let src = Self.discoverSource() else {
            throw CellarError("No DXVK DLLs found. Set $CELLAR_DXVK_DIR or install Whisky's DXVK.")
        }
        let drive = prefix.root.appendingPathComponent("drive_c/windows")
        var installed = 0
        installed += try copySet(from: src.appendingPathComponent("x64"),
                                 to: drive.appendingPathComponent("system32"))
        installed += try copySet(from: src.appendingPathComponent("x32"),
                                 to: drive.appendingPathComponent("syswow64"))
        if installed == 0 {
            throw CellarError("DXVK source \(src.path) had no x64/ or x32/ DLLs.")
        }
    }

    /// Copy the DXVK DLLs from one bitness dir into a target system dir.
    /// Returns the number of DLLs copied (0 if the source dir is absent).
    private func copySet(from src: URL, to dst: URL) throws -> Int {
        let fm = FileManager.default
        guard fm.fileExists(atPath: src.appendingPathComponent("d3d11.dll").path) else { return 0 }
        try fm.createDirectory(at: dst, withIntermediateDirectories: true)
        var n = 0
        for name in Self.dlls {
            let from = src.appendingPathComponent("\(name).dll")
            guard fm.fileExists(atPath: from.path) else { continue }
            let to = dst.appendingPathComponent("\(name).dll")
            if fm.fileExists(atPath: to.path) { try fm.removeItem(at: to) }
            try fm.copyItem(at: from, to: to)
            n += 1
        }
        return n
    }

    /// Native overrides so Wine loads DXVK's DLLs instead of its builtins.
    public func wineDLLOverrides() -> String { Self.dlls.joined(separator: ",") + "=n" }

    public func env() -> [String: String] {
        // MoltenVK ships inside Whisky's Wine; winevulkan finds it.
        // On-screen HUD so performance is visible without external tooling.
        // (DXVK auto-persists its shader state cache next to the game exe, so
        // first-run compile stutter disappears on subsequent launches.)
        ["DXVK_HUD": "fps,version,gpuload,api"]
    }
}

// MARK: - Backend A: D3DMetal (DX → Metal)

/// Apple's D3DMetal. In this Wine the *builtin* d3d11/dxgi/d3d10core DLLs are
/// already the D3DMetal translation (they load D3DMetal.framework +
/// libd3dshared.dylib from lib/external). So "installing" this backend is just
/// selecting the builtins via WINEDLLOVERRIDES — no files move, which is why a
/// prefix can flip between DXVK and D3DMetal with zero reinstall.
public struct D3DMetalBackend: GraphicsBackend {
    public let id = "d3dmetal"
    public init() {}

    static let dlls = ["d3d11", "d3d10core", "dxgi"]

    public func isInstalled(in prefix: Prefix) -> Bool {
        // Available whenever the Wine runtime provides the D3DMetal framework.
        guard let wine = WineRuntime.discover() else { return false }
        return FileManager.default.fileExists(atPath: wine.d3dMetalFramework.path)
    }

    public func install(into prefix: Prefix) throws {
        guard let wine = WineRuntime.discover(),
              FileManager.default.fileExists(atPath: wine.d3dMetalFramework.path) else {
            throw CellarError("D3DMetal.framework not found in the Wine runtime (lib/external). "
                + "This backend needs a GPTK-based Wine.")
        }
        // Nothing to copy: the builtin d3d DLLs already are D3DMetal. Selecting
        // "=b" at launch makes Wine use them even if DXVK's native files remain.
    }

    /// Use Wine's builtin (D3DMetal) d3d DLLs.
    public func wineDLLOverrides() -> String { Self.dlls.joined(separator: ",") + "=b" }

    public func env() -> [String: String] { [:] }
}

public struct CellarError: Error, CustomStringConvertible {
    public let description: String
    public init(_ message: String) { self.description = message }
}
