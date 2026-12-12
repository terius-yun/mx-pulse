import Foundation

/// Finds out whether notifications are still being detected, by posting one and watching for it.
/// The log's wording can change with a macOS update, and detection would then stop without a sign.
public enum DetectionCheck {
    /// The test notification is posted with `osascript`, which the system files under Script Editor.
    public static let testAppId = "com.apple.ScriptEditor2"
    public static let timeoutMs = 5000

    /// True when a notification from `testAppId` arrives on `events` within `timeoutMs` of `post`.
    public static func run(events: AsyncStream<NotificationEvent>, clock: PulseClock,
                           post: @escaping @Sendable () -> Void) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                for await event in events where event.appId.lowercased() == testAppId.lowercased() { return true }
                return false
            }
            group.addTask {
                try? await clock.sleep(untilMs: clock.nowMs() + timeoutMs)
                return false
            }
            post()
            let first = await group.next() ?? false
            group.cancelAll()
            return first
        }
    }

    /// `message` is put inside an AppleScript string, so it must not contain a double quote.
    public static func postTestNotification(message: String = "Checking that notifications are detected.") {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        let text = message.replacingOccurrences(of: "\\", with: "").replacingOccurrences(of: "\"", with: "")
        process.arguments = ["-e", "display notification \"\(text)\" with title \"MX Pulse\""]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
    }
}
