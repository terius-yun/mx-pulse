import SwiftUI
import MXPulseCore

/// Draws the pictures the README shows. Run the app with `MXPULSE_SNAPSHOT=<folder>` set, as
/// `scripts/make-screenshots.sh` does: it shows made-up settings, touches neither the mouse nor
/// the settings file, writes the pictures and quits.
@MainActor
enum Snapshot {
    nonisolated static let directory = ProcessInfo.processInfo.environment["MXPULSE_SNAPSHOT"]
    nonisolated static var isOn: Bool { directory != nil }

    nonisolated static var demoSettings: PulseSettings { demo(korean: false) }

    nonisolated static func demo(korean: Bool) -> PulseSettings {
        var settings = PulseSettings.initial(korean: korean)
        settings.language = korean ? .ko : .en
        var demo = Pattern(id: "demo", name: korean ? "메시지" : "Messages",
                           steps: [.init(waveform: 5, waitMs: 0), .init(waveform: 2, waitMs: 0),
                                   .init(waveform: 2, waitMs: 0), .init(waveform: 14, waitMs: 0)])
        demo.fillMissingWaits()
        settings.patterns.append(demo)
        settings.defaultPatternId = "demo"
        settings.apps = [AppRule(appId: "com.apple.MobileSMS", mode: .pattern, patternId: "demo"),
                         AppRule(appId: "com.apple.mail", mode: .default, patternId: nil),
                         AppRule(appId: "com.apple.iCal", mode: .pattern, patternId: "preset.3"),
                         AppRule(appId: "com.apple.Music", mode: .off, patternId: nil)]
        return settings
    }

    static func run() async {
        guard let directory else { return }
        let folder = URL(fileURLWithPath: directory, isDirectory: true)
        for (language, suffix) in [(AppLanguage.en, ""), (.ko, ".ko")] {
            AppModel.shared.settings = demo(korean: language == .ko)
            await write(PatternEditorView(), size: CGSize(width: 860, height: 560), to: folder.appendingPathComponent("editor\(suffix).png"))
            await write(AppRulesView(), size: CGSize(width: 860, height: 300), to: folder.appendingPathComponent("apps\(suffix).png"))
        }
        NSApp.terminate(nil)
    }

    private static func write(_ view: some View, size: CGSize, to url: URL) async {
        let content = view.frame(width: size.width, height: size.height)
            .background(Color(nsColor: .windowBackgroundColor))
            .environment(AppModel.shared)
        let host = NSHostingView(rootView: content)
        host.frame = CGRect(origin: .zero, size: size)
        // In a window, and that window shown, so controls are drawn the way they look in use.
        let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        window.orderFront(nil)
        try? await Task.sleep(nanoseconds: 700_000_000)
        host.layoutSubtreeIfNeeded()
        if let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
        }
        window.orderOut(nil)
    }
}

extension View {
    /// The sidebar look, except in a README picture: the sidebar's own highlight does not survive
    /// being drawn into one.
    @ViewBuilder func sidebarListStyle() -> some View {
        if Snapshot.isOn { listStyle(.inset) } else { listStyle(.sidebar) }
    }
}
