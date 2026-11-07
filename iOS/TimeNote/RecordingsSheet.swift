import SwiftUI

/// 录音与文字：选择录音、回放、查看逐句文字，把某一句插入场记
struct RecordingsSheet: View {
    @ObservedObject var store: TimeNoteStore
    @Environment(\.dismiss) private var dismiss
    @State private var renaming: Recording?
    @State private var renameText = ""
    @State private var deleting: Recording?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if store.recordings.isEmpty {
                    emptyState
                } else {
                    recordingPicker
                    Divider().overlay(Theme.hairline)
                    if let recording = store.selectedRecording {
                        RecordingDetail(store: store, live: store.live, recording: recording)
                    } else {
                        Spacer()
                    }
                }
            }
            .background(Theme.canvas)
            .navigationTitle("录音与文字")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Picker("转写语言", selection: $store.transcriptLocaleIdentifier) {
                            ForEach(TranscriptLanguage.all) { language in
                                Text(language.name).tag(language.id)
                            }
                        }
                        if let recording = store.selectedRecording {
                            Divider()
                            Button {
                                store.copyTranscript(of: recording)
                            } label: {
                                Label("复制全部文字", systemImage: "doc.on.doc")
                            }
                            if recording.status != .recording {
                                Button {
                                    store.transcribeRecording(recording)
                                } label: {
                                    Label("重新转写", systemImage: "text.badge.checkmark")
                                }
                                .disabled(store.isTranscribing(recording))
                            }
                            Button {
                                renameText = recording.title
                                renaming = recording
                            } label: {
                                Label("重命名", systemImage: "pencil")
                            }
                            if recording.status != .recording {
                                Button(role: .destructive) {
                                    deleting = recording
                                } label: {
                                    Label("删除录音", systemImage: "trash")
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .onAppear { store.refreshRecordings() }
            .alert("重命名录音", isPresented: Binding(
                get: { renaming != nil },
                set: { if $0 == false { renaming = nil } }
            )) {
                TextField("名称", text: $renameText)
                Button("取消", role: .cancel) { renaming = nil }
                Button("保存") {
                    if let recording = renaming {
                        store.renameRecording(id: recording.id, title: renameText)
                    }
                    renaming = nil
                }
            }
            .confirmationDialog(
                "删除录音「\(deleting?.title ?? "")」？",
                isPresented: Binding(
                    get: { deleting != nil },
                    set: { if $0 == false { deleting = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("删除录音和文字", role: .destructive) {
                    if let recording = deleting {
                        store.deleteRecording(id: recording.id)
                    }
                    deleting = nil
                }
            } message: {
                Text("场记条目会保留，只是不能再回放。")
            }
        }
        .presentationDetents([.large])
        .errorAlert(store: store)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "waveform.circle")
                .font(.system(size: 44))
                .foregroundStyle(Theme.textTertiary)
            Text("这个项目还没有录音")
                .font(.headline)
            Text("录音时会在本机边录边转文字。之后点任意一条场记，就能从那一刻回放。")
                .font(.callout)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button {
                store.startRecording()
            } label: {
                Label("开始录音", systemImage: "mic.fill")
                    .padding(.horizontal, 8)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.recordingFill)
            .disabled(store.isRecording || store.isStartingRecording)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private var recordingPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(store.recordings) { recording in
                    let isSelected = store.selectedRecordingID == recording.id
                    Button {
                        store.selectRecording(id: recording.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                if recording.status == .recording {
                                    Circle().fill(Theme.recording).frame(width: 6, height: 6)
                                }
                                Text(recording.title)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                            }
                            Text("\(TimeFormats.clockString(from: recording.startedAt).prefix(5)) · \(recording.status == .recording ? "录音中" : DurationFormats.string(from: recording.duration))")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Theme.textSecondary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .foregroundStyle(isSelected ? Color.white : Theme.textPrimary)
                        .background(isSelected ? Theme.exportFill : Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(isSelected ? Color.clear : Theme.hairline)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }
}

/// 某段录音：播放器 + 逐句文字
struct RecordingDetail: View {
    @ObservedObject var store: TimeNoteStore
    @ObservedObject var live: LiveAudioState
    let recording: Recording

    private var isLive: Bool { store.recordingSession?.recordingID == recording.id }

    private var segments: [TranscriptSegment] {
        if isLive { return store.recordingSession?.segments ?? [] }
        return store.selectedRecordingSegments
    }

    var body: some View {
        VStack(spacing: 0) {
            if isLive {
                liveHeader
            } else {
                PlayerControls(store: store, live: live, recording: recording)
            }
            ScrollViewReader { proxy in
                List {
                    if segments.isEmpty, (isLive ? live.volatileText.isEmpty : true) {
                        Text(emptyText)
                            .font(.callout)
                            .foregroundStyle(Theme.textSecondary)
                            .listRowBackground(Color.clear)
                    }
                    ForEach(segments) { segment in
                        segmentRow(segment)
                            .id(segment.id)
                    }
                    if isLive, live.volatileText.isEmpty == false {
                        Text(live.volatileText)
                            .font(.system(size: 16))
                            .foregroundStyle(Theme.textTertiary)
                            .id("volatile")
                            .listRowBackground(Theme.surface)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .onChange(of: segments.count) { _, _ in
                    if isLive, let last = segments.last {
                        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
                .onChange(of: store.highlightedSegmentID) { _, id in
                    if let id { withAnimation { proxy.scrollTo(id, anchor: .center) } }
                }
                .onAppear {
                    if let id = store.highlightedSegmentID {
                        proxy.scrollTo(id, anchor: .center)
                    }
                }
            }
        }
    }

    private var emptyText: String {
        if store.isTranscribing(recording) { return "正在转写…" }
        if isLive {
            switch store.recordingSession?.transcriptState {
            case .downloading(let progress): return "首次使用，正在下载语音模型 \(Int(progress * 100))%"
            case .unavailable(let reason): return reason
            case .live: return "正在聆听，说话后文字会出现在这里"
            default: return "正在准备转写…"
            }
        }
        return "这段录音没有文字。可以在右上角菜单里「重新转写」。"
    }

    private var liveHeader: some View {
        HStack(spacing: 12) {
            Circle().fill(Theme.recording).frame(width: 10, height: 10)
            ElapsedText(since: recording.startedAt)
                .font(.system(size: 22, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.recording)
            LevelMeter(level: live.level)
                .frame(width: 44, height: 18)
            Spacer()
            Button {
                store.stopRecording()
            } label: {
                Label("停止", systemImage: "stop.fill")
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.recordingFill)
            .disabled(store.isFinishingRecording)
        }
        .padding(16)
        .background(Theme.surface)
    }

    private func segmentRow(_ segment: TranscriptSegment) -> some View {
        let isCurrent = store.playback?.recordingID == recording.id
            && live.playbackTime >= segment.start && live.playbackTime < segment.end
        let isHighlighted = store.highlightedSegmentID == segment.id || isCurrent
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(TimeFormats.clockString(from: recording.startedAt.addingTimeInterval(segment.start)))
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.accent)
            Text(segment.text)
                .font(.system(size: 16))
                .foregroundStyle(Theme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture {
            guard isLive == false else { return }
            store.play(recording, from: segment.start)
        }
        .listRowBackground(isHighlighted ? Theme.accentSoft : Theme.surface)
        .swipeActions(edge: .leading) {
            Button {
                store.insertTranscriptAsEntry(segment)
            } label: {
                Label("插入场记", systemImage: "text.insert")
            }
            .tint(Theme.accent)
        }
        .contextMenu {
            Button {
                store.insertTranscriptAsEntry(segment)
            } label: {
                Label("插入为场记", systemImage: "text.insert")
            }
            if isLive == false {
                Button {
                    store.play(recording, from: segment.start)
                } label: {
                    Label("从这句播放", systemImage: "play")
                }
            }
            Button {
                Platform.copyToPasteboard(segment.text)
            } label: {
                Label("复制", systemImage: "doc.on.doc")
            }
        }
    }
}

/// 播放控制：播放/暂停、进度、前后跳 15 秒
struct PlayerControls: View {
    @ObservedObject var store: TimeNoteStore
    @ObservedObject var live: LiveAudioState
    let recording: Recording
    @State private var scrubbing: Double?

    private var isActive: Bool { store.playback?.recordingID == recording.id }
    private var duration: TimeInterval { max(store.playback?.duration ?? recording.duration, 0.1) }
    private var position: TimeInterval { scrubbing ?? (isActive ? live.playbackTime : 0) }

    var body: some View {
        VStack(spacing: 6) {
            Slider(
                value: Binding(
                    get: { min(position, duration) },
                    set: { scrubbing = $0 }
                ),
                in: 0...duration
            ) { editing in
                if editing == false, let target = scrubbing {
                    if isActive {
                        store.seekPlayback(to: target)
                    } else {
                        store.play(recording, from: target)
                    }
                    scrubbing = nil
                }
            }
            HStack {
                Text(DurationFormats.string(from: position))
                Spacer()
                Text("现场 \(TimeFormats.clockString(from: recording.startedAt.addingTimeInterval(position)))")
                    .foregroundStyle(Theme.textTertiary)
                Spacer()
                Text(DurationFormats.string(from: duration))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(Theme.textSecondary)

            HStack(spacing: 36) {
                Button {
                    store.skipPlayback(by: -15)
                } label: {
                    Image(systemName: "gobackward.15")
                }
                .disabled(isActive == false)
                Button {
                    store.togglePlayback(for: recording)
                } label: {
                    Image(systemName: store.playback?.recordingID == recording.id && store.playback?.isPlaying == true ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 46))
                }
                Button {
                    store.skipPlayback(by: 15)
                } label: {
                    Image(systemName: "goforward.15")
                }
                .disabled(isActive == false)
            }
            .font(.system(size: 22))
            .foregroundStyle(Theme.accent)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Theme.surface)
    }
}
