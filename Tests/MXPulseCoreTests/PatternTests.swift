import Testing
import Foundation
@testable import MXPulseCore

@Test func catalogHasTheSixteenSupportedWaveforms() {
    #expect(WaveformCatalog.all.map(\.id) == Array(0...14) + [27])
    #expect(WaveformCatalog.info(9)?.name == "wave")
    #expect(WaveformCatalog.info(15) == nil)
    #expect(WaveformCatalog.all.allSatisfy { !$0.iconPath.isEmpty })
}
@Test func thereAreThreePresets() {
    #expect(Presets.all.map(\.name) == ["프리셋 1", "프리셋 2", "프리셋 3"])
    #expect(Presets.all.map(\.id) == ["preset.1", "preset.2", "preset.3"])
    #expect(Presets.all.map { $0.steps.map(\.waveform) } == [[0], [0, 0], [14]])
    #expect(Presets.all.map { $0.steps.map(\.waitMs) } == [[0], [280, 0], [0]])
}
@Test func totalLengthIsWaitsPlusLastWaveform() {
    let p = Pattern(id: "x", name: "x", steps: [.init(waveform: 2, waitMs: 150), .init(waveform: 9, waitMs: 0)])
    #expect(p.totalMs == 150 + 770)
}
@Test func anEmptyPatternHasNoLength() {
    #expect(Pattern(id: "x", name: "x", steps: []).totalMs == 0)
}
@Test func waveformNamesAreShownWithSpaces() {
    #expect(WaveformCatalog.info(0)?.displayName == "sharp state change")
    #expect(WaveformCatalog.info(27)?.displayName == "faint collision")
    #expect(WaveformCatalog.all.allSatisfy { !$0.displayName.contains("_") })
}
// The editor fills in a wait the user can then change: the waveform's own length plus a gap.
@Test func aStepWithoutAWaitGetsItsWaveformLengthPlusAGap() {
    var p = Pattern(id: "x", name: "x", steps: [.init(waveform: 0, waitMs: 0), .init(waveform: 2, waitMs: 999), .init(waveform: 9, waitMs: 0)])
    p.fillMissingWaits()
    #expect(p.steps.map(\.waitMs) == [130 + 150, 999, 0])        // a chosen wait stays; the last step needs none
}
@Test func aWaveformOfUnknownLengthIsAllowedFor() {
    #expect(PatternStep.defaultWaitMs(after: 99) == 300 + 150)
    #expect(PatternStep.defaultWaitMs(after: 14) == 820 + 150)
}
@Test func changingAWaveformMovesAWaitThatWasStillTheDefault() {
    var p = Pattern(id: "x", name: "x", steps: [.init(waveform: 0, waitMs: 280), .init(waveform: 0, waitMs: 500), .init(waveform: 2, waitMs: 0)])
    p.setWaveform(9, at: 0)
    p.setWaveform(9, at: 1)
    p.setWaveform(9, at: 7)                                        // no such step: nothing happens
    #expect(p.steps.map(\.waveform) == [9, 9, 2])
    #expect(p.steps.map(\.waitMs) == [770 + 150, 500, 0])
}
@Test func thePresetsUseTheDefaultWaits() {
    for preset in Presets.all {
        var copy = preset
        copy.fillMissingWaits()
        #expect(copy == preset)
    }
    #expect(Presets.all[1].steps[0].waitMs == PatternStep.defaultWaitMs(after: 0))
}
