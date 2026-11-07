import SwiftUI

/// 首页：项目列表、搜索、同步入口
struct ProjectListView: View {
    @ObservedObject var store: TimeNoteStore
    @Binding var path: [String]
    @State private var searchText = ""
    @State private var renamingProject: Project?
    @State private var renameText = ""
    @State private var deletingProject: Project?
    @State private var showsArchived = false

    var body: some View {
        List {
            if searchText.trimmingCharacters(in: .whitespaces).isEmpty {
                projectSections
            } else {
                searchSection
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Theme.canvas)
        .navigationTitle("TimeNote")
        .searchable(text: $searchText, prompt: "搜索场记、文本、录音文字")
        .onChange(of: searchText) { _, value in
            store.updateSearchQuery(value)
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    store.isSyncSettingsPresented = true
                } label: {
                    SyncStatusIcon(status: store.syncStatus)
                }
                .accessibilityLabel("同步设置")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    store.createProject()
                    if let id = store.selectedProjectID {
                        path = [id]
                    }
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("新建项目")
            }
        }
        .refreshable {
            store.syncNow()
        }
        .alert("重命名项目", isPresented: Binding(
            get: { renamingProject != nil },
            set: { if $0 == false { renamingProject = nil } }
        )) {
            TextField("项目名称", text: $renameText)
            Button("取消", role: .cancel) { renamingProject = nil }
            Button("保存") {
                if let project = renamingProject {
                    store.renameProject(id: project.id, title: renameText)
                }
                renamingProject = nil
            }
        }
        .confirmationDialog(
            "删除「\(deletingProject?.title ?? "")」？",
            isPresented: Binding(
                get: { deletingProject != nil },
                set: { if $0 == false { deletingProject = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除项目及其场记、录音", role: .destructive) {
                if let project = deletingProject {
                    store.deleteProject(id: project.id)
                }
                deletingProject = nil
            }
        } message: {
            Text("删除后无法撤销。开启同步时，其他设备上的这个项目也会被删除。")
        }
    }

    // MARK: - 项目

    @ViewBuilder
    private var projectSections: some View {
        if let session = store.recordingSession {
            Section {
                Button {
                    path = [session.projectID]
                } label: {
                    RecordingBannerRow(store: store, session: session)
                }
                .listRowBackground(Theme.recording.opacity(0.10))
            }
        }

        Section {
            if store.projects.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "film.stack")
                        .font(.system(size: 30))
                        .foregroundStyle(Theme.textTertiary)
                    Text("还没有项目")
                        .foregroundStyle(Theme.textSecondary)
                    Button("新建项目") {
                        store.createProject()
                        if let id = store.selectedProjectID { path = [id] }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            }
            ForEach(store.projects) { project in
                projectRow(project)
            }
        } header: {
            Text("项目")
        }

        if store.archivedProjects.isEmpty == false {
            Section {
                if showsArchived {
                    ForEach(store.archivedProjects) { project in
                        projectRow(project)
                    }
                }
            } header: {
                Button {
                    withAnimation { showsArchived.toggle() }
                } label: {
                    HStack(spacing: 4) {
                        Text("已归档 \(store.archivedProjects.count)")
                        Image(systemName: showsArchived ? "chevron.down" : "chevron.right")
                            .font(.caption2.weight(.semibold))
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func projectRow(_ project: Project) -> some View {
        NavigationLink(value: project.id) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(project.title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    if store.recordingSession?.projectID == project.id {
                        Image(systemName: "record.circle")
                            .font(.caption)
                            .foregroundStyle(Theme.recording)
                            .symbolEffect(.pulse)
                    }
                }
                Text(subtitle(for: project))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.vertical, 2)
        }
        .listRowBackground(Theme.surface)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                deletingProject = project
            } label: {
                Label("删除", systemImage: "trash")
            }
            if project.isArchived {
                Button {
                    store.unarchiveProject(id: project.id)
                } label: {
                    Label("取消归档", systemImage: "tray.and.arrow.up")
                }
                .tint(Theme.accent)
            } else {
                Button {
                    store.archiveProject(id: project.id)
                } label: {
                    Label("归档", systemImage: "archivebox")
                }
                .tint(Theme.textSecondary)
            }
        }
        .contextMenu {
            Button {
                renameText = project.title
                renamingProject = project
            } label: {
                Label("重命名", systemImage: "pencil")
            }
            if project.isArchived {
                Button {
                    store.unarchiveProject(id: project.id)
                } label: {
                    Label("取消归档", systemImage: "tray.and.arrow.up")
                }
            } else {
                Button {
                    store.archiveProject(id: project.id)
                } label: {
                    Label("归档", systemImage: "archivebox")
                }
            }
            Button(role: .destructive) {
                deletingProject = project
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }

    private func subtitle(for project: Project) -> String {
        guard let stats = store.stats(for: project.id), stats.entryCount > 0 else {
            return "暂无场记"
        }
        var parts = ["\(stats.entryCount) 条场记"]
        if let last = stats.lastRecordedAt {
            let day = TimeFormats.relativeDayLabel(for: last) ?? TimeFormats.shortDateString(from: last)
            parts.append("最近 \(day) \(TimeFormats.clockString(from: last).prefix(5))")
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - 搜索

    @ViewBuilder
    private var searchSection: some View {
        if store.searchResults.isEmpty {
            Section {
                Text(store.isSearchPending ? "正在搜索…" : "没有找到相关内容")
                    .foregroundStyle(Theme.textSecondary)
            }
        } else {
            Section {
                ForEach(store.searchResults) { result in
                    Button {
                        let projectID = result.projectID
                        store.activateSearchResult(result)
                        searchText = ""
                        path = [projectID]
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: result.kind.systemImageName)
                                .foregroundStyle(Theme.accent)
                                .frame(width: 20)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(result.primaryText)
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(1)
                                if result.snippet.isEmpty == false {
                                    Text(result.snippet)
                                        .font(.callout)
                                        .foregroundStyle(Theme.textSecondary)
                                        .lineLimit(2)
                                }
                                Text("\(result.kind.label) · \(result.secondaryText)")
                                    .font(.caption)
                                    .foregroundStyle(Theme.textTertiary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .listRowBackground(Theme.surface)
                }
            } header: {
                Text("\(store.searchResults.count) 条结果")
            }
        }
    }
}

/// 首页顶部：正在录音的提示
struct RecordingBannerRow: View {
    @ObservedObject var store: TimeNoteStore
    let session: RecordingSession

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "record.circle.fill")
                .foregroundStyle(Theme.recording)
                .symbolEffect(.pulse)
            VStack(alignment: .leading, spacing: 2) {
                Text("正在录音 · \(store.projects.first(where: { $0.id == session.projectID })?.title ?? "")")
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                ElapsedText(since: session.startedAt)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.textTertiary)
        }
    }
}

/// 从某个时刻起经过的时长，每秒刷新
struct ElapsedText: View {
    let since: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Text(DurationFormats.string(from: context.date.timeIntervalSince(since)))
        }
    }
}

struct SyncStatusIcon: View {
    let status: SyncStatus

    var body: some View {
        Image(systemName: iconName)
            .foregroundStyle(color)
            .symbolEffect(.pulse, isActive: status.isSyncing)
    }

    private var iconName: String {
        if status.isEnabled == false { return "icloud.slash" }
        if status.lastError != nil { return "exclamationmark.icloud" }
        return "checkmark.icloud"
    }

    private var color: Color {
        if status.isEnabled == false { return Theme.textTertiary }
        if status.lastError != nil { return Theme.danger }
        return Theme.accent
    }
}

/// 底部提示条，可带「撤销」等操作
struct ToastBar: View {
    let toast: ToastMessage
    let action: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: toast.style == .success ? "checkmark.circle.fill" : "info.circle.fill")
                .foregroundStyle(toast.style == .success ? Theme.success : Theme.accent)
            Text(toast.text)
                .font(.callout)
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(2)
            Spacer(minLength: 0)
            if let title = toast.actionTitle {
                Button(title, action: action)
                    .font(.callout.weight(.semibold))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
    }
}
