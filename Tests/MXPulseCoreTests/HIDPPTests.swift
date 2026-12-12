import Testing
import Foundation
@testable import MXPulseCore

// The bytes here were read from a real MX Master 4 (firmware RBM27.03_0019) over Bluetooth.
private let zeros14 = [UInt8](repeating: 0, count: 14)

@Test func rootLookupPacket() {
    #expect(HIDPP.request(featureIndex: 0, function: 0, params: [0x19, 0xB0]) == [0x11, 0xFF, 0x00, 0x0A, 0x19, 0xB0] + zeros14)
}
@Test func playPacket() {
    let p = HIDPP.request(featureIndex: 0x0b, function: HIDPP.Function.play, params: [5])
    #expect(p.count == 20 && Array(p[0..<5]) == [0x11, 0xFF, 0x0b, 0x4A, 0x05])
    #expect(p[5...].allSatisfy { $0 == 0 })
}
@Test func tooManyParamsAreCutToThePacketLength() {
    #expect(HIDPP.request(featureIndex: 1, function: 0, params: [UInt8](repeating: 7, count: 40)).count == 20)
}
@Test func okReplyReturnsThePayload() {
    let r: [UInt8] = [0x11, 0xFF, 0x0b, 0x4A, 0x05, 0x00] + zeros14
    #expect(HIDPP.parse(r, featureIndex: 0x0b, function: 4) == .ok([0x05, 0x00] + zeros14))
}
@Test func errorReplyCarriesTheCode() {
    let r: [UInt8] = [0x11, 0xFF, 0xFF, 0x0b, 0x4A, 0x02] + zeros14
    #expect(HIDPP.parse(r, featureIndex: 0x0b, function: 4) == .error(0x02))
}
@Test func repliesToOtherRequestsAndShortReportsAreUnrelated() {
    #expect(HIDPP.parse([0x11, 0xFF, 0x0b, 0x1A, 0, 0], featureIndex: 0x0b, function: 4) == .unrelated)
    #expect(HIDPP.parse([0x11, 0xFF, 0xFF, 0x0c, 0x4A, 0x02], featureIndex: 0x0b, function: 4) == .unrelated)
    #expect(HIDPP.parse([0x02, 0x00, 0x01, 0x02, 0x03, 0x04], featureIndex: 0x0b, function: 4) == .unrelated)
    #expect(HIDPP.parse([0x11, 0xFF, 0x0b], featureIndex: 0x0b, function: 4) == .unrelated)
    #expect(HIDPP.parse([], featureIndex: 0x0b, function: 4) == .unrelated)
}
@Test func capabilityMaskGivesWaveforms0to14And27() {
    let payload: [UInt8] = [0x00, 0x01, 0x00, 0x3c, 0x08, 0x00, 0x7f, 0xff]
    #expect(HIDPP.supportedWaveforms(capabilities: payload) == Set(Array(0...14) + [27]))
    #expect(HIDPP.supportedWaveforms(capabilities: [0, 1]).isEmpty)
}
@Test func configurationAndBusyFlag() {
    #expect(HIDPP.hapticsEnabled(configuration: [0x01, 0x3c]))
    #expect(!HIDPP.hapticsEnabled(configuration: [0x00, 0x3c]))
    #expect(!HIDPP.hapticsEnabled(configuration: []))
    #expect(HIDPP.playWasIgnored([0x0e, 0x01]) && !HIDPP.playWasIgnored([0x05, 0x00]) && !HIDPP.playWasIgnored([0x05]))
}
