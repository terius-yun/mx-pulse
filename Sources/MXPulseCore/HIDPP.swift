import Foundation

/// The HID++ 2.0 packets the app exchanges with an MX Master 4. Nothing here touches a device.
///
/// A request is a 20 byte report: `[0x11, 0xFF, feature index, function << 4 | software id, params…]`.
/// The device answers with the same first four bytes, or with `0xFF` in place of the feature index
/// followed by the feature index, the function byte and an error code.
public enum HIDPP {
    public static let vendorID = 0x46d
    public static let productID = 0xb042
    public static let reportID: UInt8 = 0x11
    /// The device number of a mouse connected directly over Bluetooth.
    public static let deviceIndex: UInt8 = 0xFF
    /// Marks a reply as an answer to one of our requests rather than to another program's.
    public static let softwareID: UInt8 = 0x0A
    public static let packetLength = 20
    /// The haptic feature's ID. Its index differs between firmwares and is asked for on every connection.
    public static let hapticFeature: (UInt8, UInt8) = (0x19, 0xB0)

    /// The functions of the haptic feature the app uses. It never calls one that changes a setting.
    public enum Function {
        public static let capabilities: UInt8 = 0
        public static let configuration: UInt8 = 1
        public static let play: UInt8 = 4
    }

    public enum Reply: Equatable {
        case ok([UInt8])
        case error(UInt8)
        /// A report that is not the answer to this request: mouse movement, another program's reply.
        case unrelated
    }

    public static func request(featureIndex: UInt8, function: UInt8, params: [UInt8] = []) -> [UInt8] {
        var packet = [UInt8](repeating: 0, count: packetLength)
        packet[0] = reportID
        packet[1] = deviceIndex
        packet[2] = featureIndex
        packet[3] = function << 4 | softwareID
        for (i, byte) in params.prefix(packetLength - 4).enumerated() { packet[4 + i] = byte }
        return packet
    }

    /// `report` includes its report ID as the first byte.
    public static func parse(_ report: [UInt8], featureIndex: UInt8, function: UInt8) -> Reply {
        let call = function << 4 | softwareID
        guard report.count >= 4, report[0] == reportID, report[1] == deviceIndex else { return .unrelated }
        if report[2] == featureIndex, report[3] == call { return .ok(Array(report[4...])) }
        if report.count >= 6, report[2] == 0xFF, report[3] == featureIndex, report[4] == call { return .error(report[5]) }
        return .unrelated
    }

    /// Bytes 4 to 7 of the capabilities reply are a big-endian mask: bit n set means waveform n plays.
    public static func supportedWaveforms(capabilities: [UInt8]) -> Set<UInt8> {
        guard capabilities.count >= 8 else { return [] }
        let mask = capabilities[4..<8].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        return Set((0..<32).filter { mask >> UInt32($0) & 1 == 1 }.map(UInt8.init))
    }

    public static func hapticsEnabled(configuration: [UInt8]) -> Bool {
        guard let first = configuration.first else { return false }
        return first & 0x01 == 1
    }

    /// The second byte of a play reply was 1 only when the previous waveform was still playing, and
    /// the new one was then not felt. Taken to mean "ignored because busy".
    public static func playWasIgnored(_ payload: [UInt8]) -> Bool { payload.count >= 2 && payload[1] == 1 }
}
