import SwiftUI

/// 主场记：按日期分组、最新在上；底部输入栏开始输入时锁定时间
struct MainLogView: View {
    @ObservedObject var store: TimeNoteStore
    @State private var editingEntry: LogEntry?
    @FocusState private var inputFocused: Bool

    var body: some View {
        ScrollViewReader { proxy in
            List {
                if store.entries.isEmpty {
                    emptyState
                }
                ForEach(store.displayedDayGroups) { group in
                    Section {
                        ForEach(group.entries) { entry in
                            EntryRow(
                                entry: entry,
                                hasRecording: store.recordingPosition(for: entry) != nil,
                                isHighlighted: store.highlightedEntryID == entry.id
                            )
                            .id(entry.id)
                            .contentShape(Rectangle())
                            .onTapGesture { editingEntry = entry }
                            .listRowBackground(store.highlightedEntryID == entry.id ? Theme.accentSoft : Theme.surface)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    store.deleteEntry(entry.id)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                                Button {
                                    store.copyEntry(entry)
                                } label: {
                                    Label("复制", systemImage: "doc.on.doc")
                                }
                                .tint(Theme.textSecondary)
                            }
                            .swipeActions(edge: .leading) {
                                if store.recordingPosition(for: entry) != nil {
                                    Button {
                                        store.playEntry(entry)
                                    } label: {
                                        Label("回放", systemImage: "play.fill")
                                    }
                                    .tint(Theme.accent)
                                }
                            }
                            .contextMenu {
                                if store.recordingPosition(for: entry) != nil {
                                    Button {
                                        store.playEntry(entry)
                                    } label: {
                                        Label("从这里回放录音", systemImage: "play")
                                    }
                                }
                                Button {
                                    editingEntry = entry
                                } label: {
                                    Label("编辑", systemImage: "pencil")
                                }
                                Button {
                                    store.copyEntry(entry)
                                } label: {
                                    Label("复制", systemImage: "doc.on.doc")
                                }
                                Button(role: .destructive) {
                                    store.deleteEntry(entry.id)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                    } header: {
                        DayHeader(day: group.day, count: group.entries.count)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: store.submissionFeedbackToken) { _, _ in
                // 滚到刚记下的那条（补记较早的时间时，它不一定在最上面）
                guard store.consumeForcedLatestScroll() else { return }
                let submitted = store.entries.last(where: { $0.recordedAt == store.lastSubmittedAt })
                    ?? store.displayedDayGroups.first?.entries.first
                if let submitted {
                    withAnimation { proxy.scrollTo(submitted.id, anchor: .center) }
                }
            }
            .onChange(of: store.highlightedEntryID) { _, id in
                if let id {
                    withAnimation { proxy.scrollTo(id, anchor: .center) }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                if store.isRecordingCurrentProject, let session = store.recordingSession {
                    LiveRecordingStrip(store: store, live: store.live, session: session)
                }
                EntryInputBar(store: store, focused: $inputFocused)
            }
        }
        .sheet(item: $editingEntry) { entry in
            EntryEditSheet(store: store, entry: entry)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "clock.badge.checkmark")
                .font(.system(size: 34))
                .foregroundStyle(Theme.textTertiary)
            Text("在下面输入第一条场记")
                .font(.headline)
                .foregroundStyle(Theme.textPrimary)
            Text("开始输入的那一刻会锁定时间，写完再发也不会错。")
                .font(.callout)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
        .listRowBackground(Color.clear)
    }
}

struct DayHeader: View {
    let day: Date
    let count: Int

    var body: some View {
        HStack(spacing: 6) {
            if let relative = TimeFormats.relativeDayLabel(for: day) {
                Text(relative)
                    .foregroundStyle(Theme.accent)
            }
            Text(TimeFormats.dayHeaderString(from: day))
            Spacer()
            Text("\(count) 条")
                .foregroundStyle(Theme.textTertiary)
        }
        .font(.footnote.weight(.semibold))
    }
}

struct EntryRow: View {
    let entry: LogEntry
    let hasRecording: Bool
    let isHighlighted: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(TimeFormats.clockString(from: entry.recordedAt))
                    .font(.system(size: 14, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.accent)
                if hasRecording {
                    Image(systemName: "waveform")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                        .accessibilityLabel("有录音")
                }
            }
            Text(entry.noteText)
                .font(.system(size: 16))
                .foregroundStyle(Theme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
        .padding(.vertical, 3)
    }
}

// MARK: - 输入栏

struct EntryInputBar: View {
    @ObservedObject var store: TimeNoteStore
    var focused: FocusState<Bool>.Binding

    private var canSubmit: Bool {
        store.entryInputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            RecordToggleButton(store: store)

            VStack(alignment: .leading, spacing: 4) {
                timeBadge
                TextField("记一条场记…", text: $store.entryInputText, axis: .vertical)
                    .lineLimit(1...5)
                    .font(.system(size: 16))
                    .focused(focused)
                    .submitLabel(.send)
                    .onSubmit(submit)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(store.pendingEntryStartedAt != nil ? Theme.accent.opacity(0.5) : Theme.hairline)
            )

            Button(action: submit) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(canSubmit ? Theme.exportFill : Theme.textTertiary.opacity(0.5), in: Circle())
            }
            .disabled(canSubmit == false)
            .accessibilityLabel("记录")
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(.bar)
    }

    @ViewBuilder
    private var timeBadge: some View {
        if let locked = store.pendingEntryStartedAt {
            Button {
                store.resetPendingEntryTime()
                Platform.haptic()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9, weight: .bold))
                    Text(TimeFormats.clockString(from: locked))
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    Text("点按改为现在")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textTertiary)
                }
                .foregroundStyle(Theme.accent)
            }
            .buttonStyle(.plain)
        } else {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(TimeFormats.clockString(from: context.date))
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
    }

    private func submit() {
        guard canSubmit else { return }
        store.submitMainLogEntry()
        Platform.haptic()
        // 发完继续输入下一条
        focused.wrappedValue = true
    }
}

/// 输入栏左侧的录音按钮
struct RecordToggleButton: View {
    @ObservedObject var store: TimeNoteStore

    var body: some View {
        Button {
            if store.isRecording, store.isRecordingCurrentProject == false {
                store.showToast("另一个项目正在录音，请先在那个项目里停止", style: .info)
                return
            }
            store.toggleRecording()
        } label: {
            ZStack {
                Circle()
                    .fill(store.isRecordingCurrentProject ? Theme.recordingFill : Theme.surface)
                    .overlay(Circle().strokeBorder(store.isRecordingCurrentProject ? Color.clear : Theme.hairline))
                if store.isStartingRecording || store.isFinishingRecording {
                    ProgressView()
                        .controlSize(.small)
                } else if store.isRecordingCurrentProject {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(.white)
                        .frame(width: 13, height: 13)
                } else {
                    Image(systemName: "mic.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(store.isRecording ? Theme.textTertiary : Theme.recording)
                }
            }
            .frame(width: 40, height: 40)
        }
        .disabled(store.isStartingRecording || store.isFinishingRecording)
        .accessibilityLabel(store.isRecordingCurrentProject ? "停止录音" : "开始录音")
    }
}

/// 录音时输入栏上方的状态条：时长、电平、最新一句文字
struct LiveRecordingStrip: View {
    @ObservedObject var store: TimeNoteStore
    @ObservedObject var live: LiveAudioState
    let session: RecordingSession

    var body: some View {
        Button {
            store.selectRecording(id: session.recordingID)
            store.isRecordingPanelPresented = true
        } label: {
            HStack(spacing: 10) {
                Circle()
                    .fill(Theme.recording)
                    .frame(width: 8, height: 8)
                    .symbolEffect(.pulse)
                ElapsedText(since: session.startedAt)
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.recording)
                LevelMeter(level: live.level)
                    .frame(width: 36, height: 14)
                Text(latestText)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.up")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Theme.recording.opacity(0.08))
        }
        .buttonStyle(.plain)
    }

    private var latestText: String {
        if live.volatileText.isEmpty == false { return live.volatileText }
        if let last = session.segments.last { return last.text }
        switch session.transcriptState {
        case .preparing: return "正在准备转写…"
        case .downloading(let progress): return "正在下载语音模型 \(Int(progress * 100))%"
        case .live: return "正在聆听…"
        case .unavailable(let reason): return reason
        }
    }
}

/// 简单的电平柱
struct LevelMeter: View {
    let level: Float

    var body: some View {
        GeometryReader { geometry in
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<5, id: \.self) { index in
                    let threshold = Float(index) / 5
                    RoundedRectangle(cornerRadius: 1)
                        .fill(level > threshold ? Theme.recording : Theme.hairline)
                        .frame(height: geometry.size.height * CGFloat(0.4 + 0.15 * Double(index)))
                }
            }
            .frame(maxHeight: .infinity, alignment: .center)
        }
        .animation(.linear(duration: 0.1), value: level)
    }
}

// MARK: - 编辑场记

struct EntryEditSheet: View {
    @ObservedObject var store: TimeNoteStore
    let entry: LogEntry
    @Environment(\.dismiss) private var dismiss
    @State private var timeText: String
    @State private var noteText: String
    @State private var validationMessage: String?

    init(store: TimeNoteStore, entry: LogEntry) {
        self.store = store
        self.entry = entry
        _timeText = State(initialValue: TimeFormats.clockString(from: entry.recordedAt))
        _noteText = State(initialValue: entry.noteText)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("时间") {
                    TextField("HH:mm:ss", text: $timeText)
                        .font(.system(.body, design: .monospaced))
                        .keyboardType(.numbersAndPunctuation)
                    if let validationMessage {
                        Text(validationMessage)
                            .font(.footnote)
                            .foregroundStyle(Theme.danger)
                    }
                }
                Section("内容") {
                    TextField("内容", text: $noteText, axis: .vertical)
                        .lineLimit(3...12)
                }
                if store.recordingPosition(for: entry) != nil {
                    Section {
                        Button {
                            dismiss()
                            store.playEntry(entry)
                        } label: {
                            Label("从这里回放录音", systemImage: "play.circle")
                        }
                    }
                }
                Section {
                    Button(role: .destructive) {
                        dismiss()
                        store.deleteEntry(entry.id)
                    } label: {
                        Label("删除这条场记", systemImage: "trash")
                    }
                }
            }
            .navigationTitle("编辑场记")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        guard TimeFormats.parseClock(timeText, relativeTo: entry.recordedAt) != nil else {
                            validationMessage = "时间格式应为 时:分:秒，例如 14:05:30"
                            return
                        }
                        guard noteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
                            validationMessage = "内容不能为空"
                            return
                        }
                        store.updateEntry(entry.id, timeText: timeText, noteText: noteText)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
