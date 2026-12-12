import Testing
import Foundation
@testable import MXPulseCore

private func stream() -> (AsyncStream<NotificationEvent>, AsyncStream<NotificationEvent>.Continuation) {
    AsyncStream<NotificationEvent>.makeStream()
}

@Test func checkPassesWhenTheTestAppIsSeen() async {
    let (events, feed) = stream(), clock = FakeClock()
    async let ok = DetectionCheck.run(events: events, clock: clock) {
        feed.yield(NotificationEvent(appId: "COM.apple.scripteditor2", presentation: .suppressedByFocus))
    }
    await clock.advance(by: 100)
    #expect(await ok)
}
@Test func checkFailsAfterTheTimeout() async {
    let (events, _) = stream(), clock = FakeClock()
    async let ok = DetectionCheck.run(events: events, clock: clock) {}
    await clock.advance(by: 4999)
    await clock.advance(by: 1)
    #expect(await ok == false)
}
@Test func otherAppsDoNotPassTheCheck() async {
    let (events, feed) = stream(), clock = FakeClock()
    async let ok = DetectionCheck.run(events: events, clock: clock) {
        feed.yield(NotificationEvent(appId: "com.other.app", presentation: .shown))
    }
    await clock.advance(by: 5000)
    #expect(await ok == false)
}
@Test func theTestNotificationIsPostedOnce() async {
    let (events, feed) = stream(), clock = FakeClock(), posts = StepLog()
    async let ok = DetectionCheck.run(events: events, clock: clock) {
        posts.add(0, .played)
        feed.yield(NotificationEvent(appId: DetectionCheck.testAppId, presentation: .shown))
    }
    await clock.advance(by: 10)
    #expect(await ok)
    #expect(posts.steps.count == 1)
}
