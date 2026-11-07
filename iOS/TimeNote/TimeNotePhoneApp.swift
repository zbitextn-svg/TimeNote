import SwiftUI

@main
struct TimeNotePhoneApp: App {
    @StateObject private var store = TimeNoteStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            PhoneRootView(store: store)
                .tint(Theme.accent)
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background, .inactive:
                // 切到后台前把正在编辑的文字落盘，并把变更同步出去
                store.flushAllPendingEdits()
                store.syncNow()
            case .active:
                store.syncNow()
            @unknown default:
                break
            }
        }
    }
}

/// 根视图：项目列表 → 项目，外加全局的提示条和错误弹窗
struct PhoneRootView: View {
    @ObservedObject var store: TimeNoteStore
    @State private var path: [String] = []

    /// 有弹出页时由弹出页自己显示错误（底下的页面这时弹不出提示框）
    private var isAnySheetPresented: Bool {
        store.isSyncSettingsPresented || store.isRecordingPanelPresented
    }

    var body: some View {
        NavigationStack(path: $path) {
            ProjectListView(store: store, path: $path)
                .navigationDestination(for: String.self) { projectID in
                    ProjectScreen(store: store, projectID: projectID)
                }
        }
        .overlay(alignment: .bottom) {
            if let toast = store.toast {
                ToastBar(toast: toast) { store.performToastAction() }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 84)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .id(toast.id)
            }
        }
        .animation(.snappy(duration: 0.25), value: store.toast)
        .errorAlert(store: store, isTopmost: isAnySheetPresented == false)
        .sheet(isPresented: $store.isSyncSettingsPresented) {
            PhoneSyncSettingsView(store: store)
        }
    }
}

/// 出错提示。弹出页（sheet）盖住时，底下页面的 alert 弹不出来，所以每个弹出页也挂一个。
struct ErrorAlertModifier: ViewModifier {
    @ObservedObject var store: TimeNoteStore
    var isTopmost: Bool

    func body(content: Content) -> some View {
        content.alert(
            "出错了",
            isPresented: Binding(
                get: { isTopmost && store.transientError != nil },
                set: { if $0 == false { store.transientError = nil } }
            )
        ) {
            Button("好") { store.transientError = nil }
        } message: {
            Text(store.transientError ?? "")
        }
    }
}

extension View {
    func errorAlert(store: TimeNoteStore, isTopmost: Bool = true) -> some View {
        modifier(ErrorAlertModifier(store: store, isTopmost: isTopmost))
    }
}
