import SwiftUI
import ServiceManagement
import MXPulseCore

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralTab().tabItem { Label("일반", systemImage: "gearshape") }
            PatternEditorView().tabItem { Label("진동 패턴", systemImage: "waveform") }
            AppRulesView().tabItem { Label("앱별 설정", systemImage: "app.badge") }
        }
        .frame(width: 860, height: 600)
    }
}

/// A menu of every pattern.
struct PatternPicker: View {
    let title: String
    @Binding var selection: String
    let settings: PulseSettings

    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(settings.patterns) { Text(patternTitle($0)).tag($0.id) }
        }
    }
}

/// A pattern's name as lists show it. The name may be empty while it is being retyped.
func patternTitle(_ pattern: Pattern) -> String { pattern.name.isEmpty ? "(이름 없음)" : pattern.name }

private struct GeneralTab: View {
    @Environment(AppModel.self) private var model
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var askingToReset = false

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                Toggle("로그인할 때 열기", isOn: $opensAtLogin)
                    .onChange(of: opensAtLogin) { _, wanted in setOpensAtLogin(wanted) }
                if let loginError { Text(loginError).font(.callout).foregroundStyle(.red) }
            }
            Section {
                Toggle("집중 모드로 막힌 알림도 울리기", isOn: $model.settings.vibrateWhenSuppressed)
                LabeledContent("같은 앱 진동 최소 간격") {
                    HStack(spacing: 6) {
                        TextField("", value: cooldownSeconds, format: .number)
                            .frame(width: 60)
                            .multilineTextAlignment(.trailing)
                            .labelsHidden()
                        Text("초")
                    }
                }
                Text("한 앱에서 알림이 계속 와도 이 간격에 한 번만 울립니다.")
                    .font(.callout).foregroundStyle(.secondary)
                PatternPicker(title: "기본 패턴", selection: $model.settings.defaultPatternId, settings: model.settings)
            }
            if let aside = model.settingsSetAside {
                Section {
                    Text("설정 파일을 읽을 수 없어 기본값으로 시작했습니다. 원래 파일은 \(aside.lastPathComponent)(으)로 옮겨 두었습니다.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            Section {
                LabeledContent("설정 초기화") {
                    Button("처음 상태로 되돌리기…", role: .destructive) { askingToReset = true }
                }
                Text("패턴, 앱별 설정, 위의 값들을 모두 설치 직후 상태로 되돌립니다.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("설정을 처음 상태로 되돌릴까요?", isPresented: $askingToReset) {
            Button("되돌리기", role: .destructive) { model.resetSettings() }
            Button("취소", role: .cancel) {}
        } message: {
            Text("직접 만든 패턴과 앱별 설정이 지워집니다. 되돌릴 수 없습니다.")
        }
    }

    /// Whole seconds between 0 and an hour.
    private var cooldownSeconds: Binding<Int> {
        Binding(get: { model.settings.sameAppCooldownMs / 1000 },
                set: { model.settings.sameAppCooldownMs = min(max($0, 0), 3600) * 1000 })
    }

    private func setOpensAtLogin(_ wanted: Bool) {
        guard wanted != (SMAppService.mainApp.status == .enabled) else { return }
        do {
            if wanted { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "로그인 항목을 바꾸지 못했습니다: \(error.localizedDescription)"
            opensAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}
