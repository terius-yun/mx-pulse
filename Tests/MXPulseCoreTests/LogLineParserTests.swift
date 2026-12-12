import Testing
import Foundation
@testable import MXPulseCore

func fixtureLines(_ name: String) -> [String] {
    let url = Bundle.module.url(forResource: "Fixtures/\(name)", withExtension: "ndjson")!
    return try! String(contentsOf: url, encoding: .utf8).components(separatedBy: "\n")
}
private func events(_ name: String) -> [NotificationEvent] { fixtureLines(name).compactMap { LogLineParser.parse($0) } }
private func line(_ message: String) -> String {
    String(data: try! JSONSerialization.data(withJSONObject: ["eventMessage": message]), encoding: .utf8)!
}

// Each fixture is every line the system logged for one real notification.
@Test func aDeliveredBannerIsShownOnce() {
    #expect(events("shown") == [NotificationEvent(appId: "com.apple.ScriptEditor2", presentation: .shown)])
}
@Test func aNotificationHeldBackByAFocusIsSuppressed() {
    #expect(events("focus") == [NotificationEvent(appId: "com.apple.ScriptEditor2", presentation: .suppressedByFocus)])
}
@Test func aNotificationFromAnAppWithNotificationsOffGivesNoEvent() {
    #expect(events("style-none").isEmpty)
}
@Test func junkLinesAreIgnored() {
    let junk = ["", "Filtering the log data using \"process == …\"", "{", "[1,2]", "{\"eventMessage\":12}",
                line("Delivering <NotificationRecord app:\"a.b\" ident:\"x\">"),
                line("addOrUpdate(record: AB, present: false): listItem: a.b:AB, alertStyle: banner, muted: false"),
                line("addOrUpdate(record: AB, present: true): alertStyle: banner, muted: false"),      // no listItem
                line("addOrUpdate(record: AB, present: true): listItem: a.b:AB, alertStyle: banner"),  // no muted
                line("addOrUpdate(record: AB, present: true): listItem: :AB, alertStyle: banner, muted: false"),  // no app
                line("addOrUpdate listItem: a.b:AB, canDisplayWhileCenterIsClosed: true")]
    for l in junk { #expect(LogLineParser.parse(l) == nil, "\(l)") }
}
// Seen from a real app: some list items carry a second part between the app and the record.
@Test func theAppIdentifierIsEverythingBeforeTheFirstColon() {
    let e = LogLineParser.parse(line("addOrUpdate(record: 9ABC1234, present: true): listItem: com.example.editor:F551E246:9ABC1234, alertStyle: banner, muted: false, pinned: false"))
    #expect(e == NotificationEvent(appId: "com.example.editor", presentation: .shown))
}
@Test func aMessageWithNewlinesAndQuotesStillParses() {
    let e = LogLineParser.parse(line("addOrUpdate(record: 1, present: true): listItem: a.b:1, alertStyle: banner, muted: true, note: \"x\"\n  more"))
    #expect(e == NotificationEvent(appId: "a.b", presentation: .suppressedByFocus))
}
