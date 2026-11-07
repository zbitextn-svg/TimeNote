import SwiftUI

/// 侧边栏底部的同步状态：未开启时是一个小图标，开启后显示最近同步时间
struct SyncStatusButton: View {
    @ObservedObject var store: TimeNoteStore

    var body: some View {
        Button {
            store.isSyncSettingsPresented = true
        } label: {
            Image(systemName: iconName)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(iconColor)
                .symbolEffect(.pulse, isActive: store.syncStatus.isSyncing)
        }
        .buttonStyle(.plain)
        .help(helpText)
        .accessibilityLabel("同步设置")
    }

    private var iconName: String {
        let status = store.syncStatus
        if status.isEnabled == false { return "icloud.slash" }
        if status.lastError != nil { return "exclamationmark.icloud" }
        return "checkmark.icloud"
    }

    private var iconColor: Color {
        let status = store.syncStatus
        if status.isEnabled == false { return Theme.textTertiary }
        if status.lastError != nil { return Theme.danger }
        return Theme.accent
    }

    private var helpText: String {
        let status = store.syncStatus
        guard status.isEnabled else { return "同步未开启，点击设置" }
        if let error = status.lastError { return "同步出错：\(error)" }
        if let last = status.lastSyncAt { return "已同步 · \(TimeFormats.clockString(from: last))" }
        return "同步已开启"
    }
}

struct SyncSettingsView: View {
    @ObservedObject var store: TimeNoteStore
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingDisable = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "arrow.triangle.2.circlepath.icloud")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("同步")
                        .font(.system(size: 17, weight: .semibold))
                    Text("通过 iCloud 云盘里的共享文件夹，在你的 Mac、iPhone 和同事之间同步场记与录音")
                        .font(.callout)
                        .foregroundStyle(Theme.textSecondary)
                }
            }

            if store.syncStatus.isEnabled {
                enabledContent
            } else {
                disabledContent
            }

            HStack {
                Spacer()
                Button("完成") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 500)
        .confirmationDialog("停止同步？", isPresented: $confirmingDisable, titleVisibility: .visible) {
            Button("停止同步", role: .destructive) {
                store.disableSync()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("本机的数据都会保留，只是不再和其他设备交换变更。以后可以重新选择同一个文件夹继续同步。")
        }
    }

    private var disabledContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                step(1, "在 iCloud 云盘里新建一个文件夹，例如「TimeNote 同步」。")
                step(2, "在每台 Mac（以及以后的 iPhone 版）里都选择这个文件夹。")
                step(3, "要和同事协作：在访达里右键这个文件夹 → 共享 → 邀请对方，并给对方「可更改」权限。")
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous).fill(Theme.surfaceMuted))

            Text("同一条场记被几处同时修改时，以最后保存的为准；新增的场记互不影响。同步速度取决于 iCloud 云盘，一般几秒到一两分钟。")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                store.chooseSyncFolder()
            } label: {
                Label("选择同步文件夹…", systemImage: "folder.badge.plus")
            }
            .controlSize(.large)
        }
    }

    private var enabledContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow {
                    Text("文件夹").foregroundStyle(Theme.textSecondary)
                    Text(displayPath)
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
                GridRow {
                    Text("状态").foregroundStyle(Theme.textSecondary)
                    statusText
                }
                GridRow {
                    Text("其他设备").foregroundStyle(Theme.textSecondary)
                    Text(store.syncStatus.otherDevices.isEmpty ? "还没有其他设备加入" : store.syncStatus.otherDevices.joined(separator: "、"))
                }
            }
            .font(.callout)

            HStack(spacing: 10) {
                Button {
                    store.syncNow()
                } label: {
                    Label("立即同步", systemImage: "arrow.clockwise")
                }
                .disabled(store.syncStatus.isSyncing)

                Button {
                    if let path = store.syncStatus.folderPath {
                        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: path)
                    }
                } label: {
                    Label("在访达中显示", systemImage: "folder")
                }

                Spacer()

                Button("停止同步…", role: .destructive) {
                    confirmingDisable = true
                }
            }
        }
    }

    @ViewBuilder
    private var statusText: some View {
        let status = store.syncStatus
        if status.isSyncing {
            Text("正在同步…")
        } else if let error = status.lastError {
            Text("出错：\(error)").foregroundStyle(Theme.danger)
        } else if let last = status.lastSyncAt {
            Text("已同步 · \(TimeFormats.clockString(from: last))（每 5 秒自动同步）")
        } else {
            Text("已开启")
        }
    }

    private var displayPath: String {
        guard let path = store.syncStatus.folderPath else { return "" }
        return path.replacingOccurrences(
            of: FileManager.default.homeDirectoryForCurrentUser.path + "/Library/Mobile Documents/com~apple~CloudDocs",
            with: "iCloud 云盘"
        )
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(number)")
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .background(Circle().fill(Theme.accent))
            Text(text)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
