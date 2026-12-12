import Foundation

/// Turns notifications into vibrations without letting them pile up.
///
/// - One app vibrates at most once per cooldown, counted from when its last vibration started.
/// - While a pattern plays, one other notification may wait; a newer one takes its place.
/// - A pattern that has been playing for two seconds is cut short for the one that is waiting,
///   since a pattern may be any length.
public actor PulseCoordinator {
    public static let interruptAfterMs = 2000

    private let device: HapticDevice
    private let clock: PulseClock
    private let ownAppId: String
    private let settings: @Sendable () -> PulseSettings
    private let player: PatternPlayer

    private var lastStartedAt: [String: Int] = [:]
    private var waiting: (app: String, pattern: Pattern)?
    private var busy = false { didSet { if busy != oldValue { onBusyChange?(busy) } } }
    private var onBusyChange: (@Sendable (Bool) -> Void)?
    /// Changes whenever what is playing changes hands, so a finished playback knows if it is stale.
    private var token = 0
    private var playStartedAt = 0
    /// True while a notification's pattern is playing. A preview is never cut short.
    private var interruptible = false
    private var interruptTask: Task<Void, Never>?
    private var suppressedApp: String?

    public init(device: HapticDevice, clock: PulseClock, ownAppId: String,
                settings: @escaping @Sendable () -> PulseSettings) {
        self.device = device
        self.clock = clock
        self.ownAppId = ownAppId
        self.settings = settings
        self.player = PatternPlayer(device: device, clock: clock)
    }

    public var isPlaying: Bool { busy }

    /// Called whenever a vibration starts or the mouse falls quiet again, for showing a stop button.
    public func setOnBusyChange(_ handler: (@Sendable (Bool) -> Void)?) { onBusyChange = handler }

    public func handle(_ event: NotificationEvent) {
        let app = event.appId.lowercased()
        if app == suppressedApp { return }
        let current = settings()
        guard let pattern = RuleEngine.pattern(for: event, settings: current, ownAppId: ownAppId) else { return }
        if let last = lastStartedAt[app], clock.nowMs() - last < current.sameAppCooldownMs { return }
        // Nothing is saved up for a mouse that is not there.
        guard case .ready = device.state else { return }
        if busy {
            waiting = (app, pattern)
            armInterrupt()
        } else {
            start(app: app, pattern: pattern)
        }
    }

    /// Plays a pattern for the editor: at once, in place of anything playing or waiting, and
    /// without counting towards any app's cooldown.
    public func preview(_ pattern: Pattern,
                        onStep: (@Sendable (Int, StepOutcome) -> Void)?) async -> PlaybackReport {
        let mine = takeOver()
        busy = true
        let report = await player.play(pattern, onStep: onStep)
        Task { await self.finished(mine, report) }
        return report
    }

    public func previewWaveform(_ id: UInt8) async -> PlayResult {
        let mine = takeOver()
        await player.stop()
        guard mine == token else { return .failed }
        guard case .ready(let supported, _) = device.state, supported.contains(id) else {
            // What was playing has been stopped, so the mouse is free again.
            await finished(mine, PlaybackReport())
            return .failed
        }
        busy = true
        let sentAt = clock.nowMs()
        let result = await device.play(id)
        // Ends like a pattern does: wait for the waveform to die away, then start whichever
        // notification arrived meanwhile.
        var report = PlaybackReport()
        let length = WaveformCatalog.info(id)?.approxDurationMs ?? PatternPlayer.unknownWaveformMs
        report.busyUntilMs = result == .played ? sentAt + length : clock.nowMs()
        Task { await self.finished(mine, report) }
        return result
    }

    /// Stops the vibration and forgets the notification that was waiting.
    public func stopAll() async {
        takeOver()
        busy = false
        await player.stop()
    }

    /// While a detection check runs, the test notification's app must not vibrate.
    public func setSuppressed(appId: String?) { suppressedApp = appId?.lowercased() }

    @discardableResult
    private func takeOver() -> Int {
        waiting = nil
        interruptTask?.cancel()
        interruptTask = nil
        interruptible = false
        token += 1
        return token
    }

    private func start(app: String, pattern: Pattern) {
        busy = true
        token += 1
        let mine = token
        playStartedAt = clock.nowMs()
        lastStartedAt[app] = playStartedAt
        interruptible = true
        Task {
            let report = await player.play(pattern)
            await self.finished(mine, report)
        }
    }

    private func finished(_ mine: Int, _ report: PlaybackReport) async {
        guard mine == token else { return }
        interruptTask?.cancel()
        interruptTask = nil
        interruptible = false
        // Let the last waveform die away, or the next pattern's first step would be ignored.
        try? await clock.sleep(untilMs: report.busyUntilMs)
        guard mine == token else { return }
        if let next = waiting {
            waiting = nil
            start(app: next.app, pattern: next.pattern)
        } else {
            busy = false
        }
    }

    private func armInterrupt() {
        guard interruptible else { return }
        interruptTask?.cancel()
        let deadline = playStartedAt + Self.interruptAfterMs
        let mine = token
        interruptTask = Task {
            do { try await clock.sleep(untilMs: deadline) } catch { return }
            await self.interrupt(mine)
        }
    }

    private func interrupt(_ mine: Int) async {
        guard mine == token, interruptible, waiting != nil else { return }
        await player.stop()
    }
}
