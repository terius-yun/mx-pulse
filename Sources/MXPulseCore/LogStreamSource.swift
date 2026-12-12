import Foundation

/// Watches the system log for notifications by running `/usr/bin/log stream` as a child process.
///
/// There is no public API for another app's notifications. The child is restarted if it dies and
/// is always ended by `stop()`. Should this app be killed outright, the child's next write hits a
/// closed pipe and it ends as well.
public final class LogStreamSource: NotificationSource, @unchecked Sendable {
    public static let defaultArguments = [
        "stream", "--style", "ndjson", "--predicate",
        #"process == "NotificationCenter" AND subsystem == "com.apple.unc" AND category == "banner" AND eventMessage BEGINSWITH "addOrUpdate(record:""#,
    ]
    /// A line longer than this is not a notification; it is dropped rather than kept in memory.
    static let maxLineBytes = 1_048_576
    /// A child that lived this long was healthy, so the next restart starts from the first delay.
    static let healthyRunSeconds: TimeInterval = 30
    static let killAfterSeconds: TimeInterval = 1

    private let executable: URL
    private let arguments: [String]
    private let restartDelaysMs: [Int]
    private let queue = DispatchQueue(label: "MXPulse.LogStreamSource")

    private let lock = NSLock()
    private var _process: Process?
    private var _restartCount = 0

    // Only touched on `queue`.
    private var onEvent: (@Sendable (NotificationEvent) -> Void)?
    private var stopped = true
    private var delayIndex = 0
    private var pendingRestart: DispatchWorkItem?
    private var buffer = Data()
    private var discarding = false

    public init(executable: URL = URL(fileURLWithPath: "/usr/bin/log"),
                arguments: [String] = LogStreamSource.defaultArguments,
                restartDelaysMs: [Int] = [1000, 2000, 5000, 15000, 60000]) {
        self.executable = executable
        self.arguments = arguments
        self.restartDelaysMs = restartDelaysMs.isEmpty ? [1000] : restartDelaysMs
    }

    public var isRunning: Bool { lock.withLock { _process?.isRunning ?? false } }
    public var restartCount: Int { lock.withLock { _restartCount } }
    var childPID: Int32? { lock.withLock { _process.flatMap { $0.isRunning ? $0.processIdentifier : nil } } }

    public func start(onEvent: @escaping @Sendable (NotificationEvent) -> Void) {
        queue.async {
            guard self.stopped else { return }
            self.stopped = false
            self.onEvent = onEvent
            self.delayIndex = 0
            self.launch()
        }
    }

    /// Ends the child and does not start another.
    public func stop() {
        queue.sync {
            stopped = true
            pendingRestart?.cancel()
            pendingRestart = nil
            guard let process = lock.withLock({ _process }), process.isRunning else { return }
            process.terminate()
            let pid = process.processIdentifier
            // A child that ignores the polite signal is not left behind.
            DispatchQueue.global().asyncAfter(deadline: .now() + Self.killAfterSeconds) {
                if process.isRunning { kill(pid, SIGKILL) }
            }
        }
    }

    private func launch() {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        let startedAt = Date()
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { handle.readabilityHandler = nil; return }
            self?.queue.async { self?.consume(data) }
        }
        process.terminationHandler = { [weak self] _ in
            pipe.fileHandleForReading.readabilityHandler = nil
            self?.queue.async { self?.died(ranFor: Date().timeIntervalSince(startedAt)) }
        }
        buffer.removeAll()
        discarding = false
        do {
            try process.run()
            lock.withLock { _process = process }
        } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            died(ranFor: 0)
        }
    }

    private func died(ranFor seconds: TimeInterval) {
        lock.withLock { _process = nil }
        guard !stopped else { return }
        if seconds >= Self.healthyRunSeconds { delayIndex = 0 }
        let delay = restartDelaysMs[min(delayIndex, restartDelaysMs.count - 1)]
        delayIndex += 1
        let restart = DispatchWorkItem { [weak self] in
            guard let self, !self.stopped else { return }
            self.lock.withLock { self._restartCount += 1 }
            self.launch()
        }
        pendingRestart = restart
        queue.asyncAfter(deadline: .now() + .milliseconds(delay), execute: restart)
    }

    private func consume(_ data: Data) {
        var rest = data[...]
        while let newline = rest.firstIndex(of: 0x0A) {
            let piece = rest[..<newline]
            rest = rest[(newline + 1)...]
            if discarding {
                discarding = false
            } else if buffer.count + piece.count <= Self.maxLineBytes {
                buffer.append(piece)
                if let line = String(data: buffer, encoding: .utf8), let event = LogLineParser.parse(line) {
                    onEvent?(event)
                }
            }
            buffer.removeAll(keepingCapacity: true)
        }
        guard !discarding else { return }
        if buffer.count + rest.count > Self.maxLineBytes {
            buffer.removeAll()
            discarding = true
        } else {
            buffer.append(rest)
        }
    }
}
