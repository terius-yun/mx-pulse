import Foundation

/// Turns one line of `log stream --style ndjson` into a notification, when it is one.
///
/// Notification Center logs `addOrUpdate(record: U, present: true): listItem: APP:U, alertStyle: …,
/// muted: …` once for each notification it is asked to put on screen (the list item is the app's
/// identifier, a colon, then one or more further parts; identifiers never contain a colon); `muted: true` means a Focus
/// held it back. A notification that is not to be shown only gets the `present: false` form, so it
/// produces no event at all.
public enum LogLineParser {
    static let prefix = "addOrUpdate(record:"

    public static func parse(_ ndjsonLine: String) -> NotificationEvent? {
        guard ndjsonLine.hasPrefix("{"), let data = ndjsonLine.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let message = object["eventMessage"] as? String else { return nil }
        return parse(message: message)
    }

    static func parse(message: String) -> NotificationEvent? {
        guard message.hasPrefix(prefix), message.contains("present: true"),
              let item = value(after: "listItem: ", in: message),
              let muted = value(after: "muted: ", in: message),
              let colon = item.firstIndex(of: ":") else { return nil }
        let appId = String(item[..<colon])
        guard !appId.isEmpty, muted == "true" || muted == "false" else { return nil }
        return NotificationEvent(appId: appId, presentation: muted == "true" ? .suppressedByFocus : .shown)
    }

    /// The text between `key` and the next comma (or the end of the line).
    private static func value(after key: String, in message: String) -> String? {
        guard let start = message.range(of: key)?.upperBound else { return nil }
        let rest = message[start...]
        let end = rest.firstIndex(where: { $0 == "," || $0 == "\n" }) ?? rest.endIndex
        return String(rest[..<end]).trimmingCharacters(in: .whitespaces)
    }
}
