import Testing
import Foundation
@testable import MXPulseCore

private func tempURL() -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mxpulse-tests-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir.appendingPathComponent("settings.json")
}

@Test func savedSettingsLoadBackEqual() throws {
    let url = tempURL()
    var s = PulseSettings.initial
    s.enabled = false; s.sameAppCooldownMs = 3000
    s.patterns = [Pattern(id: "mine", name: "카톡용", steps: [.init(waveform: 2, waitMs: 150), .init(waveform: 9, waitMs: 0)])]
    s.apps = [AppRule(appId: "com.kakao.KakaoTalkMac", mode: .pattern, patternId: "mine"), AppRule(appId: "b", mode: .off, patternId: nil)]
    s.defaultPatternId = "mine"
    try SettingsFile.save(s, to: url)
    let loaded = SettingsFile.load(from: url)
    #expect(loaded.settings == s)
    #expect(loaded.setAside == nil)
}
@Test func savingCreatesTheFolder() throws {
    let url = tempURL().deletingLastPathComponent().appendingPathComponent("deeper/settings.json")
    try SettingsFile.save(.initial, to: url)
    #expect(FileManager.default.fileExists(atPath: url.path))
}
@Test func aMissingFileLoadsTheInitialSettings() {
    let loaded = SettingsFile.load(from: tempURL())
    #expect(loaded.settings == .initial && loaded.setAside == nil)
}
@Test func aBrokenFileIsSetAsideAndInitialSettingsLoad() throws {
    let url = tempURL()
    try "{oops".write(to: url, atomically: true, encoding: .utf8)
    let loaded = SettingsFile.load(from: url)
    #expect(loaded.settings == .initial)
    let aside = try #require(loaded.setAside)
    #expect(try String(contentsOf: aside, encoding: .utf8) == "{oops")
    #expect(!FileManager.default.fileExists(atPath: url.path))
}
@Test func anUnknownVersionIsSetAside() throws {
    let url = tempURL()
    try #"{"version": 99, "enabled": false}"#.write(to: url, atomically: true, encoding: .utf8)
    let loaded = SettingsFile.load(from: url)
    #expect(loaded.settings == .initial && loaded.setAside != nil)
}
@Test func missingKeysTakeTheirDefaults() throws {
    let url = tempURL()
    try #"{"version":1,"enabled":false}"#.write(to: url, atomically: true, encoding: .utf8)
    let loaded = SettingsFile.load(from: url)
    #expect(loaded.setAside == nil)
    #expect(!loaded.settings.enabled && loaded.settings.sameAppCooldownMs == 10000)
    #expect(loaded.settings.defaultPatternId == "preset.2" && loaded.settings.vibrateWhenSuppressed)
    #expect(loaded.settings.version == 2 && loaded.settings.patterns == Presets.all)
}
@Test func loadingCleansUpWhatTheFileGotWrong() throws {
    let url = tempURL()
    try #"{"version":1,"defaultPatternId":"gone","apps":[{"appId":"a","mode":"pattern","patternId":"gone"}],"patterns":[{"id":"p","name":"p","steps":[{"waveform":2,"waitMs":-9}]}]}"#
        .write(to: url, atomically: true, encoding: .utf8)
    let s = SettingsFile.load(from: url).settings
    #expect(s.pattern(id: "p")?.steps[0].waitMs == 0 && s.apps[0].mode == .default)
    #expect(s.defaultPattern.id == Presets.all[0].id)
}
// Version 1 kept five fixed presets outside the file. They became three ordinary patterns.
@Test func anOlderFileKeepsItsChoices() throws {
    let url = tempURL()
    try #"{"version":1,"defaultPatternId":"preset.long","apps":[{"appId":"a","mode":"pattern","patternId":"preset.triple"},{"appId":"b","mode":"pattern","patternId":"p"}],"patterns":[{"id":"p","name":"p","steps":[]}]}"#
        .write(to: url, atomically: true, encoding: .utf8)
    let loaded = SettingsFile.load(from: url)
    let s = loaded.settings
    #expect(loaded.setAside == nil && s.version == 2)
    #expect(s.patterns.map(\.id) == ["preset.1", "preset.2", "preset.3", "p"])
    #expect(s.defaultPatternId == "preset.3")
    #expect(s.apps[0].patternId == "preset.2" && s.apps[1].patternId == "p")
}
@Test func theFileUsesTheSpecKeys() throws {
    let url = tempURL()
    var s = PulseSettings.initial
    s.patterns = [Pattern(id: "p", name: "p", steps: [.init(waveform: 2, waitMs: 1)])]
    s.apps = [AppRule(appId: "a", mode: .default, patternId: nil)]
    try SettingsFile.save(s, to: url)
    let text = try String(contentsOf: url, encoding: .utf8)
    for key in ["version", "enabled", "vibrateWhenSuppressed", "sameAppCooldownMs", "defaultPatternId", "patterns", "apps", "appId", "mode", "waveform", "waitMs", "steps"] {
        #expect(text.contains("\"\(key)\""), "missing key \(key)")
    }
}
