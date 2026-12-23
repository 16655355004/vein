import SwiftUI
import AppKit

@main
struct VeinApp: App {
    @NSApplicationDelegateAdaptor(VeinAppDelegate.self) var appDelegate
    @StateObject private var workspace = WorkspaceManager()

    var body: some Scene {
        WindowGroup {
            MainView()
                .environmentObject(workspace)
                .environmentObject(workspace.updater)
                .environmentObject(workspace.aiCommit)
                .environment(\.veinFontScale, workspace.fontScale)
                .frame(minWidth: 920, minHeight: 580)
                .onAppear {
                    workspace.applyWindowAppearance()
                    configureMainWindow()
                    // Support opening repos passed via CLI arguments (e.g. `open -a Vein /path/to/repo`)
                    for argPath in ProcessInfo.processInfo.arguments.dropFirst() {
                        if !argPath.hasPrefix("-"), FileManager.default.fileExists(atPath: argPath) {
                            workspace.openRepository(at: URL(fileURLWithPath: argPath), inNewTab: true)
                        }
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 800)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("检查更新…") {
                    workspace.updater.checkForUpdates(userInitiated: true)
                }
                Toggle("自动检查并下载更新", isOn: Binding(
                    get: { workspace.updater.autoCheckEnabled },
                    set: { workspace.updater.autoCheckEnabled = $0 }
                ))
                Divider()
                Text("当前版本 v\(workspace.updater.currentVersion)")
            }

            CommandGroup(replacing: .newItem) {
                Button("在新标签页打开仓库…") {
                    workspace.openRepositoryDialog(inNewTab: true)
                }
                .keyboardShortcut("o", modifiers: [.command])

                Button("新建空白标签页") {
                    workspace.openNewEmptyTab()
                }
                .keyboardShortcut("t", modifiers: [.command])

                Button("关闭当前仓库标签页") {
                    workspace.closeActiveTab()
                }
                .keyboardShortcut("w", modifiers: [.command])

                Divider()

                Button("克隆远程仓库…") {
                    workspace.activeState.isCloneSheetOpen = true
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])

                Button("初始化新仓库…") {
                    workspace.activeState.initializeRepositoryDialog()
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            }

            CommandMenu("仓库") {
                Button("命令面板") {
                    withAnimation(.easeOut(duration: 0.12)) {
                        workspace.activeState.isCommandPaletteOpen.toggle()
                    }
                }
                .keyboardShortcut("k", modifiers: [.command])

                Button(workspace.showRepoSidebar ? "隐藏分支侧栏" : "显示分支侧栏") {
                    withAnimation(.easeOut(duration: 0.16)) {
                        workspace.showRepoSidebar.toggle()
                    }
                }
                .keyboardShortcut("\\", modifiers: [.command])

                Divider()

                Button("上一个仓库标签页") { workspace.selectAdjacentTab(offset: -1) }
                    .keyboardShortcut("[", modifiers: [.command, .shift])
                Button("下一个仓库标签页") { workspace.selectAdjacentTab(offset: 1) }
                    .keyboardShortcut("]", modifiers: [.command, .shift])

                Divider()

                Button("变更视图") { workspace.activeState.activeTab = .changes }
                    .keyboardShortcut("1", modifiers: [.command])
                Button("历史图谱") { workspace.activeState.activeTab = .history }
                    .keyboardShortcut("2", modifiers: [.command])
                Button("切换统一 / 分栏对比") { workspace.activeState.toggleDiffDisplayMode() }
                    .keyboardShortcut("d", modifiers: [.command])
                Toggle("对比时忽略空白改动", isOn: Binding(
                    get: { workspace.activeState.ignoreWhitespace },
                    set: { workspace.activeState.ignoreWhitespace = $0 }
                ))

                Divider()

                Button("暂存全部改动") { workspace.activeState.stageAll() }
                    .keyboardShortcut("a", modifiers: [.command, .shift])
                Button("AI 生成提交说明") { workspace.activeState.generateAICommitMessage() }
                    .keyboardShortcut("g", modifiers: [.command, .option])
                Button("AI 提交前代码审查") { workspace.activeState.reviewChangesWithAI() }
                    .keyboardShortcut("r", modifiers: [.command, .option, .shift])
                Toggle("提交后自动推送", isOn: Binding(
                    get: { workspace.activeState.autoPushAfterCommit },
                    set: { workspace.activeState.autoPushAfterCommit = $0 }
                ))
                Button("AI 接口与风格设置…") { workspace.activeState.openAISettings() }

                Divider()

                Button("贮藏当前改动") { workspace.activeState.stashChanges() }
                    .keyboardShortcut("s", modifiers: [.command, .option])
                Button("新建分支…") {
                    workspace.activeState.newBranchStartPoint = nil
                    workspace.activeState.isNewBranchSheetOpen = true
                }
                .keyboardShortcut("b", modifiers: [.command])
                Button("新建 Worktree…") {
                    workspace.activeState.openNewWorktreeSheet()
                }
                .keyboardShortcut("w", modifiers: [.command, .option])
                .disabled(workspace.activeState.currentRepo == nil)
                Button("清理失效 Worktree (Prune)") {
                    workspace.activeState.pruneWorktrees()
                }
                .disabled(workspace.activeState.currentRepo == nil)
                Button("更新所有落后分支（不切分支）") {
                    workspace.activeState.updateAllBehindBranches()
                }
                Button("合并到指定分支…") {
                    if let current = workspace.activeState.branches.first(where: { $0.isCurrent }) ?? workspace.activeState.branches.first {
                        workspace.activeState.openMergeIntoBranchSheet(source: current)
                    }
                }

                Divider()

                Button("刷新仓库状态") { workspace.refreshActiveRepositoryState() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                    .disabled(workspace.activeState.currentRepo == nil)
                Button("获取远程更新") { workspace.activeState.fetch() }
                    .keyboardShortcut("r", modifiers: [.command])
                Button("推送") { workspace.activeState.push() }
                    .keyboardShortcut("p", modifiers: [.command])
                Button("安全强推 (--force-with-lease)…") {
                    workspace.activeState.pendingForcePush = true
                }
                Button("拉取 (\(workspace.activeState.pullStrategy.shortLabel))") {
                    workspace.activeState.pull()
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])

                Menu("拉取策略") {
                    ForEach(PullStrategy.allCases) { strategy in
                        Button {
                            workspace.activeState.pullStrategy = strategy
                        } label: {
                            if workspace.activeState.pullStrategy == strategy {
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
                        workspace.appearance = mode
                    }
                }

                Divider()

                Button("增大字体") {
                    workspace.increaseFontSize()
                }
                .keyboardShortcut("=", modifiers: [.command])

                Button("减小字体") {
                    workspace.decreaseFontSize()
                }
                .keyboardShortcut("-", modifiers: [.command])

                Button("默认字体大小 (100%)") {
                    workspace.resetFontSize()
                }
                .keyboardShortcut("0", modifiers: [.command])

                Menu("字体大小预设（当前 \(workspace.fontScalePercent)%）") {
                    ForEach(FontScalePreset.presets) { preset in
                        Button {
                            workspace.setFontScale(preset.scale, showToast: true)
                        } label: {
                            let pct = Int((preset.scale * 100).rounded())
                            if abs(workspace.fontScale - preset.scale) < 0.02 {
                                Label("\(preset.label) (\(pct)%)", systemImage: "checkmark")
                            } else {
                                Text("\(preset.label) (\(pct)%)")
                            }
                        }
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
