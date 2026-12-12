import SwiftUI
import ServiceManagement
import MXPulseCore

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralTab().tabItem { Label(tr("일반", "General"), systemImage: "gearshape") }
            PatternEditorView().tabItem { Label(tr("진동 패턴", "Patterns"), systemImage: "waveform") }
            AppRulesView().tabItem { Label(tr("앱별 설정", "Apps"), systemImage: "app.badge") }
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
@MainActor func patternTitle(_ pattern: Pattern) -> String { pattern.name.isEmpty ? tr("(이름 없음)", "(no name)") : pattern.name }

private struct GeneralTab: View {
    @Environment(AppModel.self) private var model
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var askingToReset = false

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                // Named in both languages, so it can be found whichever one is showing.
                Picker("언어 / Language", selection: $model.settings.language) {
                    Text(tr("시스템 설정 따름", "Same as the system")).tag(AppLanguage.system)
                    Text("한국어").tag(AppLanguage.ko)
                    Text("English").tag(AppLanguage.en)
                }
                Toggle(tr("로그인할 때 열기", "Open at login"), isOn: $opensAtLogin)
                    .onChange(of: opensAtLogin) { _, wanted in setOpensAtLogin(wanted) }
                if let loginError { Text(loginError).font(.callout).foregroundStyle(.red) }
            }
            Section {
                Toggle(tr("집중 모드로 막힌 알림도 울리기", "Also vibrate for notifications a Focus is hiding"), isOn: $model.settings.vibrateWhenSuppressed)
                LabeledContent(tr("같은 앱 진동 최소 간격", "Shortest time between vibrations for one app")) {
                    HStack(spacing: 6) {
                        TextField("", value: cooldownSeconds, format: .number)
                            .frame(width: 60)
                            .multilineTextAlignment(.trailing)
                            .labelsHidden()
                        Text(tr("초", "seconds"))
                    }
                }
                Text(tr("한 앱에서 알림이 계속 와도 이 간격에 한 번만 울립니다.", "However many notifications one app sends, it vibrates once in this time."))
                    .font(.callout).foregroundStyle(.secondary)
                PatternPicker(title: tr("기본 패턴", "Default pattern"), selection: $model.settings.defaultPatternId, settings: model.settings)
            }
            if let aside = model.settingsSetAside {
                Section {
                    Text(tr("설정 파일을 읽을 수 없어 기본값으로 시작했습니다. 원래 파일은 \(aside.lastPathComponent)(으)로 옮겨 두었습니다.", "The settings file could not be read, so the app started from the defaults. The old file was moved to \(aside.lastPathComponent)."))
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            Section {
                LabeledContent(tr("설정 초기화", "Reset settings")) {
                    Button(tr("처음 상태로 되돌리기…", "Restore the original settings…"), role: .destructive) { askingToReset = true }
                }
                Text(tr("패턴, 앱별 설정, 위의 값들을 모두 설치 직후 상태로 되돌립니다.", "Puts the patterns, the per-app settings and the values above back to how a new installation has them."))
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(tr("설정을 처음 상태로 되돌릴까요?", "Restore the original settings?"), isPresented: $askingToReset) {
            Button(tr("되돌리기", "Restore"), role: .destructive) { model.resetSettings() }
            Button(tr("취소", "Cancel"), role: .cancel) {}
        } message: {
            Text(tr("직접 만든 패턴과 앱별 설정이 지워집니다. 되돌릴 수 없습니다.", "The patterns you made and your per-app settings will be deleted. This cannot be undone."))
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
            loginError = tr("로그인 항목을 바꾸지 못했습니다: \(error.localizedDescription)", "The login item could not be changed: \(error.localizedDescription)")
            opensAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}
