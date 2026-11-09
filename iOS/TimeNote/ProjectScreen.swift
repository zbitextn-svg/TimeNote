import SwiftUI

/// 项目页：顶部标签（主场记 + 文本页），中间内容，底部输入栏
struct ProjectScreen: View {
    @ObservedObject var store: TimeNoteStore
    let projectID: String

    @State private var isExportPresented = false
    @State private var renamingProject = false
    @State private var projectTitleDraft = ""
    @State private var renamingTab: TabItem?
    @State private var tabTitleDraft = ""
    @State private var deletingTab: TabItem?

    private var project: Project? {
        (store.projects + store.archivedProjects).first(where: { $0.id == projectID })
    }

    var body: some View {
        VStack(spacing: 0) {
            TabStrip(
                store: store,
                onRename: { tab in
                    tabTitleDraft = tab.title
                    renamingTab = tab
                },
                onDelete: { tab in
                    if store.textTabHasContent(tab.id) {
                        deletingTab = tab
                    } else {
                        store.deleteTab(tabID: tab.id)
                    }
                }
            )
            Divider().overlay(Theme.hairline)

            if store.selectedTab?.kind == .text {
                TextTabEditor(store: store)
            } else {
                MainLogView(store: store)
            }
        }
        .background(Theme.canvas)
        .navigationTitle(project?.title ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Button {
                    projectTitleDraft = project?.title ?? ""
                    renamingProject = true
                } label: {
                    VStack(spacing: 0) {
                        Text(project?.title ?? "")
                            .font(.headline)
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                        if let stats = store.stats(for: projectID), stats.entryCount > 0 {
                            Text("\(stats.entryCount) 条场记")
                                .font(.caption2)
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityHint("重命名项目")
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    store.isRecordingPanelPresented = true
                } label: {
                    Image(systemName: "waveform")
                }
                .accessibilityLabel("录音与文字")

                Menu {
                    Button {
                        isExportPresented = true
                    } label: {
                        Label("导出与分享…", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        store.addTextTab()
                    } label: {
                        Label("新建文本页", systemImage: "doc.badge.plus")
                    }
                    Button {
                        projectTitleDraft = project?.title ?? ""
                        renamingProject = true
                    } label: {
                        Label("重命名项目", systemImage: "pencil")
                    }
                    Divider()
                    Button {
                        store.isSyncSettingsPresented = true
                    } label: {
                        Label("同步设置", systemImage: "arrow.triangle.2.circlepath.icloud")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("更多")
            }
        }
        .onAppear {
            if store.selectedProjectID != projectID {
                store.selectProject(id: projectID)
            }
        }
        .sheet(isPresented: $store.isRecordingPanelPresented) {
            RecordingsSheet(store: store)
        }
        .sheet(isPresented: $isExportPresented) {
            ExportSheet(store: store)
        }
        .alert("重命名项目", isPresented: $renamingProject) {
            TextField("项目名称", text: $projectTitleDraft)
            Button("取消", role: .cancel) {}
            Button("保存") { store.renameProject(id: projectID, title: projectTitleDraft) }
        }
        .alert("重命名文本页", isPresented: Binding(
            get: { renamingTab != nil },
            set: { if $0 == false { renamingTab = nil } }
        )) {
            TextField("标题", text: $tabTitleDraft)
            Button("取消", role: .cancel) { renamingTab = nil }
            Button("保存") {
                if let tab = renamingTab {
                    store.renameTab(tabID: tab.id, title: tabTitleDraft)
                }
                renamingTab = nil
            }
        }
        .confirmationDialog(
            "删除文本页「\(deletingTab?.title ?? "")」？",
            isPresented: Binding(
                get: { deletingTab != nil },
                set: { if $0 == false { deletingTab = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                if let tab = deletingTab {
                    store.deleteTab(tabID: tab.id)
                }
                deletingTab = nil
            }
        } message: {
            Text("这一页里的文字会一起删除。")
        }
    }
}

// MARK: - 标签条

struct TabStrip: View {
    @ObservedObject var store: TimeNoteStore
    let onRename: (TabItem) -> Void
    let onDelete: (TabItem) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(store.tabs) { tab in
                    chip(for: tab)
                }
                Button {
                    store.addTextTab()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 32, height: 32)
                        .background(Theme.surfaceMuted, in: Circle())
                }
                .foregroundStyle(Theme.textSecondary)
                .accessibilityLabel("新建文本页")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .background(Theme.canvas)
    }

    private func chip(for tab: TabItem) -> some View {
        let isSelected = store.selectedTabID == tab.id
        return Button {
            store.selectTab(id: tab.id)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: tab.kind == .mainLog ? "clock" : "doc.text")
                    .font(.system(size: 12, weight: .semibold))
                Text(tab.kind == .mainLog ? "场记" : tab.title)
                    .font(.subheadline.weight(isSelected ? .semibold : .regular))
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(height: 32)
            .foregroundStyle(isSelected ? Color.white : Theme.textPrimary)
            .background(isSelected ? Theme.exportFill : Theme.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(isSelected ? Color.clear : Theme.hairline))
        }
        .buttonStyle(.plain)
        .contextMenu {
            if tab.kind == .text {
                Button {
                    onRename(tab)
                } label: {
                    Label("重命名", systemImage: "pencil")
                }
                Button(role: .destructive) {
                    onDelete(tab)
                } label: {
                    Label("删除", systemImage: "trash")
                }
            }
        }
    }
}

// MARK: - 文本页

struct TextTabEditor: View {
    @ObservedObject var store: TimeNoteStore

    var body: some View {
        VStack(spacing: 0) {
            TextEditor(text: Binding(
                get: { store.currentTextTabBody },
                set: { store.updateCurrentTextTabBody($0) }
            ))
            .font(.system(size: 16))
            .scrollContentBackground(.hidden)
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .background(Theme.surface)

            HStack {
                Spacer()
                PhoneTextSaveStatus(status: store.textSaveStatus)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(Theme.surface)
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成") {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    store.flushAllPendingEdits()
                }
            }
        }
    }

}

/// 文本页保存状态（单独观察，打字时不刷新整页）
struct PhoneTextSaveStatus: View {
    @ObservedObject var status: TextSaveStatus

    var body: some View {
        Text(label)
            .font(.caption2)
            .foregroundStyle(Theme.textTertiary)
    }

    private var label: String {
        if status.hasUnsavedChanges { return "编辑中" }
        if let saved = status.savedAt { return "已保存 \(TimeFormats.clockString(from: saved))" }
        return "自动保存"
    }
}
