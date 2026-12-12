import Foundation

/// Reads and writes the one JSON file the settings live in.
public enum SettingsFile {
    public static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MXPulse", isDirectory: true)
    }

    public static var defaultURL: URL { defaultDirectory.appendingPathComponent("settings.json") }

    /// A file that cannot be read, or that a newer version wrote, is moved aside rather than
    /// overwritten, and the app starts from the initial settings. `setAside` says where it went.
    public static func load(from url: URL) -> (settings: PulseSettings, setAside: URL?) {
        guard let data = try? Data(contentsOf: url) else { return (.initial, nil) }
        if var settings = try? JSONDecoder().decode(PulseSettings.self, from: data),
           (1...PulseSettings.currentVersion).contains(settings.version) {
            settings.migrate()
            settings.sanitize()
            return (settings, nil)
        }
        let aside = url.deletingLastPathComponent()
            .appendingPathComponent("settings.broken-\(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.removeItem(at: aside)
        do {
            try FileManager.default.moveItem(at: url, to: aside)
            return (.initial, aside)
        } catch {
            return (.initial, nil)
        }
    }

    public static func save(_ settings: PulseSettings, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(settings).write(to: url, options: .atomic)
    }
}
