import Foundation

/// A game lives in a prefix: a fake C:\ drive + registry (a WINEPREFIX).
public struct Prefix {
    public let name: String
    public let root: URL          // the WINEPREFIX directory
    public init(name: String, root: URL) {
        self.name = name
        self.root = root
    }
}

/// Where prefixes live on disk. Default: ./prefixes (gitignored), overridable
/// with $CELLAR_PREFIXES.
public struct PrefixStore {
    public let base: URL
    public init(base: URL) { self.base = base }

    public static func makeDefault() -> PrefixStore {
        let env = ProcessInfo.processInfo.environment
        if let p = env["CELLAR_PREFIXES"] {
            return PrefixStore(base: URL(fileURLWithPath: p))
        }
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        return PrefixStore(base: cwd.appendingPathComponent("prefixes"))
    }

    public func prefix(_ name: String) -> Prefix {
        Prefix(name: name, root: base.appendingPathComponent(name))
    }

    /// A prefix is "created" once wineboot has produced its drive_c.
    public func isInitialized(_ name: String) -> Bool {
        FileManager.default.fileExists(
            atPath: prefix(name).root.appendingPathComponent("drive_c").path)
    }
}

/// CPU translation layer: x86-64 guest code -> arm64 host.
/// Default = Rosetta 2. Future = FEX/Hangover (see docs/ASAHI-NOTES.md).
public protocol TranslationBackend {
    var id: String { get }
    func isAvailable() -> Bool
    /// Extra environment required to run guest x86-64 code under Wine.
    func env() -> [String: String]
}

/// Rosetta 2. With Whisky's x86_64 Wine this is whole-process translation
/// (Wine + guest PE both run as x86_64 under Rosetta). The GPTK-2.0 arm64-host
/// hybrid is a future variant behind this same seam.
public struct RosettaBackend: TranslationBackend {
    public let id = "rosetta"
    public init() {}
    public func isAvailable() -> Bool {
        FileManager.default.fileExists(atPath: "/Library/Apple/usr/libexec/oah")
    }
    public func env() -> [String: String] { [:] }
}

/// GPU translation layer: DirectX -> Apple GPU. The pluggable centerpiece.
/// Backend A = D3DMetal (DX -> Metal). Backend B = DXVK/VKD3D -> MoltenVK -> Metal.
public protocol GraphicsBackend {
    var id: String { get }
    func isInstalled(in prefix: Prefix) -> Bool
    /// Drop DLLs / libs into the prefix (if any). May also remove a rival
    /// backend's files. For file-free backends this just validates availability.
    func install(into prefix: Prefix) throws
    /// The WINEDLLOVERRIDES fragment this backend needs. DXVK ships its own PE
    /// DLLs → native ("d3d11,d3d10core,dxgi=n"); D3DMetal is the Wine builtin
    /// ("d3d11,d3d10core,dxgi=b"). Empty = leave Wine's defaults.
    func wineDLLOverrides() -> String
    /// Extra env (DXVK_*, MTL_*, DYLD_* for MoltenVK, etc.).
    func env() -> [String: String]
}
