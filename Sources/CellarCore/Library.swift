import Foundation

/// A launchable program discovered inside a prefix.
public struct GameEntry: Identifiable, Hashable, Sendable {
    public var id: String { exePath }
    public let name: String
    public let exePath: String
    public let kind: String      // "UE" (shipping exe) | "exe"
    public init(name: String, exePath: String, kind: String) {
        self.name = name; self.exePath = exePath; self.kind = kind
    }
}

public extension PrefixStore {
    /// All initialized prefixes under the store's base dir.
    func listPrefixes() -> [Prefix] {
        let fm = FileManager.default
        guard let subs = try? fm.contentsOfDirectory(at: base, includingPropertiesForKeys: nil) else { return [] }
        return subs
            .filter { fm.fileExists(atPath: $0.appendingPathComponent("drive_c").path) }
            .map { Prefix(name: $0.lastPathComponent, root: $0) }
            .sorted { $0.name.lowercased() < $1.name.lowercased() }
    }
}

/// Whisky bottles on this machine, surfaced as (read-mostly) prefixes so their
/// installed games appear in the library.
public enum WhiskyBottles {
    public static func baseDir() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Containers/com.isaacmarovitz.Whisky/Bottles")
    }
    public static func list() -> [Prefix] {
        let fm = FileManager.default
        guard let subs = try? fm.contentsOfDirectory(at: baseDir(), includingPropertiesForKeys: nil) else { return [] }
        return subs
            .filter { fm.fileExists(atPath: $0.appendingPathComponent("drive_c").path) }
            .map { Prefix(name: bottleName($0), root: $0) }
            .sorted { $0.name.lowercased() < $1.name.lowercased() }
    }
    /// Whisky stores a display name in Metadata.plist; fall back to a short UUID.
    private static func bottleName(_ dir: URL) -> String {
        let plist = dir.appendingPathComponent("Metadata.plist")
        if let data = try? Data(contentsOf: plist),
           let obj = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
           let name = obj["name"] as? String, !name.isEmpty {
            return "Whisky: \(name)"
        }
        return "Whisky: \(dir.lastPathComponent.prefix(8))"
    }
}

/// Heuristic scan for launchable games inside a prefix.
public enum GameScanner {
    static let blocklist = [
        "unins", "vcredist", "vc_redist", "dxsetup", "directx", "redist", "setup",
        "crashpad", "crashreport", "unrealcefsubprocess", "ue4prereq", "ue5prereq",
        "prereq", "dotnet", "oalinst", "steamservice", "steamerror", "touchup",
        "notification_helper", "epicwebhelper", "eac", "easyanticheat", "battleye",
        "launcher-installer", "dxwebsetup", "uninstall",
    ]
    /// Folder names under Program Files etc. that are Windows/system cruft, not games.
    static let folderBlock: Set<String> = [
        "internet explorer", "windows media player", "windows nt", "windows mail",
        "windows photo viewer", "windows defender", "windows sidebar", "windows portable devices",
        "common files", "microsoft", "microsoft.net", "reference assemblies", "msbuild",
        "windowspowershell", "uninstall information", "modifiablewindowsapps", "windows kits",
        "windows multimedia platform", "application verifier", "windows security",
        "public", "default", "all users", "windows", "default user", "desktop.ini",
    ]
    static let gameRoots = [
        "users", "Program Files", "Program Files (x86)",
        "Program Files/Steam/steamapps/common", "Program Files (x86)/Steam/steamapps/common",
        "Games",
    ]

    public static func games(in prefix: Prefix, limit: Int = 80) -> [GameEntry] {
        let fm = FileManager.default
        let driveC = prefix.root.appendingPathComponent("drive_c")
        var out: [String: GameEntry] = [:]
        for rel in gameRoots {
            let root = driveC.appendingPathComponent(rel)
            guard let subs = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey]) else { continue }
            for gameDir in subs {
                guard (try? gameDir.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { continue }
                let n = gameDir.lastPathComponent.lowercased()
                if folderBlock.contains(n) || n.hasPrefix("microsoft") || n.hasPrefix("windows ") { continue }
                if let e = bestExe(in: gameDir) { out[gameDir.path] = e }
                if out.count >= limit { break }
            }
        }
        return Array(out.values).sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    private static func bestExe(in dir: URL) -> GameEntry? {
        let fm = FileManager.default
        let folderKey = normalize(dir.lastPathComponent)
        var best: URL?, bestScore = Int.min, seen = 0
        if let en = fm.enumerator(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            for case let u as URL in en {
                if u.pathExtension.lowercased() != "exe" { continue }
                let raw = u.deletingPathExtension().lastPathComponent.lowercased()
                if blocklist.contains(where: { raw.contains($0) }) { continue }
                // Prefer the SHALLOWEST exe (the top-level launcher that sets up any
                // Steam-emu/redirect) over a deep -Shipping.exe, which run directly
                // can skip that setup and exit. Boost folder-name matches.
                let depth = u.pathComponents.count - dir.pathComponents.count
                let nameKey = normalize(raw)
                var score = -depth * 10
                if nameKey == folderKey || folderKey.contains(nameKey) || nameKey.contains(folderKey) { score += 100 }
                if raw.hasSuffix("-shipping") || raw.contains("win64-shipping") { score += 3 }
                if score > bestScore { bestScore = score; best = u }
                seen += 1
                if seen > 8000 { break }
            }
        }
        guard let exe = best else { return nil }
        let isUE = exe.deletingPathExtension().lastPathComponent.lowercased().contains("shipping")
        return GameEntry(name: cleanName(dir.lastPathComponent), exePath: exe.path, kind: isUE ? "UE" : "exe")
    }

    /// Collapse a name to alphanumerics for fuzzy folder/exe matching.
    private static func normalize(_ s: String) -> String {
        String(s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }

    /// Strip repack/version cruft from a folder name for display.
    static func cleanName(_ folder: String) -> String {
        var s = folder
        for marker in [".v", " v", ".Incl", " Incl", "-GOG", ".GOG", ".RUNE", "[", "(", ".Build", " Build"] {
            if let r = s.range(of: marker) { s = String(s[..<r.lowerBound]) }
        }
        s = s.replacingOccurrences(of: ".", with: " ").replacingOccurrences(of: "_", with: " ")
        let t = s.trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? folder : t
    }
}

/// Resolve the Wine runtime a prefix's config asks for (default whisky).
public func resolveRuntime(for config: PrefixConfig) -> WineRuntime? {
    WineRuntime.discover(kind: config.runtime ?? .whisky) ?? WineRuntime.discover()
}
