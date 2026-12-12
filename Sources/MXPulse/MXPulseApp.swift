import SwiftUI
import MXPulseCore
import MXPulseModel
import os

/// AppKit has a `Pattern` of its own; in this app the word means a vibration pattern.
typealias Pattern = MXPulseModel.Pattern

/// Read with: /usr/bin/log stream --predicate 'subsystem == "app.mxpulse.MXPulse"'
let appLog = Logger(subsystem: "app.mxpulse.MXPulse", category: "app")

@main
enum Main {
    /// Kept for as long as the app runs: only one copy may vibrate the mouse.
    private static var instanceLock: InstanceLock?

    static func main() {
        if !Snapshot.isOn {
            guard let lock = InstanceLock(directory: SettingsFile.defaultDirectory) else {
                fputs("MX Pulse is already running.\n", stderr)
                return
            }
            instanceLock = lock
        }
        MXPulseApp.main()
    }
}

struct MXPulseApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let model = AppModel.shared

    var body: some Scene {
        Settings {
            SettingsView().environment(model)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var termination: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if Snapshot.isOn {
            Task { await Snapshot.run() }
            return
        }
        AppModel.shared.start()
        // `kill` must end the log watcher too, so SIGTERM goes through the same door as Quit.
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { NSApp.terminate(nil) }
        source.resume()
        termination = source
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppModel.shared.shutdown()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

/// The app speaks Korean and English. Every string is written in both, where it is used.
@MainActor func tr(_ korean: String, _ english: String) -> String {
    AppModel.shared.usesKorean ? korean : english
}

enum AppStatus: Equatable {
    case ok, off, noMouse
    case problem(String)

    @MainActor var text: String {
        switch self {
        case .ok: return tr("MX Master 4 연결됨", "MX Master 4 connected")
        case .off: return tr("진동 꺼 둠", "Vibration is off")
        case .noMouse: return tr("마우스 없음", "No mouse")
        case .problem(let what): return what
        }
    }

    @MainActor static var needsPermission: String { tr("입력 모니터링 권한 필요", "Input Monitoring permission needed") }
    @MainActor static var detectionBroken: String { tr("알림 감지 안 됨", "Notifications are not being detected") }
    @MainActor static var hapticsOff: String { tr("마우스 햅틱이 꺼져 있음", "The mouse's haptics are turned off") }
}

/// Settings as the coordinator reads them, from whatever thread a notification arrives on.
private final class SettingsBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: PulseSettings
    init(_ value: PulseSettings) { self.value = value }
    func get() -> PulseSettings { lock.withLock { value } }
    func set(_ new: PulseSettings) { lock.withLock { value = new } }
}

/// Where the detection check listens while it runs.
private final class CheckFeed: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: AsyncStream<NotificationEvent>.Continuation?
    func set(_ new: AsyncStream<NotificationEvent>.Continuation?) { lock.withLock { continuation = new } }
    /// True while a check is listening.
    @discardableResult
    func yield(_ event: NotificationEvent) -> Bool {
        lock.withLock {
            continuation?.yield(event)
            return continuation != nil
        }
    }
}

/// Owns the mouse, the log watcher and the settings, and ties them together.
@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()
    static let ownAppId = "app.mxpulse.MXPulse"

    var settings: PulseSettings {
        didSet {
            guard settings != oldValue else { return }
            box.set(settings)
            scheduleSave()
            if settings.enabled != oldValue.enabled {
                if !settings.enabled { stopVibration() }
                statusChanged()
            }
            if settings.language != oldValue.language { statusChanged() }
        }
    }
    private(set) var deviceState: DeviceState = .disconnected {
        didSet {
            appLog.info("mouse: \(String(describing: self.deviceState), privacy: .public)")
            statusChanged()
        }
    }
    /// `nil` until a detection check has run on this version of macOS.
    private(set) var detectionOK: Bool? { didSet { statusChanged() } }
    private(set) var isPlaying = false
    private(set) var isChecking = false
    /// Where an unreadable settings file was moved, if that happened at launch.
    private(set) var settingsSetAside: URL?

    let coordinator: PulseCoordinator

    @ObservationIgnored private let box: SettingsBox
    @ObservationIgnored private let device = HIDHapticDevice()
    @ObservationIgnored private let source = LogStreamSource()
    @ObservationIgnored private let feed = CheckFeed()
    @ObservationIgnored private let settingsURL = SettingsFile.defaultURL
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var menuBarItem: MenuBarItem?

    /// Whether the app's words are shown in Korean. English otherwise.
    var usesKorean: Bool {
        switch settings.language {
        case .ko: return true
        case .en: return false
        case .system: return Self.systemIsKorean
        }
    }

    private static let systemIsKorean = Locale.preferredLanguages.first?.hasPrefix("ko") ?? false

    var status: AppStatus {
        if !settings.enabled { return .off }
        if deviceState == .permissionDenied { return .problem(AppStatus.needsPermission) }
        if detectionOK == false { return .problem(AppStatus.detectionBroken) }
        switch deviceState {
        case .disconnected, .permissionDenied: return .noMouse
        case .ready(_, let hapticsEnabled): return hapticsEnabled ? .ok : .problem(AppStatus.hapticsOff)
        }
    }

    /// The waveforms the connected mouse can play; empty without a mouse.
    var supportedWaveforms: Set<UInt8> {
        if case .ready(let supported, _) = deviceState { return supported }
        return []
    }

    private init() {
        // With no file yet this is a new installation: its presets are named in the system's language.
        let isNew = !FileManager.default.fileExists(atPath: settingsURL.path)
        let loaded = SettingsFile.load(from: settingsURL)
        let first = Snapshot.isOn ? Snapshot.demoSettings : isNew ? .initial(korean: Self.systemIsKorean) : loaded.settings
        settings = first
        settingsSetAside = loaded.setAside
        // For the README's pictures: every waveform available, without opening the mouse.
        if Snapshot.isOn { deviceState = .ready(supported: Set(WaveformCatalog.all.map(\.id)), hapticsEnabled: true) }
        let box = SettingsBox(first)
        self.box = box
        coordinator = PulseCoordinator(device: device, clock: SystemClock(), ownAppId: Self.ownAppId) { box.get() }
    }

    /// Called once the app has launched.
    func start() {
        menuBarItem = MenuBarItem(model: self)
        Task {
            await coordinator.setOnBusyChange { busy in
                Task { @MainActor in AppModel.shared.isPlaying = busy }
            }
        }
        device.onStateChange = { state in
            Task { @MainActor in AppModel.shared.deviceState = state }
        }
        device.start()
        deviceState = device.state

        let pulse = coordinator, feed = feed
        source.start { event in
            // A check's own test notification is neither vibrated for nor listed.
            let checking = feed.yield(event)
            let isTest = checking && event.appId.lowercased() == DetectionCheck.testAppId.lowercased()
            appLog.info("notification: \(event.appId, privacy: .public) \(String(describing: event.presentation), privacy: .public)")
            Task {
                await pulse.handle(event)
                if !isTest { await MainActor.run { AppModel.shared.noteApp(event.appId) } }
            }
        }

        // The log's wording may change with macOS, so detection is checked again on each new build.
        if UserDefaults.standard.string(forKey: Self.lastCheckedBuildKey) == Self.systemBuild {
            detectionOK = true
        } else {
            Task {
                try? await Task.sleep(nanoseconds: 2_000_000_000)   // give `log stream` time to attach
                await runDetectionCheck()
            }
        }
    }

    func runDetectionCheck() async {
        guard !isChecking else { return }
        isChecking = true
        await coordinator.setSuppressed(appId: DetectionCheck.testAppId)
        let (events, continuation) = AsyncStream<NotificationEvent>.makeStream()
        feed.set(continuation)
        let message = tr("알림이 감지되는지 확인하는 중입니다.", "Checking that notifications are detected.")
        let ok = await DetectionCheck.run(events: events, clock: SystemClock()) { DetectionCheck.postTestNotification(message: message) }
        try? await Task.sleep(nanoseconds: 500_000_000)
        feed.set(nil)
        continuation.finish()
        await coordinator.setSuppressed(appId: nil)
        appLog.info("detection check: \(ok, privacy: .public)")
        detectionOK = ok
        if ok {
            UserDefaults.standard.set(Self.systemBuild, forKey: Self.lastCheckedBuildKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.lastCheckedBuildKey)
        }
        isChecking = false
    }

    /// Back to what a new installation has: the three presets, no per-app rules.
    func resetSettings() {
        stopVibration()
        // The language stays: it was chosen in the window the reset button is in.
        var fresh = PulseSettings.initial(korean: usesKorean)
        fresh.language = settings.language
        settings = fresh
    }

    func stopVibration() {
        Task { await coordinator.stopAll() }
    }

    /// Ends the log watcher and writes the settings. The app is about to quit.
    func shutdown() {
        guard !Snapshot.isOn else { return }
        source.stop()
        saveTask?.cancel()
        try? SettingsFile.save(settings, to: settingsURL)
    }

    private func noteApp(_ appId: String) {
        guard appId.lowercased() != Self.ownAppId.lowercased() else { return }
        settings.noteApp(appId)
    }

    private func scheduleSave() {
        guard !Snapshot.isOn else { return }
        saveTask?.cancel()
        saveTask = Task { [settings, settingsURL] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            try? SettingsFile.save(settings, to: settingsURL)
        }
    }

    private func statusChanged() { menuBarItem?.refresh() }

    private static let lastCheckedBuildKey = "lastCheckedBuild"
    private static var systemBuild: String { ProcessInfo.processInfo.operatingSystemVersionString }
}
