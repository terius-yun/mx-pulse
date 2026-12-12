import Testing
import Foundation
@testable import MXPulseCore

@Test func initialSettingsMatchTheSpecDefaults() {
    let s = PulseSettings.initial
    #expect(s.version == 2 && s.enabled && s.vibrateWhenSuppressed)
    #expect(s.sameAppCooldownMs == 10000 && s.defaultPatternId == "preset.2")
    #expect(s.patterns == Presets.all && s.apps.isEmpty)
}
@Test func patternsAreFoundAmongPresetsAndTheUsersOwn() {
    var s = PulseSettings.initial
    s.patterns.append(Pattern(id: "mine", name: "m", steps: []))
    #expect(s.pattern(id: "mine")?.name == "m")
    #expect(s.pattern(id: "preset.1") != nil)
    #expect(s.pattern(id: "gone") == nil)
    #expect(s.defaultPattern.id == "preset.2")
}
@Test func ruleLookupIgnoresCase() {
    var s = PulseSettings.initial
    s.apps = [AppRule(appId: "com.apple.MobileSMS", mode: .off, patternId: nil)]
    #expect(s.rule(for: "com.apple.mobilesms")?.mode == .off)
    #expect(s.rule(for: "other") == nil)
}
@Test func noteAppAddsOnceWhateverTheCase() {
    var s = PulseSettings.initial
    s.noteApp("com.Kakao.X"); s.noteApp("com.kakao.x")
    #expect(s.apps.count == 1 && s.apps[0].mode == .default)
}
@Test func removingAPatternSendsItsAppsBackToDefault() {
    var s = PulseSettings.initial
    s.patterns = [Pattern(id: "mine", name: "m", steps: [])]
    s.apps = [AppRule(appId: "a", mode: .pattern, patternId: "mine")]
    let removed = s.removePattern(id: "mine")
    #expect(removed)
    #expect(s.patterns.isEmpty && s.apps[0].mode == .default && s.apps[0].patternId == nil)
}
@Test func theDefaultPatternCannotBeRemovedButAPresetCan() {
    var s = PulseSettings.initial
    let removedDefault = s.removePattern(id: "preset.2")
    let removedPreset = s.removePattern(id: "preset.1")
    #expect(!removedDefault && removedPreset)
    #expect(s.patterns.map(\.id) == ["preset.2", "preset.3"])
}
@Test func presetsCanBeRenamedAndChangedLikeAnyPattern() {
    var s = PulseSettings.initial
    s.patterns[0].name = "회의"
    s.patterns[0].steps.append(.init(waveform: 5, waitMs: 0))
    #expect(s.pattern(id: "preset.1")?.name == "회의" && s.pattern(id: "preset.1")?.steps.count == 2)
}
@Test func settingsWithNoPatternLeftGetThePresetsBack() {
    var s = PulseSettings.initial
    s.patterns = []
    s.sanitize()
    #expect(s.patterns == Presets.all && s.defaultPatternId == "preset.2")
}
@Test func sanitizeFixesNegativeWaitsAndDanglingReferences() {
    var s = PulseSettings.initial
    s.patterns = [Pattern(id: "mine", name: "m", steps: [.init(waveform: 2, waitMs: -5)])]
    s.apps = [AppRule(appId: "a", mode: .pattern, patternId: "gone")]
    s.defaultPatternId = "gone"
    s.sameAppCooldownMs = -1
    s.sanitize()
    #expect(s.patterns[0].steps[0].waitMs == 0)
    #expect(s.apps[0].mode == .default && s.apps[0].patternId == nil)
    #expect(s.defaultPatternId == "mine")                         // the first pattern there is
    #expect(s.sameAppCooldownMs == 0)
}
@Test func anAbsurdlyLongWaitIsCutToTheLongestAllowed() {
    var s = PulseSettings.initial
    s.patterns = [Pattern(id: "x", name: "x", steps: [.init(waveform: 2, waitMs: Int.max), .init(waveform: 2, waitMs: 0)])]
    s.sanitize()
    #expect(s.patterns[0].steps[0].waitMs == PatternStep.maxWaitMs)
    #expect(s.patterns[0].totalMs == PatternStep.maxWaitMs + 30)
}
@Test func aNewPatternTakesTheFirstFreeNumber() {
    var s = PulseSettings.initial
    #expect(s.newPatternName() == "새 패턴 1")                     // the presets do not count
    s.patterns.append(Pattern(id: "a", name: "새 패턴 1", steps: []))
    s.patterns.append(Pattern(id: "b", name: "새 패턴 3", steps: []))
    #expect(s.newPatternName() == "새 패턴 2")
}
@Test func theLanguageFollowsTheSystemUnlessChosen() throws {
    #expect(PulseSettings.initial.language == .system)
    var s = PulseSettings.initial
    s.language = .en
    let back = try JSONDecoder().decode(PulseSettings.self, from: JSONEncoder().encode(s))
    #expect(back.language == .en)
    let odd = try JSONDecoder().decode(PulseSettings.self, from: Data(#"{"version":2,"language":"xx"}"#.utf8))
    #expect(odd.language == .system)
}
@Test func aNewInstallationNamesItsPatternsInTheUsersLanguage() {
    #expect(PulseSettings.initial(korean: true) == PulseSettings.initial)
    let english = PulseSettings.initial(korean: false)
    #expect(english.patterns.map(\.name) == ["Preset 1", "Preset 2", "Preset 3"])
    #expect(english.patterns.map(\.steps) == Presets.all.map(\.steps) && english.defaultPatternId == "preset.2")
    #expect(english.newPatternName(korean: false) == "New pattern 1")
}
