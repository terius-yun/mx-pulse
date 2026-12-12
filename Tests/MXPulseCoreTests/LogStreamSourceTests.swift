import Testing
import Foundation
@testable import MXPulseCore

private final class Collected: @unchecked Sendable {
    private let lock = NSLock(); private var _events: [NotificationEvent] = []
    func add(_ e: NotificationEvent) { lock.withLock { _events.append(e) } }
    var events: [NotificationEvent] { lock.withLock { _events } }
}
private func fixturePath(_ name: String) -> String {
    Bundle.module.url(forResource: "Fixtures/\(name)", withExtension: "ndjson")!.path
}
private func shell(_ script: String, restartDelaysMs: [Int] = [20]) -> LogStreamSource {
    LogStreamSource(executable: URL(fileURLWithPath: "/bin/sh"), arguments: ["-c", script], restartDelaysMs: restartDelaysMs)
}
private func waitUntil(_ timeout: Double = 3, _ condition: () -> Bool) async {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition(), Date() < deadline { try? await Task.sleep(nanoseconds: 10_000_000) }
}
private func isAlive(_ pid: Int32) -> Bool { kill(pid, 0) == 0 }

@Test func linesFromTheChildBecomeEvents() async {
    let source = shell("cat '\(fixturePath("shown"))'; sleep 5"), got = Collected()
    source.start { got.add($0) }
    await waitUntil { !got.events.isEmpty }
    source.stop()
    #expect(got.events == [NotificationEvent(appId: "com.apple.ScriptEditor2", presentation: .shown)])
}
@Test func junkOutputIsSkipped() async {
    let source = shell("echo junk; echo '{'; printf 'no newline yet'; cat '\(fixturePath("focus"))'; sleep 5"), got = Collected()
    source.start { got.add($0) }
    await waitUntil { !got.events.isEmpty }
    source.stop()
    #expect(got.events == [NotificationEvent(appId: "com.apple.ScriptEditor2", presentation: .suppressedByFocus)])
}
@Test func anOverlongLineIsDroppedAndTheNextStillParses() async {
    // 2 MB without a newline, then a real notification.
    let source = shell("head -c 2097152 /dev/zero | tr '\\0' 'x'; echo; cat '\(fixturePath("shown"))'; sleep 5"), got = Collected()
    source.start { got.add($0) }
    await waitUntil(6) { !got.events.isEmpty }
    source.stop()
    #expect(got.events.count == 1)
}
@Test func theChildIsRestartedWhenItDies() async {
    let source = shell("exit 1")
    source.start { _ in }
    await waitUntil { source.restartCount >= 2 }
    #expect(source.restartCount >= 2)
    source.stop()
}
@Test func stopKillsTheChildAndDoesNotRestart() async throws {
    let source = shell("exec sleep 60")
    source.start { _ in }
    await waitUntil { source.childPID != nil }
    let pid = try #require(source.childPID)
    #expect(isAlive(pid) && source.isRunning)
    source.stop()
    await waitUntil { !isAlive(pid) }
    #expect(!isAlive(pid) && !source.isRunning)
    let restarts = source.restartCount
    try await Task.sleep(nanoseconds: 150_000_000)
    #expect(source.restartCount == restarts && source.childPID == nil)
}
@Test func aChildThatIgnoresTheFirstSignalIsStillKilled() async throws {
    let source = shell("trap '' TERM; while :; do sleep 1; done")
    source.start { _ in }
    await waitUntil { source.childPID != nil }
    let pid = try #require(source.childPID)
    source.stop()
    await waitUntil(4) { !isAlive(pid) }
    #expect(!isAlive(pid))
}
@Test func aMissingExecutableDoesNotCrash() async throws {
    let source = LogStreamSource(executable: URL(fileURLWithPath: "/nonexistent/log"), arguments: [], restartDelaysMs: [20])
    source.start { _ in }
    try await Task.sleep(nanoseconds: 100_000_000)
    #expect(!source.isRunning)
    source.stop()
}
@Test func theRealCommandAsksOnlyForNotificationCenterBannerLines() {
    let args = LogStreamSource.defaultArguments
    #expect(args.prefix(3) == ["stream", "--style", "ndjson"])
    let predicate = args.last ?? ""
    #expect(predicate.contains(#"process == "NotificationCenter""#) && predicate.contains(#"category == "banner""#))
    #expect(predicate.contains(#"BEGINSWITH "addOrUpdate(record:""#))
}
