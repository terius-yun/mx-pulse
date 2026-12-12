import Foundation
@testable import MXPulseCore

/// A clock the test moves by hand. `advance` wakes every sleeper whose time has come, earliest
/// first, and gives the woken tasks a moment to run before going on.
final class FakeClock: PulseClock, @unchecked Sendable {
    private struct Waiter { let id: Int; let until: Int; let continuation: CheckedContinuation<Void, Error> }
    private let lock = NSLock()
    private var now = 0
    private var nextID = 0
    private var waiters: [Waiter] = []

    func nowMs() -> Int { lock.withLock { now } }

    func sleep(untilMs: Int) async throws {
        try Task.checkCancellation()
        let id = lock.withLock { () -> Int in nextID += 1; return nextID }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let resumeNow: Result<Void, Error>? = lock.withLock {
                    if Task.isCancelled { return .failure(CancellationError()) }
                    if untilMs <= now { return .success(()) }
                    waiters.append(Waiter(id: id, until: untilMs, continuation: continuation))
                    return nil
                }
                if let resumeNow { continuation.resume(with: resumeNow) }
            }
        } onCancel: {
            let waiter = lock.withLock { () -> Waiter? in
                guard let i = waiters.firstIndex(where: { $0.id == id }) else { return nil }
                return waiters.remove(at: i)
            }
            waiter?.continuation.resume(throwing: CancellationError())
        }
    }

    func advance(by ms: Int) async {
        let target = nowMs() + ms
        await settle()
        while true {
            let next = lock.withLock { () -> Waiter? in
                guard let w = waiters.filter({ $0.until <= target }).min(by: { ($0.until, $0.id) < ($1.until, $1.id) }) else { return nil }
                waiters.removeAll { $0.id == w.id }
                now = max(now, w.until)
                return w
            }
            guard let next else { break }
            next.continuation.resume()
            await settle()
        }
        lock.withLock { now = target }
        await settle()
    }

    /// Lets every task that can run do so.
    func settle() async {
        for _ in 0..<8 {
            for _ in 0..<25 { await Task.yield() }
            try? await Task.sleep(nanoseconds: 300_000)
        }
    }
}

final class FakeDevice: HapticDevice, @unchecked Sendable {
    private let lock = NSLock()
    private let clock: FakeClock
    private var _state: DeviceState = .ready(supported: Set(Array(0...14) + [27]), hapticsEnabled: true)
    private var _results: [PlayResult] = []
    private var _replyDelayMs = 0
    private var _sent: [(waveform: UInt8, atMs: Int)] = []

    init(clock: FakeClock) { self.clock = clock }

    var state: DeviceState {
        get { lock.withLock { _state } }
        set { lock.withLock { _state = newValue } }
    }
    /// Used up from the front, one per play. `.played` once it is empty.
    var results: [PlayResult] {
        get { lock.withLock { _results } }
        set { lock.withLock { _results = newValue } }
    }
    var replyDelayMs: Int {
        get { lock.withLock { _replyDelayMs } }
        set { lock.withLock { _replyDelayMs = newValue } }
    }
    var sent: [(waveform: UInt8, atMs: Int)] { lock.withLock { _sent } }
    var sentWaveforms: [UInt8] { sent.map(\.waveform) }
    var sentTimes: [Int] { sent.map(\.atMs) }

    func play(_ waveform: UInt8) async -> PlayResult {
        let (delay, result) = lock.withLock { () -> (Int, PlayResult) in
            _sent.append((waveform, clock.nowMs()))
            return (_replyDelayMs, _results.isEmpty ? .played : _results.removeFirst())
        }
        if delay > 0 { try? await clock.sleep(untilMs: clock.nowMs() + delay) }
        return result
    }
}

final class StepLog: @unchecked Sendable {
    private let lock = NSLock()
    private var _steps: [(Int, StepOutcome)] = []
    func add(_ i: Int, _ o: StepOutcome) { lock.withLock { _steps.append((i, o)) } }
    var steps: [(Int, StepOutcome)] { lock.withLock { _steps } }
}

func steps(_ pairs: (UInt8, Int)...) -> [PatternStep] { pairs.map { PatternStep(waveform: $0.0, waitMs: $0.1) } }
func pattern(_ id: String = "p", _ pairs: (UInt8, Int)...) -> Pattern {
    Pattern(id: id, name: id, steps: pairs.map { PatternStep(waveform: $0.0, waitMs: $0.1) })
}
