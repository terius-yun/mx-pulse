import Foundation

/// Time as the player and the coordinator see it, so tests can move it by hand.
public protocol PulseClock: Sendable {
    /// Milliseconds on a clock that only goes forward.
    func nowMs() -> Int
    /// Returns at `untilMs`, or at once if that has passed. Throws when the task is cancelled.
    func sleep(untilMs: Int) async throws
}

public struct SystemClock: PulseClock {
    public init() {}

    public func nowMs() -> Int { Int(DispatchTime.now().uptimeNanoseconds / 1_000_000) }

    public func sleep(untilMs: Int) async throws {
        let remaining = untilMs - nowMs()
        try Task.checkCancellation()
        if remaining > 0 { try await Task.sleep(nanoseconds: UInt64(remaining) * 1_000_000) }
    }
}
