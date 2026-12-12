import AppKit
import MXPulseCore
import SwiftUI

/// The menu bar icon and its menu.
@MainActor
final class MenuBarItem: NSObject, NSMenuDelegate {
    private let model: AppModel
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let actions = SceneActions()

    init(model: AppModel) {
        self.model = model
        super.init()
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        if let button = item.button {
            // Invisible: only there to pick up SwiftUI's way of opening the settings window.
            let capture = NSHostingView(rootView: SceneActionCapture(actions: actions))
            capture.frame = .zero
            button.addSubview(capture)
        }
        refresh()
    }

    /// Shows the current status in the icon.
    func refresh() {
        let symbol: String
        switch model.status {
        case .ok: symbol = "waveform"
        case .off, .noMouse: symbol = "waveform.slash"
        case .problem: symbol = "exclamationmark.triangle"
        }
        item.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "MX Pulse: \(model.status.text)")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let status = model.status
        // The permission line is the only status that leads somewhere.
        let needsPermission = status == .problem(AppStatus.needsPermission)
        let statusLine = add(to: menu, needsPermission ? tr("\(status.text) — 눌러서 설정 열기", "\(status.text) — click to open Settings") : status.text,
                             needsPermission ? #selector(openPrivacySettings) : nil)
        statusLine.isEnabled = needsPermission
        if status == .problem(AppStatus.detectionBroken) {
            add(to: menu, tr("스크립트 편집기의 알림이 꺼져 있어도 이렇게 나옵니다", "This also shows when Script Editor's notifications are turned off"), nil).isEnabled = false
        }
        menu.addItem(.separator())
        add(to: menu, tr("진동 켜기", "Vibration on"), #selector(toggleEnabled)).state = model.settings.enabled ? .on : .off
        if model.isPlaying { add(to: menu, tr("진동 멈추기", "Stop vibration"), #selector(stopVibration)) }
        add(to: menu, model.isChecking ? tr("알림 감지 점검 중…", "Checking notification detection…") : tr("알림 감지 점검", "Check notification detection"), #selector(runCheck)).isEnabled = !model.isChecking
        add(to: menu, tr("설정…", "Settings…"), #selector(showSettings), key: ",")
        menu.addItem(.separator())
        add(to: menu, tr("MX Pulse 종료", "Quit MX Pulse"), #selector(quit), key: "q")
    }

    @discardableResult
    private func add(to menu: NSMenu, _ title: String, _ action: Selector?, key: String = "") -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: key)
        entry.target = self
        menu.addItem(entry)
        return entry
    }

    @objc private func toggleEnabled() { model.settings.enabled.toggle() }
    @objc private func stopVibration() { model.stopVibration() }
    @objc private func runCheck() { Task { await model.runDetectionCheck() } }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc func showSettings() {
        actions.openSettings()
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// SwiftUI's action for opening the settings window, for use from AppKit code.
@MainActor
final class SceneActions {
    var openSettings: () -> Void = {}
}

private struct SceneActionCapture: View {
    let actions: SceneActions
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Color.clear.onAppear { actions.openSettings = { openSettings() } }
    }
}
