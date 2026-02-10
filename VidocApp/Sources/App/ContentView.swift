import SwiftUI

struct ContentView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        Group {
            if appState.isAuthenticated {
                MainEditorView()
            } else {
                LoginView()
            }
        }
    }
}

/// The main editor layout with the dual-pane text-driven editor.
struct MainEditorView: View {
    @EnvironmentObject var appState: AppState
    @StateObject private var editorVM = EditorViewModel()

    var body: some View {
        NavigationSplitView {
            SidebarView()
                .frame(minWidth: 180)
        } detail: {
            detailView
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button(action: { editorVM.showExportSheet = true }) {
                    Label("导出", systemImage: "square.and.arrow.up")
                }
                .disabled(!editorVM.hasProject)

                Menu {
                    Button("账户设置") { appState.navigationSelection = .account }
                    Divider()
                    Button("退出登录") { appState.logout() }
                } label: {
                    Label("菜单", systemImage: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: $editorVM.showExportSheet) {
            ExportDialogView()
                .environmentObject(editorVM)
        }
    }

    @ViewBuilder
    private var detailView: some View {
        switch appState.navigationSelection {
        case .editor:
            if editorVM.hasProject {
                EditorSplitView()
                    .environmentObject(editorVM)
            } else {
                ProjectPlaceholderView()
                    .environmentObject(editorVM)
            }
        case .projects:
            ProjectsListView()
                .environmentObject(editorVM)
        case .account:
            AccountView()
                .environmentObject(appState)
        case .settings:
            SettingsPlaceholderView()
        }
    }
}

/// Sidebar for project management and navigation.
struct SidebarView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        List(selection: $appState.navigationSelection) {
            Section("项目") {
                NavigationLink(value: AppState.NavigationItem.editor) {
                    Label("编辑器", systemImage: "text.alignleft")
                }
                NavigationLink(value: AppState.NavigationItem.projects) {
                    Label("我的项目", systemImage: "folder")
                }
            }
            Section("设置") {
                NavigationLink(value: AppState.NavigationItem.account) {
                    Label("账户", systemImage: "person.circle")
                }
                NavigationLink(value: AppState.NavigationItem.settings) {
                    Label("偏好设置", systemImage: "gear")
                }
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("Vidoc")
    }
}

/// Placeholder shown when no project is loaded.
struct ProjectPlaceholderView: View {
    @EnvironmentObject var editorVM: EditorViewModel

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "film")
                .font(.system(size: 64))
                .foregroundStyle(.secondary)

            Text("导入视频以开始编辑")
                .font(.title2)
                .foregroundStyle(.secondary)

            HStack(spacing: 16) {
                Button("导入新视频") {
                    editorVM.importVideo()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button("打开项目") {
                    editorVM.openProject()
                }
                .controlSize(.large)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Placeholder Views for Sidebar Navigation

/// List of local .vidoc projects.
struct ProjectsListView: View {
    @EnvironmentObject var editorVM: EditorViewModel

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "folder")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)

            Text("我的项目")
                .font(.title2)

            Text("项目文件保存在本地 ~/Documents/Vidoc/ 目录")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 16) {
                Button("导入新视频") {
                    editorVM.importVideo()
                }
                .buttonStyle(.borderedProminent)

                Button("打开已有项目") {
                    editorVM.openProject()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Account settings view.
struct AccountView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "person.circle.fill")
                .font(.system(size: 48))
                .foregroundStyle(.blue)

            if let user = appState.currentUser {
                Text(user.nickname ?? "用户")
                    .font(.title2.bold())
                Text(user.email ?? user.phone ?? "")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Divider()
                .frame(width: 300)

            Button("退出登录") {
                appState.logout()
            }
            .buttonStyle(.bordered)
            .foregroundStyle(.red)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Settings placeholder.
struct SettingsPlaceholderView: View {
    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "gear")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)

            Text("偏好设置")
                .font(.title2)

            Text("即将推出")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
