import Foundation

public enum AppMode: String, Codable, Sendable {
    /// Use the default pattern.
    case `default`
    /// Use the pattern named by `patternId`.
    case pattern
    /// Never vibrate for this app.
    case off
}

/// The language the app's own words are shown in.
public enum AppLanguage: String, Codable, Sendable, CaseIterable {
    /// Korean when the system's first language is Korean, English otherwise.
    case system
    case en
    case ko
}

/// What to do for one app's notifications. `appId` is the bundle identifier on macOS; a Windows
/// version would put its own kind of app identifier here.
public struct AppRule: Codable, Equatable, Identifiable, Sendable {
    public var appId: String
    public var mode: AppMode
    public var patternId: String?

    public init(appId: String, mode: AppMode, patternId: String?) {
        self.appId = appId; self.mode = mode; self.patternId = patternId
    }

    /// The system does not write an app's identifier the same way everywhere, so case is ignored.
    public var id: String { appId.lowercased() }
}

/// Everything the user chose. Named `PulseSettings` because SwiftUI already has a `Settings`.
/// Nothing here is tied to macOS, so a Windows version can read the same file.
public struct PulseSettings: Codable, Equatable, Sendable {
    public var version: Int
    public var enabled: Bool
    /// Vibrate for notifications a Focus kept off the screen.
    public var vibrateWhenSuppressed: Bool
    /// One app vibrates at most once in this long, counted from its last vibration.
    public var sameAppCooldownMs: Int
    public var defaultPatternId: String
    /// Every pattern there is. A new installation starts with `Presets.all`.
    public var patterns: [Pattern]
    public var apps: [AppRule]
    public var language: AppLanguage

    public static let currentVersion = 2

    public static let initial = PulseSettings(
        version: currentVersion, enabled: true, vibrateWhenSuppressed: true, sameAppCooldownMs: 10000,
        defaultPatternId: "preset.2", patterns: Presets.all, apps: [])

    /// What a new installation starts with, its presets named in the user's language.
    public static func initial(korean: Bool) -> PulseSettings {
        var settings = initial
        if !korean {
            for i in settings.patterns.indices { settings.patterns[i].name = "Preset \(i + 1)" }
        }
        return settings
    }

    public init(version: Int, enabled: Bool, vibrateWhenSuppressed: Bool, sameAppCooldownMs: Int,
                defaultPatternId: String, patterns: [Pattern], apps: [AppRule], language: AppLanguage = .system) {
        self.version = version; self.enabled = enabled; self.vibrateWhenSuppressed = vibrateWhenSuppressed
        self.sameAppCooldownMs = sameAppCooldownMs; self.defaultPatternId = defaultPatternId
        self.patterns = patterns; self.apps = apps; self.language = language
    }

    /// A file written by hand or by an older version may leave keys out; those take their defaults.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = PulseSettings.initial
        version = try c.decode(Int.self, forKey: .version)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? d.enabled
        vibrateWhenSuppressed = try c.decodeIfPresent(Bool.self, forKey: .vibrateWhenSuppressed) ?? d.vibrateWhenSuppressed
        sameAppCooldownMs = try c.decodeIfPresent(Int.self, forKey: .sameAppCooldownMs) ?? d.sameAppCooldownMs
        defaultPatternId = try c.decodeIfPresent(String.self, forKey: .defaultPatternId) ?? d.defaultPatternId
        patterns = try c.decodeIfPresent([Pattern].self, forKey: .patterns) ?? (version == 1 ? [] : d.patterns)
        apps = try c.decodeIfPresent([AppRule].self, forKey: .apps) ?? []
        // A language this version does not know is not worth losing the file over.
        language = (try? c.decodeIfPresent(AppLanguage.self, forKey: .language)) ?? .system
    }

    public var allPatterns: [Pattern] { patterns }

    public func pattern(id: String) -> Pattern? { patterns.first { $0.id == id } }

    public var defaultPattern: Pattern { pattern(id: defaultPatternId) ?? patterns.first ?? Presets.all[0] }

    /// Brings a version 1 file up to date. There the presets were fixed and kept outside the file;
    /// now they are the first patterns in it, and what pointed at an old preset points at its heir.
    public mutating func migrate() {
        guard version == 1 else { return }
        patterns = Presets.all + patterns.filter { old in !Presets.all.contains { $0.id == old.id } }
        defaultPatternId = Presets.fromVersion1[defaultPatternId] ?? defaultPatternId
        for i in apps.indices {
            if let old = apps[i].patternId, let new = Presets.fromVersion1[old] { apps[i].patternId = new }
        }
        version = 2
    }

    /// "새 패턴 1" or "New pattern 1", or the first number after it that no pattern is using.
    public func newPatternName(korean: Bool = true) -> String {
        let word = korean ? "새 패턴" : "New pattern"
        var number = 1
        while patterns.contains(where: { $0.name == "\(word) \(number)" }) { number += 1 }
        return "\(word) \(number)"
    }

    public func rule(for appId: String) -> AppRule? {
        let key = appId.lowercased()
        return apps.first { $0.id == key }
    }

    /// Remembers an app that sent a notification, so it shows up in the per-app list.
    public mutating func noteApp(_ appId: String) {
        guard rule(for: appId) == nil else { return }
        apps.append(AppRule(appId: appId, mode: .default, patternId: nil))
    }

    /// The pattern in use as the default stays. Apps that used the removed pattern go back to the
    /// default one.
    @discardableResult
    public mutating func removePattern(id: String) -> Bool {
        guard id != defaultPatternId, patterns.contains(where: { $0.id == id }) else { return false }
        patterns.removeAll { $0.id == id }
        for i in apps.indices where apps[i].patternId == id {
            apps[i].mode = .default
            apps[i].patternId = nil
        }
        return true
    }

    /// Repairs what a hand-edited file can get wrong, so the rest of the app need not check.
    public mutating func sanitize() {
        sameAppCooldownMs = max(sameAppCooldownMs, 0)
        for p in patterns.indices {
            for s in patterns[p].steps.indices {
                patterns[p].steps[s].waitMs = min(max(patterns[p].steps[s].waitMs, 0), PatternStep.maxWaitMs)
            }
        }
        if patterns.isEmpty { patterns = Presets.all }
        if pattern(id: defaultPatternId) == nil { defaultPatternId = patterns[0].id }
        for i in apps.indices {
            let known = apps[i].patternId.flatMap { pattern(id: $0) } != nil
            if apps[i].mode == .pattern, !known { apps[i].mode = .default }
            if apps[i].mode != .pattern { apps[i].patternId = nil }
        }
    }
}
