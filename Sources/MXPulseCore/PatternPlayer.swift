import Foundation

public enum StepOutcome: Equatable, Sendable {
    case played
    /// The mouse was still playing the previous waveform and did not play this one.
    case ignored
    /// The mouse does not have this waveform; nothing was sent.
    case unsupported
}

public struct PlaybackReport: Equatable, Sendable {
    /// Steps the mouse ignored, counted from 0.
    public var ignoredSteps: [Int] = []
    public var unsupportedSteps: [Int] = []
    /// True when every step was gone through. False when it was stopped, failed, or had no mouse.
    public var completed = false
    /// When the last waveform sent should have finished vibrating. A waveform sent before this is
    /// likely to be ignored.
    public var busyUntilMs = 0
}

/// Plays one pattern at a time on the mouse.
public actor PatternPlayer {
    /// Allowed for a waveform whose length has not been measured.
    public static let unknownWaveformMs = 300
    /// How long a command and its reply normally take together.
    static let usualRoundTripMs = 30

    private let device: HapticDevice
    private let clock: PulseClock
    private var current: Task<PlaybackReport, Never>?
    private var generation = 0

    public init(device: HapticDevice, clock: PulseClock) {
        self.device = device
        self.clock = clock
    }

    public var isPlaying: Bool { current != nil }

    /// Starting a pattern stops the one in progress. `onStep` is called as each step is done.
    public func play(_ pattern: Pattern,
                     onStep: (@Sendable (Int, StepOutcome) -> Void)? = nil) async -> PlaybackReport {
        current?.cancel()
        generation += 1
        let mine = generation
        let task = Task { [device, clock] in await Self.run(pattern, device: device, clock: clock, onStep: onStep) }
        current = task
        let report = await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
        if generation == mine { current = nil }
        return report
    }

    public func stop() { current?.cancel() }

    private static func run(_ pattern: Pattern, device: HapticDevice, clock: PulseClock,
                            onStep: (@Sendable (Int, StepOutcome) -> Void)?) async -> PlaybackReport {
        var report = PlaybackReport()
        report.busyUntilMs = clock.nowMs()
        guard case .ready(let supported, _) = device.state else { return report }
        var nextAt = clock.nowMs()
        for (index, step) in pattern.steps.enumerated() {
            do { try await clock.sleep(untilMs: nextAt) } catch { return report }
            if Task.isCancelled { return report }
            // The wait runs from when the waveform starts. That is normally when the step is
            // sent, but a command sometimes takes most of a second to reach the mouse, and the
            // waveform starts that much late. The reply tells: it comes right after the start.
            let sentAt = clock.nowMs()
            var startedAt = sentAt
            if supported.contains(step.waveform) {
                let length = WaveformCatalog.info(step.waveform)?.approxDurationMs ?? unknownWaveformMs
                let result = await device.play(step.waveform)
                startedAt = max(sentAt, clock.nowMs() - usualRoundTripMs)
                report.busyUntilMs = max(report.busyUntilMs, startedAt + length)
                switch result {
                case .played: onStep?(index, .played)
                case .ignoredBusy: report.ignoredSteps.append(index); onStep?(index, .ignored)
                case .failed: return report
                }
            } else {
                report.unsupportedSteps.append(index)
                onStep?(index, .unsupported)
            }
            nextAt = max(startedAt + max(step.waitMs, 0), clock.nowMs())
        }
        report.completed = !Task.isCancelled
        return report
    }
}
