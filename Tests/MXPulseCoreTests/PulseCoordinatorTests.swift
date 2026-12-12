import Testing
import Foundation
@testable import MXPulseCore

private final class Box: @unchecked Sendable {
    private let lock = NSLock(); private var value: PulseSettings
    init(_ v: PulseSettings) { value = v }
    var settings: PulseSettings { get { lock.withLock { value } } set { lock.withLock { value = newValue } } }
}
/// Each app gets a pattern of its own so the test can tell from the waveforms who vibrated.
private func make(_ patterns: [String: Pattern], cooldown: Int = 10000) -> (FakeClock, FakeDevice, PulseCoordinator, Box) {
    var s = PulseSettings.initial
    s.sameAppCooldownMs = cooldown
    s.patterns = Array(patterns.values)
    s.apps = patterns.map { AppRule(appId: $0.key, mode: .pattern, patternId: $0.value.id) }
    let box = Box(s), clock = FakeClock(), device = FakeDevice(clock: clock)
    let c = PulseCoordinator(device: device, clock: clock, ownAppId: "app.mxpulse.MXPulse") { box.settings }
    return (clock, device, c, box)
}
private func shown(_ app: String) -> NotificationEvent { NotificationEvent(appId: app, presentation: .shown) }
/// Eleven steps 300 ms apart: sends at 0, 300, … 3000.
private let longA = Pattern(id: "A", name: "A", steps: Array(repeating: PatternStep(waveform: 1, waitMs: 300), count: 11))

@Test func aNotificationPlaysItsPattern() async {
    let (clock, device, c, _) = make(["a": pattern("A", (1, 100), (1, 0))])
    await c.handle(shown("a"))
    await clock.advance(by: 1000)
    #expect(device.sentWaveforms == [1, 1] && device.sentTimes == [0, 100])
    let playing = await c.isPlaying
    #expect(!playing)
}
@Test func theSameAppIsSilentInsideTheCooldown() async {
    let (clock, device, c, _) = make(["a": pattern("A", (1, 0))])
    await c.handle(shown("a")); await clock.advance(by: 5000)
    await c.handle(shown("A")); await clock.advance(by: 5000)     // 5 s in: dropped, whatever the case
    #expect(device.sent.count == 1)
    await c.handle(shown("a")); await clock.advance(by: 1000)     // 10 s in: plays
    #expect(device.sentTimes == [0, 10000])
}
@Test func aSteadyStreamVibratesOncePerCooldown() async {
    let (clock, device, c, _) = make(["a": pattern("A", (1, 0))])
    for _ in 0..<30 { await c.handle(shown("a")); await clock.advance(by: 1000) }
    #expect(device.sentTimes == [0, 10000, 20000])
}
@Test func aCooldownOfZeroVibratesEveryTime() async {
    let (clock, device, c, _) = make(["a": pattern("A", (1, 0))], cooldown: 0)
    for _ in 0..<3 { await c.handle(shown("a")); await clock.advance(by: 1000) }
    #expect(device.sent.count == 3)
}
@Test func anotherAppWaitsForTheCurrentPattern() async {
    let (clock, device, c, _) = make(["a": pattern("A", (1, 150), (1, 0)), "b": pattern("B", (5, 0))])
    await c.handle(shown("a")); await clock.advance(by: 50)
    await c.handle(shown("b")); await clock.advance(by: 2000)
    #expect(device.sentWaveforms == [1, 1, 5])
    // The last waveform of A went out at 150 and lasts about 130 ms.
    #expect(device.sentTimes == [0, 150, 280])
}
@Test func onlyTheLatestWaitingNotificationSurvives() async {
    let (clock, device, c, _) = make(["a": pattern("A", (1, 150), (1, 0)), "b": pattern("B", (5, 0)), "c": pattern("C", (6, 0))])
    await c.handle(shown("a")); await clock.advance(by: 50)
    await c.handle(shown("b")); await clock.advance(by: 10)
    await c.handle(shown("c")); await clock.advance(by: 2000)
    #expect(device.sentWaveforms == [1, 1, 6])
    await c.handle(shown("b")); await clock.advance(by: 1000)     // b never vibrated, so it is not cooling down
    #expect(device.sentWaveforms == [1, 1, 6, 5])
}
@Test func aLongPatternIsCutAfterTwoSeconds() async {
    let (clock, device, c, _) = make(["a": longA, "b": pattern("B", (5, 0))])
    await c.handle(shown("a")); await clock.advance(by: 500)
    await c.handle(shown("b")); await clock.advance(by: 5000)
    #expect(device.sent.filter { $0.waveform == 1 }.map(\.atMs) == [0, 300, 600, 900, 1200, 1500, 1800])
    #expect(device.sent.last?.waveform == 5 && device.sent.last?.atMs == 2000)   // the step sent at 1800 is over by 1930
}
@Test func aLateArrivalCutsALongPatternAtOnce() async {
    let (clock, device, c, _) = make(["a": longA, "b": pattern("B", (5, 0))])
    await c.handle(shown("a")); await clock.advance(by: 2450)
    await c.handle(shown("b")); await clock.advance(by: 5000)
    #expect(device.sent.filter { $0.waveform == 1 }.map(\.atMs).last == 2400)
    #expect(device.sent.last?.waveform == 5 && device.sent.last?.atMs == 2530)   // the step sent at 2400 lasts 130 ms
}
@Test func aLongPatternPlaysOutWhenNothingIsWaiting() async {
    let (clock, device, c, _) = make(["a": longA])
    await c.handle(shown("a")); await clock.advance(by: 5000)
    #expect(device.sent.count == 11)
}
@Test func aBurstFromManyAppsEndsWithOneWaiting() async {
    var patterns: [String: Pattern] = [:]
    // app0's pattern runs for about a second; the others are a single waveform numbered after the app.
    patterns["app0"] = pattern("P0", (0, 300), (0, 300), (0, 300), (0, 0))
    for i in 1..<10 { patterns["app\(i)"] = Pattern(id: "P\(i)", name: "", steps: [PatternStep(waveform: UInt8(i), waitMs: 0)]) }
    let (clock, device, c, _) = make(patterns)
    for n in 0..<50 { await c.handle(shown("app\(n % 10)")); await clock.advance(by: 20) }   // 50 in one second
    await clock.advance(by: 5000)
    #expect(device.sentWaveforms == [0, 0, 0, 0, 9])
}
@Test func notificationsAreDroppedWhileTheMouseIsGone() async {
    let (clock, device, c, _) = make(["a": pattern("A", (1, 0))])
    device.state = .disconnected
    await c.handle(shown("a")); await clock.advance(by: 1000)
    device.state = .ready(supported: [1], hapticsEnabled: true)
    await clock.advance(by: 1000)
    #expect(device.sent.isEmpty)                                   // nothing was saved up
    await c.handle(shown("a")); await clock.advance(by: 100)       // and the dropped one did not start a cooldown
    #expect(device.sent.count == 1)
}
@Test func aMouseLostMidPatternEndsItAndTheNextNotificationStillPlays() async {
    let (clock, device, c, _) = make(["a": longA, "b": pattern("B", (5, 0))])
    await c.handle(shown("a")); await clock.advance(by: 400)
    device.results = [.failed]                                     // the send at 600 fails: the mouse went away
    await clock.advance(by: 3000)
    #expect(device.sent.count == 3)
    let playing = await c.isPlaying
    #expect(!playing)
    await c.handle(shown("b")); await clock.advance(by: 100)
    #expect(device.sent.last?.waveform == 5)
}
@Test func previewReplacesWhateverIsPlayingAndIgnoresCooldown() async {
    let (clock, device, c, _) = make(["a": longA, "b": pattern("B", (5, 0))])
    await c.handle(shown("a")); await clock.advance(by: 350)
    await c.handle(shown("b"))                                      // waiting behind A
    async let report = c.preview(pattern("X", (7, 100), (7, 0)), onStep: nil)
    await clock.advance(by: 3000)
    let r = await report
    #expect(r.completed)
    #expect(device.sentWaveforms == [1, 1, 7, 7])                   // A stopped, b's wait was dropped
    await c.handle(shown("b")); await clock.advance(by: 500)        // b is not cooling down: it never vibrated
    #expect(device.sent.last?.waveform == 5)
}
@Test func previewingOneWaveformPlaysJustThat() async {
    let (clock, device, c, _) = make(["a": longA])
    await c.handle(shown("a")); await clock.advance(by: 350)
    let result = await c.previewWaveform(9)
    await clock.advance(by: 3000)
    #expect(result == .played && device.sentWaveforms == [1, 1, 9])
}
@Test func stopAllAlsoClearsTheWaitingOne() async {
    let (clock, device, c, _) = make(["a": longA, "b": pattern("B", (5, 0))])
    await c.handle(shown("a")); await clock.advance(by: 350)
    await c.handle(shown("b"))
    await c.stopAll()
    await clock.advance(by: 5000)
    #expect(device.sentWaveforms == [1, 1])
    let playing = await c.isPlaying
    #expect(!playing)
}
@Test func theSuppressedAppIsIgnored() async {
    let (clock, device, c, _) = make(["a": pattern("A", (1, 0))])
    await c.setSuppressed(appId: "A")
    await c.handle(shown("a")); await clock.advance(by: 100)
    #expect(device.sent.isEmpty)
    await c.setSuppressed(appId: nil)
    await c.handle(shown("a")); await clock.advance(by: 100)
    #expect(device.sent.count == 1)
}
@Test func settingsAreReadAfresh() async {
    let (clock, device, c, box) = make(["a": pattern("A", (1, 0))])
    box.settings.enabled = false
    await c.handle(shown("a")); await clock.advance(by: 100)
    #expect(device.sent.isEmpty)
}
@Test func busyChangesAreReported() async {
    let (clock, _, c, _) = make(["a": pattern("A", (1, 100), (1, 0))])
    let log = StepLog()   // records true as .played, false as .ignored
    await c.setOnBusyChange { log.add(0, $0 ? .played : .ignored) }
    await c.handle(shown("a")); await clock.advance(by: 1000)
    #expect(log.steps.map(\.1) == [.played, .ignored])
    async let report = c.preview(pattern("X", (7, 0)), onStep: nil)
    await clock.advance(by: 1000)
    _ = await report
    #expect(log.steps.map(\.1) == [.played, .ignored, .played, .ignored])
}
@Test func feelingAWaveformTheMouseLacksDoesNotLeaveTheCoordinatorBusy() async {
    let (clock, device, c, _) = make(["a": longA, "b": pattern("B", (5, 0))])
    await c.handle(shown("a")); await clock.advance(by: 350)
    let result = await c.previewWaveform(99)
    await clock.advance(by: 100)
    let playing = await c.isPlaying
    #expect(result == .failed && !playing)
    await c.handle(shown("b")); await clock.advance(by: 100)
    #expect(device.sent.last?.waveform == 5)
}
@Test func aNotificationArrivingWhileAWaveformIsFeltPlaysRightAfterIt() async {
    let (clock, device, c, _) = make(["b": pattern("B", (5, 0))])
    device.replyDelayMs = 200
    async let result = c.previewWaveform(9)
    await clock.advance(by: 50)
    await c.handle(shown("b"))
    await clock.advance(by: 3000)
    _ = await result
    #expect(device.sentWaveforms == [9, 5])
    #expect(device.sentTimes == [0, 770])                          // once waveform 9 has died away
}
