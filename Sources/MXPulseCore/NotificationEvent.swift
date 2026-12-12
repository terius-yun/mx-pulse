import Foundation

public enum Presentation: Equatable, Sendable {
    /// A banner or alert appeared on screen.
    case shown
    /// The system kept it off the screen (a Focus such as Do Not Disturb).
    case suppressedByFocus
    /// It was not put on screen for any other reason, for instance the app is in front and declined.
    case notShown
}

/// One notification the system delivered. The log does not carry its title or text.
public struct NotificationEvent: Equatable, Sendable {
    public let appId: String
    public let presentation: Presentation

    public init(appId: String, presentation: Presentation) { self.appId = appId; self.presentation = presentation }
}

/// Where notifications come from. Tests use a fake.
public protocol NotificationSource: AnyObject {
    func start(onEvent: @escaping @Sendable (NotificationEvent) -> Void)
    func stop()
    var isRunning: Bool { get }
}
