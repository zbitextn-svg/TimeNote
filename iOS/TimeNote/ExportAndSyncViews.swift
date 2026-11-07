import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - 导出与分享

/// 选择格式 → 生成文件 → 系统分享（AirDrop、微信、存到文件等）
struct ExportSheet: View {
    @ObservedObject var store: TimeNoteStore
    @Environment(\.dismiss) private var dismiss
    @State private var working: ExportFormat?
    @State private var shareItem: ShareItem?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(ExportFormat.allCases) { format in
                        Button {
                            export(format)
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: format.systemImageName)
                                    .font(.system(size: 20))
                                    .foregroundStyle(Theme.accent)
                                    .frame(width: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(format.title)
                                        .foregroundStyle(Theme.textPrimary)
                                    Text(format.detail)
                                        .font(.caption)
                                        .foregroundStyle(Theme.textSecondary)
                                }
                                Spacer()
                                if working == format {
                                    ProgressView()
                                } else {
                                    Image(systemName: "square.and.arrow.up")
                                        .foregroundStyle(Theme.textTertiary)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .disabled(working != nil)
                        .listRowBackground(Theme.surface)
                    }
                } footer: {
                    Text("生成后可以用隔空投送、微信、邮件发出去，或存到「文件」。")
                }
                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(Theme.danger)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.canvas)
            .navigationTitle("导出「\(store.selectedProject?.title ?? "")」")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .sheet(item: $shareItem) { item in
                ActivityView(items: [item.url])
                    .ignoresSafeArea()
                    .presentationDetents([.medium, .large])
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func export(_ format: ExportFormat) {
        working = format
        errorMessage = nil
        Task {
            defer { working = nil }
            do {
                if let url = try await store.exportToTemporaryFile(format: format) {
                    shareItem = ShareItem(url: url)
                }
            } catch {
                errorMessage = "导出失败：\(error.localizedDescription)"
            }
        }
    }
}

struct ShareItem: Identifiable {
    let url: URL
    var id: String { url.path }
}

/// 系统分享面板
struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

// MARK: - 同步设置

struct PhoneSyncSettingsView: View {
    @ObservedObject var store: TimeNoteStore
    @Environment(\.dismiss) private var dismiss
    @State private var isPickingFolder = false
    @State private var confirmingDisable = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "arrow.triangle.2.circlepath.icloud")
                            .font(.system(size: 26))
                            .foregroundStyle(Theme.accent)
                        Text("通过 iCloud 云盘里的一个文件夹，在你的 iPhone、Mac 和同事之间同步场记、文本和录音。")
                            .font(.callout)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .padding(.vertical, 4)
                }

                if store.syncStatus.isEnabled {
                    enabledSections
                } else {
                    disabledSections
                }
            }
            .navigationTitle("同步")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .fileImporter(isPresented: $isPickingFolder, allowedContentTypes: [.folder]) { result in
                if case .success(let url) = result {
                    store.enableSync(folder: url)
                }
            }
            .confirmationDialog("停止同步？", isPresented: $confirmingDisable, titleVisibility: .visible) {
                Button("停止同步", role: .destructive) {
                    store.disableSync()
                }
            } message: {
                Text("本机数据会保留，之后的修改不再同步。共享文件夹里的内容不会被删除。")
            }
        }
        .errorAlert(store: store)
    }

    @ViewBuilder
    private var disabledSections: some View {
        Section {
            Button {
                isPickingFolder = true
            } label: {
                Label("选择同步文件夹…", systemImage: "folder.badge.plus")
            }
        } footer: {
            Text("在「iCloud 云盘」里选择或新建一个文件夹。所有要同步的设备都选同一个文件夹；要和同事协作，在「文件」里把这个文件夹共享给对方。\n\n第一次加入已有的文件夹时，会把文件夹里的项目合并进来。")
        }
    }

    @ViewBuilder
    private var enabledSections: some View {
        let status = store.syncStatus
        Section("状态") {
            LabeledContent("文件夹", value: status.folderPath.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "—")
            LabeledContent("最近同步") {
                if status.isSyncing {
                    ProgressView()
                } else {
                    Text(status.lastSyncAt.map { TimeFormats.clockString(from: $0) } ?? "尚未同步")
                }
            }
            if let error = status.lastError {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(Theme.danger)
            }
            Button {
                store.syncNow()
            } label: {
                Label("立即同步", systemImage: "arrow.clockwise")
            }
            .disabled(status.isSyncing)
        }

        Section("其他设备") {
            if status.otherDevices.isEmpty {
                Text("还没有其他设备加入这个文件夹")
                    .foregroundStyle(Theme.textSecondary)
            } else {
                ForEach(status.otherDevices, id: \.self) { name in
                    Label(name, systemImage: "laptopcomputer.and.iphone")
                }
            }
        }

        Section {
            Button("停止同步", role: .destructive) { confirmingDisable = true }
        }
    }
}
