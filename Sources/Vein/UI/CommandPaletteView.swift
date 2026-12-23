import SwiftUI

struct PaletteAction: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let icon: String
    let shortcut: String?
    let perform: () -> Void
}

/// Raycast-style floating Command Palette (⌘K) for keyboard-first Git navigation.
struct CommandPaletteOverlay: View {
    @EnvironmentObject var workspace: WorkspaceManager
    @EnvironmentObject var appState: AppState
    @State private var query = ""
    @State private var selectedIndex = 0
    @State private var scrollRequestID = 0
    @FocusState private var isSearchFocused: Bool

    private var allActions: [PaletteAction] {
        var items: [PaletteAction] = []

        if let ready = appState.updater.readyRelease {
            items.append(PaletteAction(
                id: "updater-restart",
                title: "重启并更新到 v\(ready.version)",
                subtitle: "已完成 SHA-256 与签名校验，立即平滑升级",
                icon: "arrow.triangle.2.circlepath.circle.fill",
                shortcut: nil,
                perform: { appState.updater.applyStagedUpdateAndRestart() }
            ))
            items.append(PaletteAction(
                id: "updater-notes",
                title: "查看 v\(ready.version) 更新日志",
                subtitle: "预览本次版本更新说明",
                icon: "doc.text",
                shortcut: nil,
                perform: { appState.isUpdateNotesSheetOpen = true }
            ))
        } else if let available = appState.updater.availableRelease {
            items.append(PaletteAction(
                id: "updater-download",
                title: "下载新版本 v\(available.version)",
                subtitle: "从 GitHub Releases 下载并校验更新包",
                icon: "arrow.down.circle",
                shortcut: nil,
                perform: { appState.updater.downloadAndStage(available, silent: false) }
            ))
            items.append(PaletteAction(
                id: "updater-notes",
                title: "查看 v\(available.version) 更新日志",
                subtitle: "预览本次版本更新说明",
                icon: "doc.text",
                shortcut: nil,
                perform: { appState.isUpdateNotesSheetOpen = true }
            ))
        }

        if appState.currentRepo != nil {
            if let opBadge = appState.status.repoState.badgeText {
                items.append(PaletteAction(
                    id: "op-continue",
                    title: "继续当前\(opBadge)",
                    subtitle: "解决冲突后继续执行 Git 操作",
                    icon: "play.circle.fill",
                    shortcut: nil,
                    perform: { appState.continueRepoOperation() }
                ))
                items.append(PaletteAction(
                    id: "op-abort",
                    title: "中止当前\(opBadge)",
                    subtitle: "恢复到操作开始前的状态",
                    icon: "xmark.circle",
                    shortcut: nil,
                    perform: { appState.requestAbortRepoOperation() }
                ))
            }
            items.append(PaletteAction(
                id: "tab-changes", title: "切换到「变更」视图", subtitle: "查看工作区修改与暂存",
                icon: "doc.badge.plus", shortcut: "⌘1",
                perform: { appState.activeTab = .changes }
            ))
            items.append(PaletteAction(
                id: "tab-history", title: "切换到「历史」视图", subtitle: "查看提交图谱与详情",
                icon: "clock", shortcut: "⌘2",
                perform: { appState.activeTab = .history }
            ))
            items.append(PaletteAction(
                id: "diff-toggle",
                title: "切换对比模式为「\(appState.diffDisplayMode == .unified ? "分栏" : "统一")」",
                subtitle: "在统一视图与左右分栏间切换",
                icon: "rectangle.split.2x1", shortcut: "⌘D",
                perform: { appState.toggleDiffDisplayMode() }
            ))
            items.append(PaletteAction(
                id: "diff-ignore-ws",
                title: appState.ignoreWhitespace ? "显示空白字符改动" : "忽略空白字符改动",
                subtitle: "切换 git diff -w 过滤缩进噪音",
                icon: "space", shortcut: nil,
                perform: { appState.ignoreWhitespace.toggle() }
            ))
            items.append(PaletteAction(
                id: "ai-commit",
                title: "AI 生成提交说明",
                subtitle: appState.aiCommit.config.isConfigured ? "使用 \(appState.aiCommit.config.model) 分析当前改动" : "首次使用将打开 AI 接口配置",
                icon: "sparkles", shortcut: "⌥⌘G",
                perform: { appState.generateAICommitMessage() }
            ))
            items.append(PaletteAction(
                id: "ai-review",
                title: "AI 提交前代码审查",
                subtitle: "快速扫描潜在 Bug、边界问题与遗留调试代码",
                icon: "checkmark.shield", shortcut: "⇧⌥⌘R",
                perform: { appState.reviewChangesWithAI() }
            ))
            items.append(PaletteAction(
                id: "toggle-auto-push",
                title: appState.autoPushAfterCommit ? "关闭「提交后自动推送」" : "开启「提交后自动推送」",
                subtitle: appState.autoPushAfterCommit ? "当前已开启：提交后将自动推送" : "当前未开启：仅本地提交",
                icon: "arrow.up.circle", shortcut: nil,
                perform: {
                    appState.autoPushAfterCommit.toggle()
                    appState.showToast(appState.autoPushAfterCommit ? "已开启提交后自动推送" : "已关闭提交后自动推送")
                }
            ))
            items.append(PaletteAction(
                id: "ai-settings",
                title: "AI 接口设置…",
                subtitle: "配置 OpenAI 兼容接口（默认内置 DeepSeek）",
                icon: "slider.horizontal.3", shortcut: nil,
                perform: { appState.openAISettings() }
            ))
            items.append(PaletteAction(
                id: "stage-all", title: "暂存全部改动", subtitle: "git add -A",
                icon: "plus.circle", shortcut: "⇧⌘A",
                perform: { appState.stageAll() }
            ))
            items.append(PaletteAction(
                id: "unstage-all", title: "取消全部暂存", subtitle: "git reset HEAD",
                icon: "minus.circle", shortcut: nil,
                perform: { appState.unstageAll() }
            ))
            items.append(PaletteAction(
                id: "toggle-sidebar",
                title: workspace.showRepoSidebar ? "隐藏左侧分支导航栏" : "显示左侧分支导航栏",
                subtitle: "切换 Fork 风格分支 / 远程 / 标签 / 贮藏侧栏",
                icon: "sidebar.left", shortcut: "⌘\\",
                perform: {
                    withAnimation(.easeOut(duration: 0.16)) {
                        workspace.showRepoSidebar.toggle()
                    }
                }
            ))
            items.append(PaletteAction(
                id: "update-all-behind",
                title: "快进更新所有落后分支（不切分支）",
                subtitle: "拉取远程并直接更新所有落后于远程的本地分支",
                icon: "arrow.down.circle.fill", shortcut: nil,
                perform: { appState.updateAllBehindBranches() }
            ))
            if let currentBranch = appState.branches.first(where: { $0.isCurrent }) ?? appState.branches.first {
                items.append(PaletteAction(
                    id: "merge-into-branch",
                    title: "将分支更新并入指定分支…",
                    subtitle: "支持合并前更新、自动推送并切回原分支",
                    icon: "arrow.triangle.merge", shortcut: nil,
                    perform: { appState.openMergeIntoBranchSheet(source: currentBranch) }
                ))
            }
            items.append(PaletteAction(
                id: "new-branch", title: "新建分支…", subtitle: "从当前位置创建并切换分支",
                icon: "arrow.triangle.branch", shortcut: "⌘B",
                perform: {
                    appState.newBranchStartPoint = nil
                    appState.isNewBranchSheetOpen = true
                }
            ))
            items.append(PaletteAction(
                id: "new-worktree", title: "新建 Worktree…", subtitle: "在独立目录并行检出分支或提交",
                icon: "square.on.square", shortcut: "⌥⌘W",
                perform: { appState.openNewWorktreeSheet() }
            ))
            if appState.prunableWorktreeCount > 0 || appState.worktrees.count > 1 {
                items.append(PaletteAction(
                    id: "prune-worktrees",
                    title: "清理失效 Worktree (Prune)",
                    subtitle: appState.prunableWorktreeCount > 0 ? "发现 \(appState.prunableWorktreeCount) 个失效 Worktree 记录" : "执行 git worktree prune 清理无效元数据",
                    icon: "trash.slash",
                    shortcut: nil,
                    perform: { appState.pruneWorktrees() }
                ))
            }
            items.append(PaletteAction(
                id: "refresh-local-state",
                title: "刷新仓库状态",
                subtitle: "重新扫描本地文件、分支、Worktree 与提交图谱（无需联网）",
                icon: "arrow.triangle.2.circlepath",
                shortcut: "⇧⌘R",
                perform: { workspace.refreshActiveRepositoryState() }
            ))
            items.append(PaletteAction(
                id: "fetch", title: "获取远程更新", subtitle: "git fetch --all --prune",
                icon: "arrow.clockwise", shortcut: "⌘R",
                perform: { appState.fetch() }
            ))
            items.append(PaletteAction(
                id: "pull", title: "拉取最新代码（\(appState.pullStrategy.shortLabel)）", subtitle: appState.pullStrategy.label,
                icon: "arrow.down.circle", shortcut: "⇧⌘P",
                perform: { appState.pull() }
            ))
            items.append(PaletteAction(
                id: "pull-rebase", title: "以 Rebase 方式拉取", subtitle: "git pull --rebase",
                icon: "arrow.down.circle", shortcut: nil,
                perform: {
                    appState.pullStrategy = .rebase
                    appState.pull(strategy: .rebase)
                }
            ))
            items.append(PaletteAction(
                id: "pull-merge", title: "以 Merge 方式拉取", subtitle: "git pull --no-rebase",
                icon: "arrow.down.circle", shortcut: nil,
                perform: {
                    appState.pullStrategy = .merge
                    appState.pull(strategy: .merge)
                }
            ))
            items.append(PaletteAction(
                id: "push", title: "推送当前分支", subtitle: "git push",
                icon: "arrow.up.circle", shortcut: "⌘P",
                perform: { appState.push() }
            ))
            items.append(PaletteAction(
                id: "push-force-lease", title: "安全强推当前分支…", subtitle: "git push --force-with-lease（带二次确认）",
                icon: "exclamationmark.arrow.circlepath", shortcut: nil,
                perform: { appState.pendingForcePush = true }
            ))
            items.append(PaletteAction(
                id: "stash", title: "贮藏当前改动", subtitle: "git stash push -u",
                icon: "tray.and.arrow.down", shortcut: "⌥⌘S",
                perform: { appState.stashChanges() }
            ))
            items.append(PaletteAction(
                id: "terminal", title: "在终端中打开仓库", subtitle: appState.currentRepo?.name ?? "",
                icon: "terminal", shortcut: nil,
                perform: { appState.openInTerminal() }
            ))
            items.append(PaletteAction(
                id: "finder", title: "在访达中显示仓库", subtitle: appState.currentRepo?.name ?? "",
                icon: "folder", shortcut: nil,
                perform: { appState.revealInFinder() }
            ))
        }

        items.append(PaletteAction(
            id: "open-repo", title: "在新标签页打开仓库…", subtitle: "支持多选目录同时以多标签页打开",
            icon: "folder.badge.plus", shortcut: "⌘O",
            perform: { workspace.openRepositoryDialog(inNewTab: true) }
        ))
        items.append(PaletteAction(
            id: "new-tab", title: "新建仓库标签页", subtitle: "开启新标签页以并行管理多个仓库",
            icon: "plus.rectangle.on.rectangle", shortcut: "⌘T",
            perform: { workspace.openNewEmptyTab() }
        ))
        items.append(PaletteAction(
            id: "clone-repo", title: "克隆远程仓库…", subtitle: "从 HTTPS 或 SSH 地址克隆到本地并打开",
            icon: "arrow.down.to.line", shortcut: "⇧⌘O",
            perform: { appState.isCloneSheetOpen = true }
        ))

        items.append(PaletteAction(
            id: "check-updates",
            title: "检查更新",
            subtitle: "当前版本 v\(appState.updater.currentVersion)",
            icon: "sparkles",
            shortcut: nil,
            perform: { appState.updater.checkForUpdates(userInitiated: true) }
        ))

        items.append(PaletteAction(
            id: "font-increase", title: "增大字体", subtitle: "当前 \(workspace.fontScalePercent)%，放大代码、图谱与列表文字",
            icon: "textformat.size.larger", shortcut: "⌘+",
            perform: { workspace.increaseFontSize() }
        ))
        items.append(PaletteAction(
            id: "font-decrease", title: "减小字体", subtitle: "当前 \(workspace.fontScalePercent)%",
            icon: "textformat.size.smaller", shortcut: "⌘-",
            perform: { workspace.decreaseFontSize() }
        ))
        items.append(PaletteAction(
            id: "font-reset", title: "恢复默认字体大小 (100%)", subtitle: "重置全局缩放比例为 100%",
            icon: "textformat.size", shortcut: "⌘0",
            perform: { workspace.resetFontSize() }
        ))

        items.append(PaletteAction(
            id: "theme-dark", title: "外观：曜石黑", subtitle: "深邃极简暗色主题",
            icon: "moon.fill", shortcut: nil,
            perform: { appState.appearance = .dark }
        ))
        items.append(PaletteAction(
            id: "theme-light", title: "外观：雪花白", subtitle: "清透高对比浅色主题",
            icon: "sun.max.fill", shortcut: nil,
            perform: { appState.appearance = .light }
        ))

        // Worktrees for instant opening/switching
        for wt in appState.worktrees where !wt.isCurrent && !wt.isBare && !wt.isPrunable {
            let branchDesc = wt.branchName ?? (wt.isDetached ? "分离 HEAD (\(wt.shortHash))" : "Worktree")
            items.append(PaletteAction(
                id: "worktree-\(wt.path)",
                title: "打开 Worktree：\(wt.displayName)",
                subtitle: "\(branchDesc) · \(wt.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))",
                icon: "square.on.square",
                shortcut: nil,
                perform: { appState.openWorktree(wt, inNewTab: true) }
            ))
        }

        // Branches for instant checkout
        for branch in appState.branches where !branch.isCurrent {
            items.append(PaletteAction(
                id: "branch-\(branch.fullName)",
                title: "切换分支：\(branch.name)",
                subtitle: branch.isRemote ? "远程分支" : "本地分支",
                icon: branch.isRemote ? "cloud" : "arrow.triangle.branch",
                shortcut: nil,
                perform: { appState.checkoutBranch(branch) }
            ))
        }

        // Open repo tabs for instant switching
        for tab in workspace.tabs where tab.id != workspace.activeTabID && tab.currentRepo != nil {
            if tab.currentRepo != nil {
                items.append(PaletteAction(
                    id: "open-tab-\(tab.id.uuidString)",
                    title: "切换已打开标签页：\(tab.displayRepoTitle)",
                    subtitle: "当前分支 \(tab.status.branchName.isEmpty ? "HEAD" : tab.status.branchName) · \(tab.status.totalChanges) 处变更",
                    icon: "macwindow",
                    shortcut: nil,
                    perform: { workspace.selectTab(tab) }
                ))
            }
        }

        // Recent repositories for instant opening in new tab
        for repo in workspace.recentRepos where !workspace.tabs.contains(where: { $0.currentRepo?.path == repo.path }) {
            items.append(PaletteAction(
                id: "repo-\(repo.path)",
                title: "在新标签页打开仓库：\(repo.name)",
                subtitle: repo.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"),
                icon: "folder",
                shortcut: nil,
                perform: { workspace.openRepository(at: repo.url, inNewTab: true) }
            ))
        }

        return items
    }

    private var filteredActions: [PaletteAction] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return allActions }

        var prefixTitleMatches: [PaletteAction] = []
        var titleMatches: [PaletteAction] = []
        var subtitleMatches: [PaletteAction] = []

        for action in allActions {
            let lowerTitle = action.title.lowercased()
            if lowerTitle.hasPrefix(q) {
                prefixTitleMatches.append(action)
            } else if lowerTitle.contains(q) {
                titleMatches.append(action)
            } else if action.subtitle.lowercased().contains(q) {
                subtitleMatches.append(action)
            }
        }
        return prefixTitleMatches + titleMatches + subtitleMatches
    }

    var body: some View {
        let actions = filteredActions
        let clampedIndex = actions.isEmpty ? 0 : min(max(selectedIndex, 0), actions.count - 1)
        let activeID = actions.indices.contains(clampedIndex) ? actions[clampedIndex].id : nil

        ZStack(alignment: .top) {
            Color.black.opacity(0.38)
                .ignoresSafeArea()
                .onTapGesture { close() }

            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(VeinTheme.accent)

                    TextField("输入命令、分支名或仓库名…", text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 14))
                        .foregroundColor(VeinTheme.textPrimary)
                        .focused($isSearchFocused)
                        .onChange(of: query) { _, _ in
                            selectedIndex = 0
                            scrollRequestID += 1
                        }
                        .onSubmit {
                            runSelected()
                        }

                    Text("ESC")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundColor(VeinTheme.textMuted)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(VeinTheme.canvas)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 13)

                Rectangle().fill(VeinTheme.hairline).frame(height: 1)

                ScrollViewReader { proxy in
                    ScrollView {
                        if actions.isEmpty {
                            VStack(spacing: 6) {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 18, weight: .light))
                                    .foregroundColor(VeinTheme.textMuted)
                                Text("未找到匹配的命令、分支或仓库")
                                    .font(.system(size: 12))
                                    .foregroundColor(VeinTheme.textMuted)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 36)
                        } else {
                            LazyVStack(spacing: 2) {
                                ForEach(Array(actions.enumerated()), id: \.element.id) { idx, item in
                                    let isSelected = item.id == activeID
                                    Button {
                                        execute(item)
                                    } label: {
                                        HStack(spacing: 10) {
                                            Image(systemName: item.icon)
                                                .font(.system(size: 12.5))
                                                .foregroundColor(isSelected ? VeinTheme.accent : VeinTheme.textSecondary)
                                                .frame(width: 20)

                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(item.title)
                                                    .font(.system(size: 12.6, weight: .medium))
                                                    .foregroundColor(VeinTheme.textPrimary)
                                                Text(item.subtitle)
                                                    .font(.system(size: 10.6))
                                                    .foregroundColor(VeinTheme.textMuted)
                                                    .lineLimit(1)
                                            }

                                            Spacer()

                                            if let shortcut = item.shortcut {
                                                Text(shortcut)
                                                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                                    .foregroundColor(VeinTheme.textMuted)
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(VeinTheme.canvas)
                                                    .clipShape(RoundedRectangle(cornerRadius: 4.5))
                                            }
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 7.5)
                                        .background(isSelected ? VeinTheme.selectedRow : Color.clear)
                                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .id(item.id)
                                    .onHover { hovering in
                                        // Mouse hover highlights row without fighting ScrollView position
                                        if hovering && selectedIndex != idx {
                                            selectedIndex = idx
                                        }
                                    }
                                }
                            }
                            .padding(6)
                        }
                    }
                    .frame(maxHeight: 330)
                    .onChange(of: scrollRequestID) { _, _ in
                        // Only programmatically scroll when navigating via keyboard or search reset
                        let currentActions = filteredActions
                        guard !currentActions.isEmpty else { return }
                        let idx = min(max(selectedIndex, 0), currentActions.count - 1)
                        proxy.scrollTo(currentActions[idx].id)
                    }
                }
            }
            .frame(width: 520)
            .background(VeinTheme.elevated)
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .stroke(VeinTheme.hairline, lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.45), radius: 32, y: 14)
            .padding(.top, 84)
            .onKeyPress(.downArrow) {
                let currentActions = filteredActions
                if !currentActions.isEmpty {
                    selectedIndex = (clampedIndex + 1) % currentActions.count
                    scrollRequestID += 1
                }
                return .handled
            }
            .onKeyPress(.upArrow) {
                let currentActions = filteredActions
                if !currentActions.isEmpty {
                    selectedIndex = (clampedIndex - 1 + currentActions.count) % currentActions.count
                    scrollRequestID += 1
                }
                return .handled
            }
            .onKeyPress(.escape) {
                close()
                return .handled
            }
        }
        .onAppear {
            selectedIndex = 0
            isSearchFocused = true
        }
    }

    private func runSelected() {
        let items = filteredActions
        guard selectedIndex >= 0 && selectedIndex < items.count else { return }
        execute(items[selectedIndex])
    }

    private func execute(_ item: PaletteAction) {
        close()
        item.perform()
    }

    private func close() {
        withAnimation(.easeOut(duration: 0.12)) {
            appState.isCommandPaletteOpen = false
        }
    }
}
