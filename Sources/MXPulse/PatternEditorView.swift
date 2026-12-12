import SwiftUI
import MXPulseCore

/// What the editor remembers while it is open. A class, so playback callbacks can update it.
@MainActor
@Observable
final class EditorState {
    var selectedId = ""
    var pickedWaveform: UInt8?
    var isPreviewing = false
    var playingStep: Int?
    var ignoredSteps: Set<Int> = []
    var hint = ""
    /// The row whose wait is being typed, and what has been typed so far.
    var editingWait: Int?
    var waitDraft = ""

    func clearPlayback() {
        playingStep = nil
        ignoredSteps = []
        hint = ""
    }
}

/// Where patterns are put together: feel each waveform, then line them up with waits between.
struct PatternEditorView: View {
    @Environment(AppModel.self) private var model
    @State private var state = EditorState()
    @FocusState private var waitFieldFocused: Bool

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 210)
            Divider()
            VStack(spacing: 12) {
                palette
                stepsPane
            }
            .padding(14)
        }
        .onAppear { if model.settings.pattern(id: state.selectedId) == nil { state.selectedId = model.settings.defaultPattern.id } }
        .onDisappear { model.stopVibration() }
    }

    private var selected: Pattern { model.settings.pattern(id: state.selectedId) ?? model.settings.defaultPattern }
    private var mouseReady: Bool { !model.supportedWaveforms.isEmpty }

    // MARK: Pattern list

    private var sidebar: some View {
        VStack(spacing: 8) {
            List(selection: Binding(get: { state.selectedId as String? }, set: { select($0) })) {
                ForEach(model.settings.patterns) { pattern in
                    Text(patternTitle(pattern)).tag(pattern.id as String?)
                }
            }
            .listStyle(.sidebar)
            VStack(spacing: 6) {
                Button(action: newPattern) { Text(tr("+ 새 패턴", "+ New pattern")).frame(maxWidth: .infinity) }
                HStack(spacing: 6) {
                    Button(action: duplicate) { Text(tr("복제", "Duplicate")).frame(maxWidth: .infinity) }
                    Button(action: delete) { Text(tr("삭제", "Delete")).frame(maxWidth: .infinity) }
                        .disabled(selected.id == model.settings.defaultPatternId)
                        .help(selected.id == model.settings.defaultPatternId ? tr("기본 패턴으로 쓰는 패턴은 지울 수 없습니다", "The pattern in use as the default cannot be deleted") : "")
                }
            }
            .padding([.horizontal, .bottom], 10)
        }
    }

    // MARK: Waveforms to feel

    private var palette: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(tr("파형", "Waveforms")).font(.headline)
                    Text(mouseReady ? tr("누르면 바로 마우스가 울립니다. 하나씩 눌러 느껴 보세요.", "Click one and the mouse plays it at once. Try each to feel what it is.")
                                    : tr("마우스가 연결되지 않아 울려 볼 수 없습니다.", "The mouse is not connected, so nothing can be played."))
                        .foregroundStyle(mouseReady ? Color.secondary : Color.orange)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 6)], spacing: 6) {
                    ForEach(WaveformCatalog.all) { waveform in
                        Button { feel(waveform.id) } label: {
                            HStack(spacing: 7) {
                                WaveformIcon(waveform.id).foregroundStyle(.tint)
                                Text(waveform.displayName).lineLimit(2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 3)
                            .frame(minHeight: 34)
                        }
                        .buttonStyle(.bordered)
                        .tint(state.pickedWaveform == waveform.id ? Color.accentColor : nil)
                        .disabled(!model.supportedWaveforms.contains(waveform.id))
                    }
                }
                HStack(spacing: 10) {
                    if let id = state.pickedWaveform, let info = WaveformCatalog.info(id) {
                        WaveformIcon(id, width: 34).foregroundStyle(.tint)
                        Text(tr("방금 누른 파형: ", "Last played: ")).foregroundStyle(.secondary) + Text(info.displayName).bold()
                            + Text(info.approxDurationMs.map { $0 <= 30 ? tr(" · 30ms 이하", " · 30 ms or less") : tr(" · 약 \($0)ms", " · about \($0) ms") } ?? tr(" · 길이 모름", " · length unknown")).foregroundStyle(.secondary)
                        Spacer()
                        Button(tr("다시 울리기", "Play again")) { feel(id) }.disabled(!mouseReady)
                        Button(tr("+ 패턴에 추가", "+ Add to pattern")) { addStep(id) }.buttonStyle(.borderedProminent)
                    } else {
                        Text(tr("아직 누른 파형이 없습니다.", "No waveform played yet.")).foregroundStyle(.secondary)
                        Spacer()
                    }
                }
                .frame(minHeight: 28)
            }
            .padding(6)
        }
    }

    // MARK: Steps

    private var stepsPane: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    TextField(tr("패턴 이름", "Pattern name"), text: Binding(get: { selected.name }, set: { name in editSelected { $0.name = name } }))
                        .font(.headline)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 260)
                        .help(tr("이름은 언제든 바꿀 수 있습니다", "The name can be changed at any time"))
                    Spacer()
                    Text(lengthText).foregroundStyle(.secondary)
                }
                if selected.steps.isEmpty {
                    Text(tr("아직 비어 있습니다. 위에서 파형을 눌러 느껴 보고 \"패턴에 추가\"를 누르세요.", "Nothing here yet. Click a waveform above to feel it, then click \"Add to pattern\"."))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(Array(selected.steps.enumerated()), id: \.offset) { index, step in
                            stepRow(index, step)
                        }
                        .onMove { from, to in editSelected { $0.steps.move(fromOffsets: from, toOffset: to) } }
                    }
                    .listStyle(.plain)
                }
                HStack {
                    Spacer()
                    Button { playAll() } label: { Label(tr("전체 울려 보기", "Play all"), systemImage: "play.fill") }
                        .buttonStyle(.borderedProminent)
                        .disabled(!mouseReady || selected.steps.isEmpty || state.isPreviewing)
                    Button { stop() } label: { Label(tr("멈추기", "Stop"), systemImage: "stop.fill") }
                        .disabled(!state.isPreviewing)
                }
                if !state.hint.isEmpty {
                    Text(state.hint).font(.callout).foregroundStyle(.orange)
                }
            }
            .padding(6)
        }
    }

    private func stepRow(_ index: Int, _ step: PatternStep) -> some View {
        let ignored = state.ignoredSteps.contains(index)
        return HStack(spacing: 8) {
            Text("\(index + 1)").monospacedDigit().foregroundStyle(.secondary).frame(width: 22, alignment: .trailing)
            WaveformIcon(step.waveform, width: 34).foregroundStyle(.tint)
            Picker("", selection: Binding(get: { step.waveform }, set: { new in commitTyping(); editSelected { $0.setWaveform(new, at: index) } })) {
                ForEach(WaveformCatalog.all) { Text($0.displayName).tag($0.id) }
            }
            .labelsHidden().frame(width: 200)
            Button { commitTyping(); feel(step.waveform, select: false) } label: { Image(systemName: "play.fill") }
                .help(tr("이 파형만 울려 보기", "Play just this waveform")).disabled(!mouseReady)
            if index < selected.steps.count - 1 {
                Text(tr("다음까지", "then wait")).foregroundStyle(.secondary)
                if state.editingWait == index {
                    TextField("", text: Binding(get: { state.waitDraft }, set: { state.waitDraft = $0 }))
                        .frame(width: 64).multilineTextAlignment(.trailing).labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .focused($waitFieldFocused)
                        .onAppear { waitFieldFocused = true }
                        .onSubmit { confirmWait(index) }
                        .onExitCommand { state.editingWait = nil }
                    Text("ms").foregroundStyle(.secondary)
                    Button { confirmWait(index) } label: { Image(systemName: "checkmark") }
                        .help(tr("확정 (Return). 비우거나 0을 넣으면 기본값으로 돌아갑니다. Esc로 취소.", "Confirm (Return). Empty or 0 goes back to the default. Esc cancels."))
                } else {
                    Text("\(step.waitMs) ms").monospacedDigit()
                    Button { state.waitDraft = String(step.waitMs); state.editingWait = index } label: {
                        Image(systemName: "pencil").font(.caption)
                    }
                    .help(tr("다음 파형까지의 시간 고치기", "Change the time until the next waveform"))
                }
            }
            if ignored { Text(tr("무시됨: 앞 파형이 아직 울리는 중", "Ignored: the one before was still playing")).font(.callout).foregroundStyle(.orange).lineLimit(1) }
            Spacer(minLength: 0)
            Button { commitTyping(); editSelected { if index > 0, index < $0.steps.count { $0.steps.swapAt(index, index - 1) } } } label: { Image(systemName: "arrow.up") }
                .disabled(index == 0).help(tr("위로", "Move up"))
            Button { commitTyping(); editSelected { if index + 1 < $0.steps.count { $0.steps.swapAt(index, index + 1) } } } label: { Image(systemName: "arrow.down") }
                .disabled(index == selected.steps.count - 1).help(tr("아래로", "Move down"))
            Button { commitTyping(); editSelected { if index < $0.steps.count { $0.steps.remove(at: index) } } } label: { Image(systemName: "xmark") }.help(tr("빼기", "Remove"))
        }
        .buttonStyle(.borderless)
        .padding(.vertical, 2)
        .listRowBackground(rowColor(index, ignored: ignored))
    }

    private func rowColor(_ index: Int, ignored: Bool) -> Color {
        if ignored { return Color.orange.opacity(0.15) }
        if state.playingStep == index { return Color.accentColor.opacity(0.18) }
        return .clear
    }

    private var lengthText: String {
        let pattern = selected
        guard !pattern.steps.isEmpty else { return tr("비어 있음", "Empty") }
        let more = pattern.lastWaveformLengthIsKnown ? "" : tr(" 이상", " or more")
        return tr("전체 길이 약 \(seconds(pattern.totalMs))초\(more) · 파형 \(pattern.steps.count)개", "About \(seconds(pattern.totalMs)) s\(more) in all · \(pattern.steps.count) waveforms")
    }

    private func seconds(_ ms: Int) -> String { String(format: "%.1f", Double(ms) / 1000) }

    // MARK: Actions

    private func select(_ id: String?) {
        guard let id, id != state.selectedId else { return }
        stop()
        state.editingWait = nil
        state.selectedId = id
        state.clearPlayback()
    }

    private func feel(_ id: UInt8, select: Bool = true) {
        if select { state.pickedWaveform = id }
        state.isPreviewing = false
        state.playingStep = nil
        Task { _ = await model.coordinator.previewWaveform(id) }
    }

    private func addStep(_ id: UInt8) {
        commitTyping()
        editSelected { $0.steps.append(PatternStep(waveform: id, waitMs: 0)) }
    }

    private func playAll() {
        commitTyping()
        let pattern = selected, state = state
        state.clearPlayback()
        state.isPreviewing = true
        Task {
            let report = await model.coordinator.preview(pattern) { index, outcome in
                Task { @MainActor in
                    guard state.isPreviewing else { return }
                    state.playingStep = index
                    if outcome == .ignored { state.ignoredSteps.insert(index) }
                }
            }
            // A newer preview may have taken over while this one was being stopped.
            guard state.selectedId == pattern.id else { return }
            state.isPreviewing = false
            state.playingStep = nil
            state.ignoredSteps = Set(report.ignoredSteps)
            if !report.ignoredSteps.isEmpty {
                let numbers = report.ignoredSteps.map { String($0 + 1) }.joined(separator: ", ")
                state.hint = tr("\(numbers)번째 파형이 울리지 않았습니다. 앞 파형이 아직 울리는 중이었습니다. 앞 파형의 \"다음까지\"를 늘려 주세요.", "Waveform \(numbers) did not play: the one before it was still playing. Give that one a longer \"then wait\".")
            } else if !report.unsupportedSteps.isEmpty {
                state.hint = tr("이 마우스가 지원하지 않는 파형이 있어 건너뛰었습니다.", "Some waveforms were skipped because this mouse does not have them.")
            }
        }
    }

    private func stop() {
        guard state.isPreviewing else { return }
        state.isPreviewing = false
        state.playingStep = nil
        model.stopVibration()
    }

    private func newPattern() {
        let pattern = Pattern(id: UUID().uuidString, name: model.settings.newPatternName(korean: model.usesKorean), steps: [])
        model.settings.patterns.append(pattern)
        select(pattern.id)
    }

    private func duplicate() {
        let source = selected
        let copy = Pattern(id: UUID().uuidString, name: tr("\(source.name) 복사본", "\(source.name) copy"), steps: source.steps)
        model.settings.patterns.append(copy)
        select(copy.id)
    }

    private func delete() {
        let id = selected.id
        stop()
        if model.settings.removePattern(id: id) {
            state.selectedId = model.settings.defaultPattern.id
            state.clearPlayback()
        }
    }

    private func editSelected(_ change: (inout Pattern) -> Void) { edit(state.selectedId, change) }

    /// Changes one step, if it is still there: a row's field can report in after its step was removed.
    private func editStep(_ index: Int, _ change: (inout PatternStep) -> Void) {
        editSelected { pattern in
            guard pattern.steps.indices.contains(index) else { return }
            change(&pattern.steps[index])
        }
    }

    /// A number being typed only counts once its field is left. Buttons do not take the field's
    /// place, so anything that plays or rearranges steps ends the typing first.
    private func commitTyping() {
        // A wait being typed belongs to a row number, which is about to change meaning.
        state.editingWait = nil
        NSApp.keyWindow?.makeFirstResponder(nil)
    }

    private func confirmWait(_ index: Int) {
        let typed = Int(state.waitDraft.trimmingCharacters(in: .whitespaces)) ?? 0
        state.editingWait = nil
        // Nothing or zero becomes the default again, in `edit`.
        editStep(index) { $0.waitMs = min(max(typed, 0), PatternStep.maxWaitMs) }
    }

    /// Changes one pattern.
    private func edit(_ id: String, _ change: (inout Pattern) -> Void) {
        guard let index = model.settings.patterns.firstIndex(where: { $0.id == id }) else { return }
        change(&model.settings.patterns[index])
        // A waveform that now has another after it gets the default wait.
        model.settings.patterns[index].fillMissingWaits()
        if id == state.selectedId { state.ignoredSteps = []; state.hint = "" }
    }
}
