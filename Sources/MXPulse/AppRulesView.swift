import SwiftUI
import UniformTypeIdentifiers
import MXPulseCore

/// Which pattern each app's notifications play.
struct AppRulesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.settings.apps.isEmpty {
                ContentUnavailableView("아직 앱이 없습니다", systemImage: "app.dashed",
                                       description: Text("알림을 보낸 앱이 여기에 자동으로 나타납니다. 직접 추가할 수도 있습니다."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(sortedApps) { rule in
                        AppRuleRow(rule: rule)
                    }
                }
            }
            HStack {
                Button("+ 앱 추가", action: addApp)
                Spacer()
                Text("목록에 없는 앱은 기본 패턴으로 울립니다.").font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(16)
    }

    private var sortedApps: [AppRule] {
        model.settings.apps.sorted {
            AppInfo.lookup($0.appId).name.localizedStandardCompare(AppInfo.lookup($1.appId).name) == .orderedAscending
        }
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.prompt = "추가"
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if let id = Bundle(url: url)?.bundleIdentifier { model.settings.noteApp(id) }
        }
    }
}

private struct AppRuleRow: View {
    @Environment(AppModel.self) private var model
    let rule: AppRule

    var body: some View {
        let info = AppInfo.lookup(rule.appId)
        HStack(spacing: 10) {
            Image(nsImage: info.icon).resizable().frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(info.name)
                if info.name != rule.appId {
                    Text(rule.appId).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Picker("", selection: choice) {
                Text("기본 패턴").tag("default")
                Text("진동 끔").tag("off")
                Divider()
                ForEach(model.settings.patterns) { Text(patternTitle($0)).tag("pattern:\($0.id)") }
            }
            .labelsHidden()
            .frame(width: 220)
            Button { remove() } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
                .help("목록에서 빼기 (기본 패턴으로 울립니다)")
        }
        .padding(.vertical, 2)
    }

    /// The row's menu holds "default", "off" or "pattern:<id>".
    private var choice: Binding<String> {
        Binding(
            get: {
                switch rule.mode {
                case .default: return "default"
                case .off: return "off"
                case .pattern: return "pattern:\(rule.patternId ?? "")"
                }
            },
            set: { value in
                guard let index = model.settings.apps.firstIndex(where: { $0.id == rule.id }) else { return }
                if value.hasPrefix("pattern:") {
                    model.settings.apps[index].mode = .pattern
                    model.settings.apps[index].patternId = String(value.dropFirst("pattern:".count))
                } else {
                    model.settings.apps[index].mode = value == "off" ? .off : .default
                    model.settings.apps[index].patternId = nil
                }
            })
    }

    private func remove() { model.settings.apps.removeAll { $0.id == rule.id } }
}

/// An app's name and icon, found from its identifier. An app that is not installed shows its identifier.
struct AppInfo {
    let name: String
    let icon: NSImage

    @MainActor private static var cache: [String: AppInfo] = [:]

    @MainActor static func lookup(_ appId: String) -> AppInfo {
        let key = appId.lowercased()
        if let known = cache[key] { return known }
        let info: AppInfo
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: appId) {
            let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
            info = AppInfo(name: name, icon: NSWorkspace.shared.icon(forFile: url.path))
        } else {
            info = AppInfo(name: appId, icon: NSWorkspace.shared.icon(for: .application))
        }
        cache[key] = info
        return info
    }
}
