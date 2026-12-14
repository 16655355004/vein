import SwiftUI
import AppKit

@main
struct VeinApp: App {
    @NSApplicationDelegateAdaptor(VeinAppDelegate.self) var appDelegate
    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            MainView()
                .environmentObject(appState)
                .environmentObject(appState.updater)
                .environmentObject(appState.aiCommit)
                .frame(minWidth: 860, minHeight: 560)
                .onAppear {
                    appState.applyWindowAppearance()
                    configureMainWindow()
                    // Support opening a repo passed via CLI argument (e.g. `open -a Vein /path/to/repo`)
                    if let argPath = ProcessInfo.processInfo.arguments.dropFirst().first,
                       !argPath.hasPrefix("-"),
                       FileManager.default.fileExists(atPath: argPath) {
                        appState.openRepository(at: URL(fileURLWithPath: argPath))
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1200, height: 780)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("检查更新…") {
                    appState.updater.checkForUpdates(userInitiated: true)
                }
                Toggle("自动检查并下载更新", isOn: Binding(
                    get: { appState.updater.autoCheckEnabled },
                    set: { appState.updater.autoCheckEnabled = $0 }
                ))
                Divider()
                Text("当前版本 v\(appState.updater.currentVersion)")
            }

            CommandGroup(replacing: .newItem) {
                Button("打开仓库…") {
                    appState.openRepositoryDialog()
                }
                .keyboardShortcut("o", modifiers: [.command])

                Button("克隆远程仓库…") {
                    appState.isCloneSheetOpen = true
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])

                Button("初始化新仓库…") {
                    appState.initializeRepositoryDialog()
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            }

            CommandMenu("仓库") {
                Button("命令面板") {
                    withAnimation(.easeOut(duration: 0.12)) {
                        appState.isCommandPaletteOpen.toggle()
                    }
                }
                .keyboardShortcut("k", modifiers: [.command])

                Divider()

                Button("变更视图") { appState.activeTab = .changes }
                    .keyboardShortcut("1", modifiers: [.command])
                Button("历史图谱") { appState.activeTab = .history }
                    .keyboardShortcut("2", modifiers: [.command])
                Button("切换统一 / 分栏对比") { appState.toggleDiffDisplayMode() }
                    .keyboardShortcut("d", modifiers: [.command])
                Toggle("对比时忽略空白改动", isOn: $appState.ignoreWhitespace)

                Divider()

                Button("暂存全部改动") { appState.stageAll() }
                    .keyboardShortcut("a", modifiers: [.command, .shift])
                Button("AI 生成提交说明") { appState.generateAICommitMessage() }
                    .keyboardShortcut("g", modifiers: [.command, .option])
                Button("AI 提交前代码审查") { appState.reviewChangesWithAI() }
                    .keyboardShortcut("r", modifiers: [.command, .option, .shift])
                Toggle("提交后自动推送", isOn: $appState.autoPushAfterCommit)
                Button("AI 接口设置…") { appState.openAISettings() }

                Divider()

                Button("贮藏当前改动") { appState.stashChanges() }
                    .keyboardShortcut("s", modifiers: [.command, .option])
                Button("新建分支…") {
                    appState.newBranchStartPoint = nil
                    appState.isNewBranchSheetOpen = true
                }
                .keyboardShortcut("b", modifiers: [.command])

                Divider()

                Button("获取远程更新") { appState.fetch() }
                    .keyboardShortcut("r", modifiers: [.command])
                Button("推送") { appState.push() }
                    .keyboardShortcut("p", modifiers: [.command])
                Button("安全强推 (--force-with-lease)…") {
                    appState.pendingForcePush = true
                }
                Button("拉取 (\(appState.pullStrategy.shortLabel))") { appState.pull() }
                    .keyboardShortcut("p", modifiers: [.command, .shift])

                Menu("拉取策略") {
                    ForEach(PullStrategy.allCases) { strategy in
                        Button {
                            appState.pullStrategy = strategy
                        } label: {
                            if appState.pullStrategy == strategy {
                                Label(strategy.label, systemImage: "checkmark")
                            } else {
                                Text(strategy.label)
                            }
                        }
                    }
                }
            }

            CommandMenu("外观") {
                ForEach(AppAppearance.allCases) { mode in
                    Button(mode.label) {
                        appState.appearance = mode
                    }
                }
            }
        }
    }

    private func configureMainWindow() {
        DispatchQueue.main.async {
            for window in NSApplication.shared.windows {
                window.titleVisibility = .hidden
                window.titlebarAppearsTransparent = true
                window.isMovableByWindowBackground = false
                window.backgroundColor = VeinTheme.nsCanvas
            }
        }
    }
}

final class VeinAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
