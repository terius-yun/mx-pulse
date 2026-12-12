import Testing
import Foundation
@testable import MXPulseCore

private let own = "app.mxpulse.MXPulse"
private func pick(_ app: String, _ presentation: Presentation = .shown, _ s: PulseSettings = .initial) -> Pattern? {
    RuleEngine.pattern(for: NotificationEvent(appId: app, presentation: presentation), settings: s, ownAppId: own)
}
private let mine = Pattern(id: "mine", name: "m", steps: [.init(waveform: 5, waitMs: 0)])

@Test func anUnknownAppGetsTheDefaultPattern() {
    #expect(pick("com.any.app")?.id == "preset.2")
}
@Test func theMasterSwitchSilencesEverything() {
    var s = PulseSettings.initial; s.enabled = false
    #expect(pick("com.any.app", .shown, s) == nil)
}
@Test func anAppTurnedOffIsSilent() {
    var s = PulseSettings.initial
    s.apps = [AppRule(appId: "com.Any.App", mode: .off, patternId: nil)]
    #expect(pick("com.any.app", .shown, s) == nil)
    #expect(pick("com.other", .shown, s) != nil)
}
@Test func anAppWithItsOwnPatternGetsIt() {
    var s = PulseSettings.initial
    s.patterns = [mine]
    s.apps = [AppRule(appId: "com.any.app", mode: .pattern, patternId: "mine")]
    #expect(pick("COM.ANY.APP", .shown, s) == mine)
}
@Test func anAppSetToDefaultFollowsTheDefaultPattern() {
    var s = PulseSettings.initial
    s.patterns = [mine]; s.defaultPatternId = "mine"
    s.apps = [AppRule(appId: "com.any.app", mode: .default, patternId: nil)]
    #expect(pick("com.any.app", .shown, s) == mine)
}
@Test func anAppPointingAtAMissingPatternGetsTheDefault() {
    var s = PulseSettings.initial
    s.apps = [AppRule(appId: "com.any.app", mode: .pattern, patternId: "gone")]
    #expect(pick("com.any.app", .shown, s)?.id == "preset.2")
}
@Test func aMissingDefaultPatternFallsBackToTheFirstPreset() {
    var s = PulseSettings.initial; s.defaultPatternId = "gone"
    #expect(pick("com.any.app", .shown, s)?.id == Presets.all[0].id)
}
@Test func notShownNeverVibrates() {
    #expect(pick("com.any.app", .notShown) == nil)
}
@Test func focusSuppressedFollowsTheOption() {
    var s = PulseSettings.initial
    #expect(pick("com.any.app", .suppressedByFocus, s) != nil)
    s.vibrateWhenSuppressed = false
    #expect(pick("com.any.app", .suppressedByFocus, s) == nil)
    #expect(pick("com.any.app", .shown, s) != nil)
}
@Test func ownNotificationsAreSilent() {
    #expect(pick("APP.mxpulse.mxpulse") == nil)
}
