import Foundation

/// Decides which pattern, if any, a notification should play.
public enum RuleEngine {
    public static func pattern(for event: NotificationEvent, settings: PulseSettings, ownAppId: String) -> Pattern? {
        guard settings.enabled, event.appId.lowercased() != ownAppId.lowercased() else { return nil }
        switch event.presentation {
        case .shown: break
        case .suppressedByFocus: guard settings.vibrateWhenSuppressed else { return nil }
        // The user is already looking at that app, or chose not to be shown its notifications.
        case .notShown: return nil
        }
        guard let rule = settings.rule(for: event.appId) else { return settings.defaultPattern }
        switch rule.mode {
        case .off: return nil
        case .default: return settings.defaultPattern
        case .pattern: return rule.patternId.flatMap { settings.pattern(id: $0) } ?? settings.defaultPattern
        }
    }
}
