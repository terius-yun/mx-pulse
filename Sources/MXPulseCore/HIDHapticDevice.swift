import Foundation
import IOKit.hid
import AppKit
import os

private let hidLog = Logger(subsystem: "app.mxpulse.MXPulse", category: "hid")

/// The real MX Master 4, reached through IOKit over Bluetooth.
///
/// All HID work happens on one thread of its own: IOKit delivers reports to the run loop the
/// manager is scheduled on, and requests have to go out one at a time. The only reports ever sent
/// are HID++ report 0x11 requests that read or play; nothing here changes a setting on the mouse,
/// and the standard haptic reports (0x3C, 0x3D) are never touched, because writing 0x3D drops the
/// Bluetooth connection.
public final class HIDHapticDevice: NSObject, HapticDevice, @unchecked Sendable {
    public static let replyTimeoutMs = 1000
    static let lookupRetryDelay: TimeInterval = 2
    static let lookupRetries = 5

    /// Called on the HID thread whenever `state` changes.
    public var onStateChange: (@Sendable (DeviceState) -> Void)?

    private let lock = NSLock()
    private var _state: DeviceState = .disconnected
    public var state: DeviceState { lock.withLock { _state } }

    private struct Request {
        let featureIndex: UInt8
        let function: UInt8
        let params: [UInt8]
        let completion: (HIDPP.Reply?) -> Void
    }

    // Everything below is only touched on the HID thread.
    private var thread: Thread?
    private var runLoop: CFRunLoop?
    private var manager: IOHIDManager?
    private var device: IOHIDDevice?
    private var hapticIndex: UInt8 = 0
    private var inFlight: Request?
    private var timeout: Timer?
    private var backlog: [Request] = []
    private var lookupAttempt = 0
    /// The mouse macOS would not let us open, kept so it can be tried again once permission is given.
    private var refused: IOHIDDevice?
    private var permissionTimer: Timer?
    private var askedForPermission = false
    private let inputBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)

    public override init() { super.init() }

    deinit { inputBuffer.deallocate() }

    /// Starts watching for the mouse. Safe to call once.
    public func start() {
        guard thread == nil else { return }
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [weak self] in
            self?.setUp()
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "MXPulse HID"
        self.thread = thread
        thread.start()
        ready.wait()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)
    }

    public func play(_ waveform: UInt8) async -> PlayResult {
        await withCheckedContinuation { continuation in
            onHIDThread {
                guard case .ready = self.state, self.device != nil else { return continuation.resume(returning: .failed) }
                self.enqueue(Request(featureIndex: self.hapticIndex, function: HIDPP.Function.play, params: [waveform]) { reply in
                    switch reply {
                    case .ok(let payload): continuation.resume(returning: HIDPP.playWasIgnored(payload) ? .ignoredBusy : .played)
                    default: continuation.resume(returning: .failed)
                    }
                })
            }
        }
    }

    // MARK: - HID thread

    private func onHIDThread(_ block: @escaping () -> Void) {
        guard let runLoop else { return block() }
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.defaultMode.rawValue, block)
        CFRunLoopWakeUp(runLoop)
    }

    private func setUp() {
        runLoop = CFRunLoopGetCurrent()
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        self.manager = manager
        IOHIDManagerSetDeviceMatching(manager, [kIOHIDVendorIDKey: HIDPP.vendorID, kIOHIDProductIDKey: HIDPP.productID] as CFDictionary)
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, _, _, device in
            Unmanaged<HIDHapticDevice>.fromOpaque(context!).takeUnretainedValue().attached(device)
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, device in
            Unmanaged<HIDHapticDevice>.fromOpaque(context!).takeUnretainedValue().detached(device)
        }, context)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    private func attached(_ newDevice: IOHIDDevice) {
        guard device == nil else { return }
        let result = IOHIDDeviceOpen(newDevice, IOOptionBits(kIOHIDOptionsTypeNone))
        hidLog.info("open: \(String(format: "0x%08x", result), privacy: .public), access \(IOHIDCheckAccess(kIOHIDRequestTypeListenEvent).rawValue, privacy: .public)")
        if result == kIOReturnNotPermitted {
            refused = newDevice
            setState(.permissionDenied)
            waitForPermission()
            return
        }
        guard result == kIOReturnSuccess else { return }
        refused = nil
        permissionTimer?.invalidate()
        permissionTimer = nil
        device = newDevice
        IOHIDDeviceRegisterInputReportCallback(newDevice, inputBuffer, 64, { context, _, _, _, reportID, report, length in
            var bytes = [UInt8](UnsafeBufferPointer(start: report, count: length))
            // Some transports hand the report over without its ID in front.
            if bytes.first != UInt8(truncatingIfNeeded: reportID) { bytes.insert(UInt8(truncatingIfNeeded: reportID), at: 0) }
            Unmanaged<HIDHapticDevice>.fromOpaque(context!).takeUnretainedValue().received(bytes)
        }, Unmanaged.passUnretained(self).toOpaque())
        lookupAttempt = 0
        lookUp()
    }

    private func detached(_ oldDevice: IOHIDDevice) {
        guard let device, device === oldDevice else {
            // The mouse that was refused permission went away.
            if refused === oldDevice {
                refused = nil
                permissionTimer?.invalidate()
                permissionTimer = nil
                setState(.disconnected)
            }
            return
        }
        self.device = nil
        hapticIndex = 0
        failEverything()
        setState(.disconnected)
    }

    /// macOS only lets an app with Input Monitoring permission open a mouse. The first refusal
    /// brings up the system's request; after that the mouse is tried again every few seconds, so
    /// the app carries on by itself once the user allows it.
    private func waitForPermission() {
        if !askedForPermission {
            askedForPermission = true
            DispatchQueue.global().async { _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent) }
        }
        guard permissionTimer == nil else { return }
        let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
            guard let self, let mouse = self.refused else { return }
            guard IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted else { return }
            self.attached(mouse)
        }
        permissionTimer = timer
        RunLoop.current.add(timer, forMode: .default)
    }

    /// Asks the mouse where its haptic feature is, which waveforms it has and whether haptics are on.
    private func lookUp() {
        guard let current = device else { return }
        func retry() {
            guard device === current else { return }
            lookupAttempt += 1
            guard lookupAttempt < Self.lookupRetries else { return }
            let timer = Timer(timeInterval: Self.lookupRetryDelay, repeats: false) { [weak self] _ in self?.lookUp() }
            RunLoop.current.add(timer, forMode: .default)
        }
        enqueue(Request(featureIndex: 0, function: 0, params: [HIDPP.hapticFeature.0, HIDPP.hapticFeature.1]) { [weak self] reply in
            guard let self, case .ok(let root)? = reply, let index = root.first, index != 0 else { return retry() }
            self.enqueue(Request(featureIndex: index, function: HIDPP.Function.capabilities, params: []) { reply in
                guard case .ok(let capabilities)? = reply else { return retry() }
                self.enqueue(Request(featureIndex: index, function: HIDPP.Function.configuration, params: []) { reply in
                    guard case .ok(let configuration)? = reply, self.device === current else { return retry() }
                    self.hapticIndex = index
                    self.setState(.ready(supported: HIDPP.supportedWaveforms(capabilities: capabilities),
                                         hapticsEnabled: HIDPP.hapticsEnabled(configuration: configuration)))
                })
            })
        })
    }

    private func enqueue(_ request: Request) {
        backlog.append(request)
        sendNext()
    }

    private func sendNext() {
        guard inFlight == nil, !backlog.isEmpty else { return }
        let request = backlog.removeFirst()
        guard let device else { return finish(request, nil) }
        let packet = HIDPP.request(featureIndex: request.featureIndex, function: request.function, params: request.params)
        guard IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(HIDPP.reportID), packet, packet.count) == kIOReturnSuccess else {
            return finish(request, nil)
        }
        inFlight = request
        let timer = Timer(timeInterval: Double(Self.replyTimeoutMs) / 1000, repeats: false) { [weak self] _ in
            guard let self, let late = self.inFlight else { return }
            self.inFlight = nil
            self.finish(late, nil)
        }
        timeout = timer
        RunLoop.current.add(timer, forMode: .default)
    }

    private func received(_ report: [UInt8]) {
        guard let request = inFlight else { return }
        let reply = HIDPP.parse(report, featureIndex: request.featureIndex, function: request.function)
        if reply == .unrelated { return }
        timeout?.invalidate()
        timeout = nil
        inFlight = nil
        finish(request, reply)
    }

    private func finish(_ request: Request, _ reply: HIDPP.Reply?) {
        request.completion(reply)
        sendNext()
    }

    private func failEverything() {
        timeout?.invalidate()
        timeout = nil
        let pending = (inFlight.map { [$0] } ?? []) + backlog
        inFlight = nil
        backlog = []
        pending.forEach { $0.completion(nil) }
    }

    private func setState(_ new: DeviceState) {
        let changed = lock.withLock { () -> Bool in
            guard _state != new else { return false }
            _state = new
            return true
        }
        if changed { onStateChange?(new) }
    }

    /// The feature index and the settings may have changed while the Mac slept.
    @objc private func didWake() {
        onHIDThread {
            guard self.device != nil else { return }
            self.lookupAttempt = 0
            self.lookUp()
        }
    }
}
