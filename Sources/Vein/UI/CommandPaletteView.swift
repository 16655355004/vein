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
                    perform: { appState.abortRepoOperation() }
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
                id: "new-branch", title: "新建分支…", subtitle: "从当前位置创建并切换分支",
                icon: "arrow.triangle.branch", shortcut: "⌘B",
                perform: {
                    appState.newBranchStartPoint = nil
                    appState.isNewBranchSheetOpen = true
                }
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
            id: "open-repo", title: "打开仓库…", subtitle: "浏览并选择一个本地 Git 文件夹",
            icon: "folder.badge.plus", shortcut: "⌘O",
            perform: { appState.openRepositoryDialog() }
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
            id: "theme-dark", title: "外观：曜石黑", subtitle: "深邃极简暗色主题",
            icon: "moon.fill", shortcut: nil,
            perform: { appState.appearance = .dark }
        ))
        items.append(PaletteAction(
            id: "theme-light", title: "外观：雪花白", subtitle: "清透高对比浅色主题",
            icon: "sun.max.fill", shortcut: nil,
            perform: { appState.appearance = .light }
        ))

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

        // Recent repositories for instant switching
        for repo in appState.recentRepos where repo.path != appState.currentRepo?.path {
            items.append(PaletteAction(
                id: "repo-\(repo.path)",
                title: "切换仓库：\(repo.name)",
                subtitle: repo.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"),
                icon: "folder",
                shortcut: nil,
                perform: { appState.openRepository(at: repo.url) }
            ))
        }

        return items
    }

    private var filteredActions: [PaletteAction] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return allActions }
        return allActions.filter {
            $0.title.lowercased().contains(q) || $0.subtitle.lowercased().contains(q)
        }
    }

    var body: some View {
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
                        LazyVStack(spacing: 2) {
                            ForEach(Array(filteredActions.enumerated()), id: \.element.id) { idx, item in
                                let isSelected = idx == selectedIndex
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
                                .id(idx)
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
                    .frame(maxHeight: 330)
                    .onChange(of: scrollRequestID) { _, _ in
                        // Only programmatically scroll when navigating via keyboard or search reset
                        proxy.scrollTo(selectedIndex)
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
                if !filteredActions.isEmpty {
                    selectedIndex = (selectedIndex + 1) % filteredActions.count
                    scrollRequestID += 1
                }
                return .handled
            }
            .onKeyPress(.upArrow) {
                if !filteredActions.isEmpty {
                    selectedIndex = (selectedIndex - 1 + filteredActions.count) % filteredActions.count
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
