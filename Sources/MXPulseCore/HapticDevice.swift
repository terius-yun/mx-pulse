import Foundation

public enum PlayResult: Equatable, Sendable {
    case played
    /// The mouse answered but was still playing the previous waveform, so this one was not felt.
    case ignoredBusy
    /// No answer, an error answer, or no mouse.
    case failed
}

public enum DeviceState: Equatable, Sendable {
    case disconnected
    /// macOS refused to open the mouse: the app lacks Input Monitoring permission.
    case permissionDenied
    case ready(supported: Set<UInt8>, hapticsEnabled: Bool)
}

/// The mouse as the rest of the app sees it. Tests use a fake.
public protocol HapticDevice: AnyObject, Sendable {
    var state: DeviceState { get }
    func play(_ waveform: UInt8) async -> PlayResult
}
