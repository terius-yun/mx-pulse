import Foundation

/// One step of a pattern: a waveform, then how long to wait before the next step.
public struct PatternStep: Codable, Equatable, Sendable {
    public var waveform: UInt8
    /// Counted from the moment this step is sent, not from when its vibration ends.
    public var waitMs: Int

    /// The pause the editor leaves between one waveform's end and the next one's start.
    public static let gapMs = 150
    /// What a waveform of unmeasured length is taken to last.
    public static let unknownLengthMs = 300

    /// The wait the editor fills in after a waveform: its own length, then the gap.
    public static func defaultWaitMs(after waveform: UInt8) -> Int {
        (WaveformCatalog.info(waveform)?.approxDurationMs ?? unknownLengthMs) + gapMs
    }

    /// Ten minutes. Not a limit anyone composing a pattern will meet; it keeps the arithmetic safe.
    public static let maxWaitMs = 600_000

    public init(waveform: UInt8, waitMs: Int) { self.waveform = waveform; self.waitMs = waitMs }
}

/// A vibration the user feels as one thing: steps played in order. There is no limit on how many.
public struct Pattern: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var steps: [PatternStep]

    public init(id: String, name: String, steps: [PatternStep]) { self.id = id; self.name = name; self.steps = steps }

    /// Roughly how long the whole pattern takes: the waits, then the last waveform itself.
    /// A last waveform of unknown length counts as nothing, see `lastWaveformLengthIsKnown`.
    public var totalMs: Int {
        guard let last = steps.last else { return 0 }
        let waits = steps.dropLast().reduce(0) { $0 + max($1.waitMs, 0) }
        return waits + (WaveformCatalog.info(last.waveform)?.approxDurationMs ?? 0)
    }

    /// Gives every step that is followed by another, and has no wait, the default one. The editor
    /// does this after each change, so a newly added waveform never runs into the next.
    public mutating func fillMissingWaits() {
        for i in steps.indices.dropLast() where steps[i].waitMs <= 0 {
            steps[i].waitMs = PatternStep.defaultWaitMs(after: steps[i].waveform)
        }
    }

    /// Changes a step's waveform. A wait that was still the default follows the new waveform's
    /// length; one the user chose stays.
    public mutating func setWaveform(_ waveform: UInt8, at index: Int) {
        guard steps.indices.contains(index) else { return }
        if steps[index].waitMs == PatternStep.defaultWaitMs(after: steps[index].waveform) {
            steps[index].waitMs = PatternStep.defaultWaitMs(after: waveform)
        }
        steps[index].waveform = waveform
    }

    public var lastWaveformLengthIsKnown: Bool {
        guard let last = steps.last else { return true }
        return WaveformCatalog.info(last.waveform)?.approxDurationMs != nil
    }
}

/// The patterns a new installation starts with. They are ordinary patterns: the user may rename,
/// change or delete them like any other.
public enum Presets {
    public static let all: [Pattern] = [
        Pattern(id: "preset.1", name: "프리셋 1", steps: [.init(waveform: 0, waitMs: 0)]),
        Pattern(id: "preset.2", name: "프리셋 2", steps: [.init(waveform: 0, waitMs: 280), .init(waveform: 0, waitMs: 0)]),
        Pattern(id: "preset.3", name: "프리셋 3", steps: [.init(waveform: 14, waitMs: 0)]),
    ]

    /// Version 1 of the settings file had five fixed presets; each maps to the nearest of the three.
    static let fromVersion1 = ["preset.single": "preset.1", "preset.double": "preset.2", "preset.triple": "preset.2",
                               "preset.long": "preset.3", "preset.double-long": "preset.3"]
}
