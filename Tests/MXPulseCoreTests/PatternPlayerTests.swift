import Testing
import Foundation
@testable import MXPulseCore

private func make() -> (FakeClock, FakeDevice, PatternPlayer) {
    let clock = FakeClock(), device = FakeDevice(clock: clock)
    return (clock, device, PatternPlayer(device: device, clock: clock))
}

@Test func stepsGoOutAtTheirWaits() async {
    let (clock, device, player) = make()
    async let report = player.play(pattern("p", (2, 150), (2, 400), (9, 0)))
    await clock.advance(by: 1000)
    let r = await report
    #expect(device.sentTimes == [0, 150, 550] && device.sentWaveforms == [2, 2, 9])
    #expect(r.completed && r.ignoredSteps.isEmpty && r.unsupportedSteps.isEmpty)
}
@Test func anEmptyPatternCompletesAtOnce() async {
    let (_, device, player) = make()
    let r = await player.play(pattern("p"))
    #expect(r.completed && device.sent.isEmpty)
}
@Test func anIgnoredStepIsReportedAndSkipped() async {
    let (clock, device, player) = make()
    device.results = [.played, .ignoredBusy, .played]
    async let report = player.play(pattern("p", (9, 100), (9, 100), (9, 0)))
    await clock.advance(by: 500)
    let r = await report
    #expect(device.sent.count == 3 && r.ignoredSteps == [1] && r.completed)
}
@Test func aFailureEndsThePattern() async {
    let (clock, device, player) = make()
    device.results = [.played, .failed]
    async let report = player.play(pattern("p", (2, 100), (2, 100), (2, 0)))
    await clock.advance(by: 500)
    let r = await report
    #expect(device.sent.count == 2 && !r.completed)
}
@Test func unsupportedWaveformsAreNotSentButTheirWaitIsKept() async {
    let (clock, device, player) = make()
    async let report = player.play(pattern("p", (2, 100), (15, 100), (2, 0)))
    await clock.advance(by: 500)
    let r = await report
    #expect(device.sentWaveforms == [2, 2] && device.sentTimes == [0, 200])
    #expect(r.unsupportedSteps == [1] && r.completed)
}
@Test func nothingIsSentWhenTheMouseIsGone() async {
    let (_, device, player) = make()
    device.state = .disconnected
    let r = await player.play(pattern("p", (2, 0)))
    #expect(device.sent.isEmpty && !r.completed)
}
@Test func stopEndsPlaybackBeforeTheNextStep() async {
    let (clock, device, player) = make()
    async let report = player.play(pattern("p", (2, 150), (2, 0)))
    await clock.advance(by: 50)
    await player.stop()
    await clock.advance(by: 500)
    let r = await report
    #expect(device.sent.count == 1 && !r.completed)
    let playing = await player.isPlaying
    #expect(!playing)
}
@Test func stopWithNothingPlayingDoesNothing() async {
    let (_, _, player) = make()
    await player.stop()
    let playing = await player.isPlaying
    #expect(!playing)
}
@Test func aSlowReplyDelaysTheNextStepButKeepsOrder() async {
    let (clock, device, player) = make()
    device.replyDelayMs = 600
    async let report = player.play(pattern("p", (1, 150), (2, 150), (3, 0)))
    await clock.advance(by: 3000)
    let r = await report
    // Each waveform is taken to have started about 30 ms before its reply, and the wait runs from there.
    #expect(device.sentTimes == [0, 720, 1440] && device.sentWaveforms == [1, 2, 3] && r.completed)
}
// Seen on a real mouse: a command now and then takes 700 ms to arrive. The waveform starts that
// much late, and the next one, sent on the original schedule, was ignored.
@Test func aCommandThatArrivedLateStillLeavesRoomForItsWaveform() async {
    let (clock, device, player) = make()
    device.replyDelayMs = 700
    async let report = player.play(pattern("p", (14, 970), (14, 0)))
    await clock.advance(by: 5000)
    let r = await report
    #expect(device.sentTimes == [0, 670 + 970])
    #expect(r.busyUntilMs == 1640 + 670 + 820)
}
@Test func aVeryLongPatternPlaysToTheEnd() async {
    let (clock, device, player) = make()
    let long = Pattern(id: "long", name: "long", steps: Array(repeating: PatternStep(waveform: 2, waitMs: 10), count: 200))
    async let report = player.play(long)
    await clock.advance(by: 3000)
    let r = await report
    #expect(device.sent.count == 200 && r.completed)
}
@Test func onStepReportsEachOutcomeInOrder() async {
    let (clock, device, player) = make()
    device.results = [.played, .ignoredBusy]
    let log = StepLog()
    async let report = player.play(pattern("p", (2, 10), (2, 10), (15, 0))) { i, o in log.add(i, o) }
    await clock.advance(by: 100)
    _ = await report
    #expect(log.steps.map(\.0) == [0, 1, 2])
    #expect(log.steps.map(\.1) == [.played, .ignored, .unsupported])
}
@Test func theReportSaysWhenTheMouseWillBeQuietAgain() async {
    let (clock, _, player) = make()
    async let report = player.play(pattern("p", (2, 100), (9, 0)))   // 9 lasts about 770 ms
    await clock.advance(by: 200)
    let r = await report
    #expect(r.busyUntilMs == 100 + 770)
}
@Test func aNewPlayReplacesTheOneInProgress() async {
    let (clock, device, player) = make()
    async let first = player.play(pattern("a", (1, 100), (1, 100), (1, 0)))
    await clock.advance(by: 50)
    async let second = player.play(pattern("b", (5, 0)))
    await clock.advance(by: 500)
    let (a, b) = await (first, second)
    #expect(!a.completed && b.completed)
    #expect(device.sentWaveforms == [1, 5])
}
