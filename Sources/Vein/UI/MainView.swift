import SwiftUI
import UniformTypeIdentifiers

struct MainView: View {
    @EnvironmentObject var workspace: WorkspaceManager

    var body: some View {
        ActiveWorkspaceView(appState: workspace.activeState)
            .environmentObject(workspace.activeState)
    }
}

private struct ActiveWorkspaceView: View {
    @EnvironmentObject var workspace: WorkspaceManager
    @ObservedObject var appState: AppState
    @State private var isDropTargeted = false

    private var shouldShowTabBar: Bool {
        workspace.tabs.count > 1 || workspace.tabs.contains(where: { $0.currentRepo != nil })
    }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                UnifiedHeaderBar()

                if shouldShowTabBar {
                    Rectangle()
                        .fill(VeinTheme.hairline)
                        .frame(height: 1)
                    RepoTabStripBar()
                }

                Rectangle()
                    .fill(VeinTheme.hairline)
                    .frame(height: 1)

                if appState.currentRepo != nil {
                    if workspace.showRepoSidebar {
                        HSplitView {
                            VStack(spacing: 0) {
                                PaneFocusIndicatorBar(isActive: appState.activePane == .sidebar)
                                RepoSidebarView()
                            }
                            .frame(minWidth: 190, idealWidth: 224, maxWidth: 320)
                            .simultaneousGesture(TapGesture().onEnded { appState.activePane = .sidebar })

                            mainTabContent
                                .frame(minWidth: 640, maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        mainTabContent
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }

                    Rectangle()
                        .fill(VeinTheme.hairline)
                        .frame(height: 1)
                    WorkspaceStatusBar()
                } else {
                    WelcomeEmptyView()
                }
            }
            .background(VeinTheme.canvas)

            // Floating Raycast-style Command Palette (⌘K)
            if appState.isCommandPaletteOpen {
                CommandPaletteOverlay()
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
                    .zIndex(50)
            }

            // Live Operation Activity Pill / Minimalist Floating Toast
            if let op = appState.activeOperation, appState.mergeBranchRequest == nil {
                VStack {
                    Spacer()
                    FloatingActivityPill(operation: op)
                        .padding(.bottom, 34)
                }
                .allowsHitTesting(false)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(61)
            } else if let toast = appState.toast {
                VStack {
                    Spacer()
                    HStack(spacing: 8) {
                        Circle()
                            .fill(toast.isError ? VeinTheme.delText : VeinTheme.addText)
                            .frame(width: 6, height: 6)
                        Text(toast.text)
                            .font(.system(size: 11.8, weight: .medium))
                            .foregroundColor(VeinTheme.textPrimary)
                            .lineLimit(2)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(VeinTheme.elevated)
                    .clipShape(Capsule())
                    .overlay(
                        Capsule()
                            .stroke(VeinTheme.hairline, lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(0.28), radius: 14, y: 6)
                    .padding(.bottom, 34)
                }
                .allowsHitTesting(false)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(60)
            }

            // Drag & drop highlight overlay
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(VeinTheme.accent, style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
                    .background(VeinTheme.accent.opacity(0.06))
                    .padding(10)
                    .allowsHitTesting(false)
                    .zIndex(70)
            }
        }
        .ignoresSafeArea(.all, edges: .top)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
        .sheet(isPresented: $appState.isNewBranchSheetOpen) {
            NewBranchSheet()
                .environmentObject(appState)
        }
        .sheet(isPresented: $appState.isNewWorktreeSheetOpen) {
            NewWorktreeSheet()
                .environmentObject(appState)
        }
        .sheet(item: $appState.worktreePendingMove) { wt in
            MoveWorktreeSheet(worktree: wt)
                .environmentObject(appState)
        }
        .sheet(item: $appState.mergeBranchRequest) { req in
            MergeIntoBranchSheet(request: req)
                .environmentObject(appState)
        }
        .sheet(isPresented: $appState.isCloneSheetOpen) {
            CloneRepositorySheet()
                .environmentObject(appState)
        }
        .sheet(isPresented: $appState.isNewTagSheetOpen) {
            NewTagSheet()
                .environmentObject(appState)
        }
        .sheet(isPresented: Binding(
            get: { appState.stashPreview != nil },
            set: { if !$0 { appState.stashPreview = nil } }
        )) {
            StashPreviewSheet()
                .environmentObject(appState)
        }
        .sheet(isPresented: $appState.isAIReviewSheetOpen) {
            AIReviewSheet()
                .environmentObject(appState)
                .environmentObject(appState.aiCommit)
        }
        .sheet(isPresented: $appState.isUpdateNotesSheetOpen) {
            UpdateReleaseNotesSheet()
                .environmentObject(appState)
                .environmentObject(appState.updater)
        }
        .sheet(isPresented: $appState.isAISettingsSheetOpen) {
            AISettingsSheet()
                .environmentObject(appState)
                .environmentObject(appState.aiCommit)
        }
        .confirmationDialog(
            "确认硬重置到 \(appState.pendingHardResetCommit?.shortHash ?? "")？",
            isPresented: Binding(
                get: { appState.pendingHardResetCommit != nil },
                set: { if !$0 { appState.pendingHardResetCommit = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let commit = appState.pendingHardResetCommit {
                Button("确认硬重置 (Hard)", role: .destructive) {
                    appState.executeReset(to: commit, mode: .hard)
                }
            }
            Button("取消", role: .cancel) {
                appState.pendingHardResetCommit = nil
            }
        } message: {
            if let commit = appState.pendingHardResetCommit {
                Text("将把当前分支回退到 \(commit.shortHash)（\(commit.subject)），并永久丢弃工作区与暂存区所有未提交修改。")
            }
        }
        .confirmationDialog(
            "确认安全强推分支 \(appState.status.branchName)？",
            isPresented: $appState.pendingForcePush,
            titleVisibility: .visible
        ) {
            Button("确认安全强推 (--force-with-lease)", role: .destructive) {
                appState.pendingForcePush = false
                appState.push(forceWithLease: true)
            }
            Button("取消", role: .cancel) {
                appState.pendingForcePush = false
            }
        } message: {
            Text("将使用 git push --force-with-lease 覆盖远程分支历史（若远程存在他人新提交会自动保护拒绝）。常用于 Amend 或 Rebase 后同步。")
        }
        .confirmationDialog(
            "确认放弃 \(appState.filePendingDiscard?.fileName ?? "") 的改动？",
            isPresented: Binding(
                get: { appState.filePendingDiscard != nil },
                set: { if !$0 { appState.filePendingDiscard = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let file = appState.filePendingDiscard {
                Button(file.kind == .untracked ? "移到废纸篓" : "放弃改动", role: .destructive) {
                    appState.executeDiscard(file)
                }
            }
            Button("取消", role: .cancel) {
                appState.filePendingDiscard = nil
            }
        } message: {
            if let file = appState.filePendingDiscard {
                Text(file.kind == .untracked
                     ? "该未跟踪文件将被移至废纸篓。"
                     : "将永久还原 \(file.path) 中未暂存的修改。")
            }
        }
        .confirmationDialog(
            "确认移除 Worktree「\(appState.worktreePendingRemoval?.displayName ?? "")」？",
            isPresented: Binding(
                get: { appState.worktreePendingRemoval != nil },
                set: { if !$0 { appState.worktreePendingRemoval = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let wt = appState.worktreePendingRemoval {
                if !wt.isLocked {
                    Button("移除 Worktree", role: .destructive) {
                        appState.executeRemoveWorktree(wt, force: false)
                    }
                }
                Button(wt.isLocked ? "强制移除（忽略锁定与未提交改动）" : "强制移除 (--force)", role: .destructive) {
                    appState.executeRemoveWorktree(wt, force: true)
                }
            }
            Button("取消", role: .cancel) {
                appState.worktreePendingRemoval = nil
            }
        } message: {
            if let wt = appState.worktreePendingRemoval {
                Text(wt.isLocked
                     ? "该 Worktree 处于锁定状态（\(wt.path)），需强制移除或先解锁。分支引用本身不会被删除。"
                     : "将删除工作目录 \(wt.path) 并解除 Worktree 关联，分支与提交历史会保留。")
            }
        }
        .confirmationDialog(
            appState.pendingDestructiveAction?.title ?? "确认操作？",
            isPresented: Binding(
                get: { appState.pendingDestructiveAction != nil },
                set: { if !$0 { appState.pendingDestructiveAction = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let action = appState.pendingDestructiveAction {
                Button(action.confirmButtonTitle, role: .destructive) {
                    appState.executePendingDestructiveAction()
                }
            }
            Button("取消", role: .cancel) {
                appState.pendingDestructiveAction = nil
            }
        } message: {
            if let action = appState.pendingDestructiveAction {
                Text(action.message)
            }
        }
        .confirmationDialog(
            appState.pendingCloudAIConsent?.title ?? "确认使用云端 AI？",
            isPresented: Binding(
                get: { appState.pendingCloudAIConsent != nil },
                set: { if !$0 { appState.pendingCloudAIConsent = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let action = appState.pendingCloudAIConsent {
                Button(action.confirmButtonTitle) {
                    appState.confirmCloudAIConsent()
                }
            }
            Button("前往 AI 设置…") {
                appState.pendingCloudAIConsent = nil
                appState.openAISettings()
            }
            Button("取消", role: .cancel) {
                appState.pendingCloudAIConsent = nil
            }
        } message: {
            Text("当前接口为云端地址（\(appState.aiCommit.config.baseURL)），本次操作将发送工作区变更摘要与代码片段。Vein 默认已开启敏感文件过滤与密钥脱敏；如需完全离线，可在 AI 设置中切换至本地 Ollama。")
        }
    }

    @ViewBuilder
    private var mainTabContent: some View {
        switch appState.activeTab {
        case .changes:
            ChangesView()
        case .history:
            HistoryView()
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        let matching = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !matching.isEmpty else { return false }
        for provider in matching {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                guard let data = item as? Data,
                      let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
                Task { @MainActor in
                    workspace.openRepository(at: url, inNewTab: true)
                }
            }
        }
        return true
    }
}

// MARK: - Multi-Repository Tab Strip Bar (30pt)

private struct RepoTabStripBar: View {
    @EnvironmentObject var workspace: WorkspaceManager

    var body: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(workspace.tabs) { tab in
                        RepoTabChip(
                            tab: tab,
                            isActive: tab.id == workspace.activeTabID,
                            canClose: workspace.tabs.count > 1 || tab.currentRepo != nil
                        )
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
            }

            Rectangle()
                .fill(VeinTheme.hairline)
                .frame(width: 1, height: 16)

            Button {
                workspace.openRepositoryDialog(inNewTab: true)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(VeinTheme.textSecondary)
                    .frame(width: 28, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("在新标签页打开仓库 (⌘O)")
            .padding(.horizontal, 4)
        }
        .frame(height: 30)
        .background(VeinTheme.sidebar)
    }
}

private struct RepoTabChip: View {
    @EnvironmentObject var workspace: WorkspaceManager
    @ObservedObject var tab: AppState
    let isActive: Bool
    let canClose: Bool
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 6) {
            if let op = tab.activeOperation {
                VeinSpinnerRing(color: op.kind.tintColor, size: 9.5, lineWidth: 1.5)
                    .frame(width: 11, height: 11)
            } else {
                Image(systemName: tab.currentRepo == nil ? "plus.square.dashed" : (tab.isLinkedWorktree ? "square.on.square" : "folder.fill"))
                    .font(.system(size: 9.5))
                    .foregroundColor(isActive ? VeinTheme.accent : VeinTheme.textMuted)
            }

            Text(tab.currentRepo == nil ? "新标签页" : tab.displayRepoTitle)
                .font(.system(size: 11.2, weight: isActive ? .semibold : .medium))
                .foregroundColor(isActive ? VeinTheme.textPrimary : VeinTheme.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)

            if tab.currentRepo != nil && !tab.isLinkedWorktree && !tab.status.branchName.isEmpty {
                Text(tab.status.branchName)
                    .font(.system(size: 9.8, design: .monospaced))
                    .foregroundColor(VeinTheme.textMuted)
                    .lineLimit(1)
            }

            if tab.status.totalChanges > 0 {
                Text("\(tab.status.totalChanges)")
                    .font(.system(size: 9.2, weight: .semibold).monospacedDigit())
                    .foregroundColor(isActive ? VeinTheme.accent : VeinTheme.textSecondary)
                    .padding(.horizontal, 4.5)
                    .padding(.vertical, 0.5)
                    .background(isActive ? VeinTheme.accent.opacity(0.16) : VeinTheme.hover)
                    .clipShape(Capsule())
            }

            if canClose && (isHovered || isActive) {
                Button {
                    workspace.closeTab(tab)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundColor(VeinTheme.textMuted)
                        .frame(width: 14, height: 14)
                        .background(isHovered ? VeinTheme.hover : Color.clear)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .help("关闭标签页 (⌘W)")
            }
        }
        .padding(.horizontal, 9)
        .frame(height: 23)
        .background(isActive ? VeinTheme.canvas : (isHovered ? VeinTheme.hover : Color.clear))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(isActive ? VeinTheme.hairline : Color.clear, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture {
            workspace.selectTab(tab)
        }
        .contextMenu {
            Button("在新标签页打开仓库…") {
                workspace.openRepositoryDialog(inNewTab: true)
            }
            if tab.currentRepo != nil {
                Button("新建 Worktree…") {
                    workspace.selectTab(tab)
                    tab.openNewWorktreeSheet()
                }
                Divider()
                Button("在访达中显示") { tab.revealInFinder() }
                Button("在终端中打开") { tab.openInTerminal() }
            }
            if canClose {
                Divider()
                Button("关闭标签页") { workspace.closeTab(tab) }
            }
        }
    }
}

// MARK: - Whisper-Thin Unified Header Bar (44pt)

private struct UnifiedHeaderBar: View {
    @EnvironmentObject var workspace: WorkspaceManager
    @EnvironmentObject var appState: AppState
    @State private var isDisplayPopoverOpen = false

    private var showHeaderTabPill: Bool {
        appState.currentRepo != nil && !workspace.showRepoSidebar
    }

    var body: some View {
        ZStack {
            // Subtle drag area for moving the borderless window
            WindowDragRegion()

            HStack(spacing: 10) {
                // Left Region: Traffic lights + Sidebar toggle + Repo & Branch pills
                // With 变更/历史 moved into the left sidebar by default, the header has wide
                // breathing room for long Worktree and branch names.
                HStack(spacing: 8) {
                    // Leave clean breathing room for macOS traffic lights
                    Spacer().frame(width: 72)

                    // Collapsible Fork-style Sidebar Toggle
                    if appState.currentRepo != nil {
                        HeaderIconButton(
                            icon: "sidebar.left",
                            helpText: workspace.showRepoSidebar ? "隐藏分支侧栏 (⌘\\)" : "显示分支侧栏 (⌘\\)"
                        ) {
                            withAnimation(.easeOut(duration: 0.16)) {
                                workspace.showRepoSidebar.toggle()
                            }
                        }
                        .fixedSize()
                    }

                    // Repo Switcher Pill
                    Button {
                        appState.isRepoPopoverOpen.toggle()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: appState.isLinkedWorktree ? "square.on.square" : "folder")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(appState.isLinkedWorktree ? VeinTheme.accent : VeinTheme.textSecondary)
                                .fixedSize()
                            Text(appState.currentRepo != nil ? appState.displayRepoTitle : "打开仓库")
                                .font(.system(size: 12.2, weight: .semibold))
                                .foregroundColor(VeinTheme.textPrimary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundColor(VeinTheme.textMuted)
                                .fixedSize()
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(VeinTheme.elevated.opacity(0.85))
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(VeinTheme.hairline, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .help(appState.currentRepo != nil ? appState.displayRepoTitle : "打开仓库")
                    .popover(isPresented: $appState.isRepoPopoverOpen, arrowEdge: .bottom) {
                        RepoSwitcherPopover()
                            .environmentObject(appState)
                            .environmentObject(workspace)
                    }

                    // Branch & Stash Pill
                    if appState.currentRepo != nil {
                        let branchDisplay = appState.status.branchName.isEmpty ? "HEAD" : appState.status.branchName
                        let branchOp = appState.activeOperation.flatMap { op in
                            op.involvedBranchNames.contains(appState.status.branchName) ? op : nil
                        }
                        Button {
                            appState.isBranchPopoverOpen.toggle()
                        } label: {
                            HStack(spacing: 6) {
                                if let branchOp {
                                    VeinSpinnerRing(color: branchOp.kind.tintColor, size: 11, lineWidth: 1.6)
                                        .fixedSize()
                                } else {
                                    Image(systemName: "arrow.triangle.branch")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundColor(VeinTheme.accent)
                                        .fixedSize()
                                }
                                Text(branchDisplay)
                                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                                    .foregroundColor(VeinTheme.textPrimary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)

                                if appState.status.ahead > 0 || appState.status.behind > 0 {
                                    HStack(spacing: 3) {
                                        if appState.status.ahead > 0 {
                                            Text("↑\(appState.status.ahead)")
                                                .foregroundColor(VeinTheme.addText)
                                        }
                                        if appState.status.behind > 0 {
                                            Text("↓\(appState.status.behind)")
                                                .foregroundColor(VeinTheme.modText)
                                        }
                                    }
                                    .font(.system(size: 10.2, weight: .semibold).monospacedDigit())
                                    .fixedSize()
                                }

                                if let stateBadge = appState.status.repoState.badgeText {
                                    Text(stateBadge)
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundColor(VeinTheme.delText)
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 1)
                                        .background(VeinTheme.delText.opacity(0.15))
                                        .clipShape(RoundedRectangle(cornerRadius: 3))
                                        .fixedSize()
                                }
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(branchOp != nil ? branchOp!.kind.tintColor.opacity(0.10) : VeinTheme.elevated.opacity(0.85))
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .stroke(branchOp != nil ? branchOp!.kind.tintColor.opacity(0.38) : VeinTheme.hairline, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .help("当前分支：\(branchDisplay)")
                        .popover(isPresented: $appState.isBranchPopoverOpen, arrowEdge: .bottom) {
                            BranchAndStashPopover()
                                .environmentObject(appState)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Fallback Centered Tab Pill (only shown when the left sidebar is hidden via ⌘\)
                if showHeaderTabPill {
                    HStack(spacing: 2) {
                        ForEach(AppTab.allCases) { tab in
                            let active = appState.activeTab == tab
                            Button {
                                appState.activeTab = tab
                            } label: {
                                HStack(spacing: 5) {
                                    Text(tab.title)
                                        .font(.system(size: 11.8, weight: active ? .semibold : .medium))
                                        .foregroundColor(active ? VeinTheme.textPrimary : VeinTheme.textSecondary)

                                    if tab == .changes && appState.status.totalChanges > 0 {
                                        Text("\(appState.status.totalChanges)")
                                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                            .foregroundColor(active ? VeinTheme.accent : VeinTheme.textMuted)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(active ? VeinTheme.accent.opacity(0.16) : VeinTheme.hover)
                                            .clipShape(Capsule())
                                    }
                                }
                                .padding(.horizontal, 11)
                                .padding(.vertical, 4.5)
                                .background(active ? VeinTheme.elevated : Color.clear)
                                .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(2.5)
                    .background(VeinTheme.sidebar)
                    .clipShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                            .stroke(VeinTheme.hairline, lineWidth: 1)
                    )
                    .fixedSize()
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }

                // Right Region: Update Pill + Action Icons
                HStack(spacing: 8) {
                    // 仅在有新版本/下载/校验/待重启时出现的极简更新胶囊，平时完全隐藏保持零噪音
                    UpdateStatusPill()

                    // P1-1: Fork 风格分组高频操作栏（同步组 | 工作流组 | 工作区组 | 工具组）
                    if appState.currentRepo != nil {
                        let activeKind = appState.activeOperation?.kind
                        let isPullingNow = activeKind == .pull || activeKind == .fastForward || activeKind == .batchUpdate
                        let isPushingNow = activeKind == .push || activeKind == .forcePush
                        let isFetchingNow = activeKind == .fetch || (appState.isSyncing && !isPullingNow && !isPushingNow)
                        let showLabels = !showHeaderTabPill

                        HStack(spacing: 3) {
                            // 1. 同步组：获取 / 拉取 / 推送
                            HeaderIconButton(
                                icon: "arrow.clockwise",
                                label: showLabels ? "获取" : nil,
                                isSpinning: isFetchingNow,
                                activeKind: isFetchingNow ? .fetch : nil,
                                helpText: "获取远程更新 (⌘R)"
                            ) {
                                appState.fetch()
                            }

                            HeaderIconButton(
                                icon: "arrow.down",
                                label: showLabels ? "拉取" : nil,
                                badge: appState.status.behind > 0 ? "\(appState.status.behind)" : nil,
                                activeKind: isPullingNow ? (activeKind ?? .pull) : nil,
                                helpText: "拉取（\(appState.pullStrategy.shortLabel)，⇧⌘P，右键可切换拉取策略）"
                            ) {
                                appState.pull()
                            }
                            .contextMenu {
                                ForEach(PullStrategy.allCases) { strategy in
                                    Button {
                                        appState.pullStrategy = strategy
                                        appState.pull(strategy: strategy)
                                    } label: {
                                        if appState.pullStrategy == strategy {
                                            Label("以 \(strategy.label) 拉取", systemImage: "checkmark")
                                        } else {
                                            Text("以 \(strategy.label) 拉取")
                                        }
                                    }
                                }
                                Divider()
                                Button("快进更新所有落后分支（不切分支）") {
                                    appState.updateAllBehindBranches()
                                }
                            }

                            HeaderIconButton(
                                icon: "arrow.up",
                                label: showLabels ? "推送" : nil,
                                badge: appState.status.ahead > 0 ? "\(appState.status.ahead)" : nil,
                                activeKind: isPushingNow ? (activeKind ?? .push) : nil,
                                helpText: "推送 (⌘P，右键可安全强推)"
                            ) {
                                appState.push()
                            }
                            .contextMenu {
                                Button("普通推送 (git push)") {
                                    appState.push(forceWithLease: false)
                                }
                                Divider()
                                Button("安全强推 (--force-with-lease)…", role: .destructive) {
                                    appState.pendingForcePush = true
                                }
                            }

                            headerGroupDivider

                            // 2. 工作流组：贮藏 / 新建分支
                            HeaderIconButton(
                                icon: "tray.and.arrow.down",
                                label: showLabels ? "贮藏" : nil,
                                isDisabled: !appState.status.hasChanges,
                                helpText: appState.status.hasChanges ? "贮藏当前所有改动 (⌥⌘S)" : "当前工作区没有可贮藏的改动"
                            ) {
                                appState.stashChanges()
                            }

                            HeaderIconButton(
                                icon: "arrow.triangle.branch",
                                label: showLabels ? "分支" : nil,
                                helpText: "新建分支 (⌘B)"
                            ) {
                                appState.newBranchStartPoint = nil
                                appState.isNewBranchSheetOpen = true
                            }

                            headerGroupDivider

                            // 3. 工作区组：终端 / 访达
                            HeaderIconButton(
                                icon: "terminal",
                                label: showLabels ? "终端" : nil,
                                helpText: "在终端中打开当前仓库"
                            ) {
                                appState.openInTerminal()
                            }

                            HeaderIconButton(
                                icon: "folder",
                                label: showLabels ? "访达" : nil,
                                helpText: "在访达中显示当前仓库"
                            ) {
                                appState.revealInFinder()
                            }

                            headerGroupDivider

                            // 4. 工具组：外观与字体 / 命令面板
                            Button {
                                isDisplayPopoverOpen.toggle()
                            } label: {
                                HStack(spacing: 3) {
                                    Text("Aa")
                                        .font(.system(size: 11, weight: .semibold))
                                    if workspace.fontScalePercent != 100 {
                                        Text("\(workspace.fontScalePercent)%")
                                            .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                                            .foregroundColor(VeinTheme.accent)
                                    }
                                }
                                .foregroundColor(workspace.fontScalePercent != 100 ? VeinTheme.textPrimary : VeinTheme.textSecondary)
                                .padding(.horizontal, 7)
                                .frame(height: 24)
                                .background(VeinTheme.elevated.opacity(0.85))
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .stroke(workspace.fontScalePercent != 100 ? VeinTheme.accent.opacity(0.35) : VeinTheme.hairline, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                            .help("调节字体大小与外观（⌘+ / ⌘- / ⌘0）")
                            .popover(isPresented: $isDisplayPopoverOpen, arrowEdge: .bottom) {
                                DisplaySettingsPopover()
                                    .environmentObject(workspace)
                                    .environmentObject(appState)
                            }

                            Button {
                                withAnimation(.easeOut(duration: 0.14)) {
                                    appState.isCommandPaletteOpen.toggle()
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "command")
                                        .font(.system(size: 10, weight: .medium))
                                    Text("K")
                                        .font(.system(size: 10.5, weight: .semibold))
                                }
                                .foregroundColor(VeinTheme.textSecondary)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 4.5)
                                .background(VeinTheme.elevated.opacity(0.85))
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .stroke(VeinTheme.hairline, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                            .help("命令面板 (⌘K)")
                        }
                        .fixedSize()
                    }
                }
                .frame(maxWidth: showHeaderTabPill ? .infinity : nil, alignment: .trailing)
            }
            .padding(.trailing, 14)
        }
        .frame(height: 44)
        .background(VeinTheme.canvas)
    }

    private var headerGroupDivider: some View {
        Rectangle()
            .fill(VeinTheme.hairline)
            .frame(width: 1, height: 15)
            .padding(.horizontal, 3)
    }
}

private struct DisplaySettingsPopover: View {
    @EnvironmentObject var workspace: WorkspaceManager
    @EnvironmentObject var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("字体大小")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(VeinTheme.textPrimary)
                Spacer()
                Text("\(workspace.fontScalePercent)%")
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundColor(VeinTheme.accent)
            }

            HStack(spacing: 8) {
                Button {
                    workspace.decreaseFontSize(showToast: false)
                } label: {
                    Text("A-")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(VeinTheme.textPrimary)
                        .frame(width: 30, height: 24)
                        .background(VeinTheme.elevated)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(VeinTheme.hairline, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(workspace.fontScale <= WorkspaceManager.minFontScale + 0.001)

                Slider(
                    value: Binding(
                        get: { Double(workspace.fontScale) },
                        set: { workspace.setFontScale(CGFloat($0)) }
                    ),
                    in: Double(WorkspaceManager.minFontScale)...Double(WorkspaceManager.maxFontScale),
                    step: Double(WorkspaceManager.fontScaleStep)
                )
                .controlSize(.small)

                Button {
                    workspace.increaseFontSize(showToast: false)
                } label: {
                    Text("A+")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(VeinTheme.textPrimary)
                        .frame(width: 30, height: 24)
                        .background(VeinTheme.elevated)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(VeinTheme.hairline, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(workspace.fontScale >= WorkspaceManager.maxFontScale - 0.001)
            }

            // 快捷档位胶囊
            HStack(spacing: 5) {
                ForEach(FontScalePreset.presets) { preset in
                    let active = abs(workspace.fontScale - preset.scale) < 0.025
                    Button {
                        workspace.setFontScale(preset.scale)
                    } label: {
                        Text(preset.label)
                            .font(.system(size: 10.6, weight: active ? .semibold : .medium))
                            .foregroundColor(active ? VeinTheme.accent : VeinTheme.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4.5)
                            .background(active ? VeinTheme.accent.opacity(0.15) : VeinTheme.elevated)
                            .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                    .stroke(active ? VeinTheme.accent.opacity(0.38) : VeinTheme.hairline, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            Text("快捷键：⌘+ 增大 · ⌘- 减小 · ⌘0 恢复默认")
                .font(.system(size: 10.2))
                .foregroundColor(VeinTheme.textMuted)

            Rectangle().fill(VeinTheme.hairline).frame(height: 1)

            // 顺手提供外观主题快速切换
            HStack(spacing: 6) {
                Text("外观")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(VeinTheme.textSecondary)
                Spacer()
                ForEach(AppAppearance.allCases) { mode in
                    let active = workspace.appearance == mode
                    Button {
                        workspace.appearance = mode
                    } label: {
                        Text(mode.label)
                            .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                            .foregroundColor(active ? VeinTheme.textPrimary : VeinTheme.textSecondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3.5)
                            .background(active ? VeinTheme.selectedRow : VeinTheme.elevated)
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }

            if !appState.installedEditors.isEmpty {
                Rectangle().fill(VeinTheme.hairline).frame(height: 1)

                HStack(spacing: 6) {
                    Text("外部编辑器")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(VeinTheme.textSecondary)
                    Spacer()
                    Menu {
                        ForEach(appState.installedEditors) { editor in
                            Button {
                                appState.preferredEditorID = editor.id
                            } label: {
                                if appState.preferredEditor?.id == editor.id {
                                    Label(editor.name, systemImage: "checkmark")
                                } else {
                                    Text(editor.name)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(appState.preferredEditor?.name ?? "未选择")
                                .font(.system(size: 10.6, weight: .medium))
                                .foregroundColor(VeinTheme.textPrimary)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundColor(VeinTheme.textMuted)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(VeinTheme.elevated)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .stroke(VeinTheme.hairline, lineWidth: 1)
                        )
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
            }
        }
        .padding(14)
        .frame(width: 280)
        .background(VeinTheme.sidebar)
    }
}

private struct UpdateStatusPill: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var updater: AppUpdaterService

    var body: some View {
        switch updater.status {
        case .available(let release):
            Button {
                updater.downloadAndStage(release, silent: false)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 10.5))
                    Text("更新 v\(release.version)")
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundColor(VeinTheme.accent)
                .padding(.horizontal, 9)
                .frame(height: 24)
                .background(VeinTheme.accent.opacity(0.14))
                .clipShape(Capsule())
                .overlay(
                    Capsule().stroke(VeinTheme.accent.opacity(0.35), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .help("下载并校验 v\(release.version)（右键可查看更新日志）")
            .contextMenu {
                Button("查看 v\(release.version) 更新日志…") {
                    appState.isUpdateNotesSheetOpen = true
                }
                Button("立即下载更新") {
                    updater.downloadAndStage(release, silent: false)
                }
                Divider()
                Button("跳过此版本") {
                    updater.skipVersion(release.version)
                }
            }

        case .downloading(_, let progress):
            HStack(spacing: 5) {
                ProgressView()
                    .controlSize(.mini)
                Text("下载中 \(Int(progress * 100))%")
                    .font(.system(size: 10.8, weight: .medium).monospacedDigit())
                    .foregroundColor(VeinTheme.textSecondary)
            }
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(VeinTheme.elevated)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(VeinTheme.hairline, lineWidth: 1))

        case .verifying:
            HStack(spacing: 5) {
                ProgressView()
                    .controlSize(.mini)
                Text("校验签名…")
                    .font(.system(size: 10.8, weight: .medium))
                    .foregroundColor(VeinTheme.textSecondary)
            }
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(VeinTheme.elevated)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(VeinTheme.hairline, lineWidth: 1))

        case .readyToRestart(let release):
            Button {
                updater.applyStagedUpdateAndRestart()
            } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(VeinTheme.addText)
                        .frame(width: 6, height: 6)
                    Text("重启更新 v\(release.version)")
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundColor(VeinTheme.addText)
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(VeinTheme.addText.opacity(0.15))
                .clipShape(Capsule())
                .overlay(
                    Capsule().stroke(VeinTheme.addText.opacity(0.4), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .help("已完成 SHA-256 与签名校验，点击原子替换并重启（右键查看更新日志）")
            .contextMenu {
                Button("查看 v\(release.version) 更新日志…") {
                    appState.isUpdateNotesSheetOpen = true
                }
                Button("立即重启更新") {
                    updater.applyStagedUpdateAndRestart()
                }
            }

        case .installing:
            HStack(spacing: 5) {
                ProgressView()
                    .controlSize(.mini)
                Text("正在更新…")
                    .font(.system(size: 10.8, weight: .medium))
                    .foregroundColor(VeinTheme.textSecondary)
            }
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(VeinTheme.elevated)
            .clipShape(Capsule())

        default:
            EmptyView()
        }
    }
}

private struct HeaderIconButton: View {
    let icon: String
    var label: String? = nil
    var badge: String? = nil
    var isSpinning: Bool = false
    var isDisabled: Bool = false
    var activeKind: BranchOperationKind? = nil
    let helpText: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3.5) {
                if let activeKind {
                    DirectionalOperationIcon(kind: activeKind, size: 11.2)
                        .frame(width: 14, height: 14)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: 11.2, weight: .medium))
                        .frame(width: 14, height: 14)
                        .symbolEffect(.rotate.clockwise, options: .repeat(.continuous), isActive: isSpinning)
                }

                if let label {
                    Text(label)
                        .font(.system(size: 10.8, weight: .medium))
                        .lineLimit(1)
                }

                if let badge {
                    Text(badge)
                        .font(.system(size: 9.8, weight: .semibold).monospacedDigit())
                        .padding(.horizontal, 4)
                        .padding(.vertical, 0.5)
                        .background((activeKind?.tintColor ?? VeinTheme.accent).opacity(0.16))
                        .clipShape(Capsule())
                }
            }
            .foregroundColor(
                isDisabled
                    ? VeinTheme.textMuted.opacity(0.45)
                    : (activeKind?.tintColor ?? (isHovered ? VeinTheme.textPrimary : VeinTheme.textSecondary))
            )
            .padding(.horizontal, label != nil ? 7 : 6)
            .frame(minWidth: 26, minHeight: 26, maxHeight: 26)
            .background(
                activeKind != nil
                    ? activeKind!.tintColor.opacity(0.14)
                    : (!isDisabled && isHovered ? VeinTheme.elevated : Color.clear)
            )
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(activeKind != nil ? activeKind!.tintColor.opacity(0.32) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .onHover { isHovered = $0 }
        .help(helpText)
    }
}

// MARK: - Window Drag & Double-Click Fill/Restore Helper for Custom Header

private struct WindowDragRegion: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        DraggableNSView()
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

private final class DraggableNSView: NSView {
    private static var savedFramesByWindowNumber: [Int: NSRect] = [:]
    private var doubleClickMonitor: Any?

    override var mouseDownCanMoveWindow: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        removeMonitor()
        guard window != nil else { return }

        // 拦截整个 44pt 顶栏空白区域（包括系统 28pt 透明标题栏覆盖区）的双击事件，
        // 实现平滑铺满桌面（非独立全屏空间）及再次双击恢复原尺寸。
        doubleClickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            guard let self,
                  event.clickCount == 2,
                  let win = self.window,
                  event.window === win,
                  let contentView = win.contentView else {
                return event
            }

            let ptInSelf = self.convert(event.locationInWindow, from: nil)
            guard self.bounds.contains(ptInSelf), ptInSelf.x > 70 else {
                return event
            }

            let ptInContent = contentView.convert(event.locationInWindow, from: nil)
            if contentView.hitTest(ptInContent) === self {
                Self.toggleWindowFill(win)
                return nil
            }
            return event
        }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            removeMonitor()
        }
        super.viewWillMove(toWindow: newWindow)
    }

    deinit {
        removeMonitor()
    }

    private func removeMonitor() {
        if let monitor = doubleClickMonitor {
            NSEvent.removeMonitor(monitor)
            doubleClickMonitor = nil
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard let win = window else {
            super.mouseDown(with: event)
            return
        }
        if event.clickCount == 2 {
            Self.toggleWindowFill(win)
            return
        }
        win.performDrag(with: event)
    }

    private static func toggleWindowFill(_ window: NSWindow) {
        guard !window.styleMask.contains(.fullScreen),
              let screen = window.screen ?? NSScreen.main else { return }

        let visible = screen.visibleFrame
        let current = window.frame
        let tol: CGFloat = 6
        let isAlreadyFilled =
            abs(current.minX - visible.minX) <= tol &&
            abs(current.maxX - visible.maxX) <= tol &&
            abs(current.minY - visible.minY) <= tol &&
            abs(current.maxY - visible.maxY) <= tol

        if isAlreadyFilled {
            let restoreFrame: NSRect
            if let saved = savedFramesByWindowNumber.removeValue(forKey: window.windowNumber) {
                restoreFrame = saved
            } else {
                let w = min(1280, visible.width * 0.85)
                let h = min(800, visible.height * 0.85)
                restoreFrame = NSRect(
                    x: visible.midX - w / 2,
                    y: visible.midY - h / 2,
                    width: w,
                    height: h
                )
            }
            window.setFrame(restoreFrame, display: true, animate: true)
        } else {
            savedFramesByWindowNumber[window.windowNumber] = current
            window.setFrame(visible, display: true, animate: true)
        }
    }
}

// MARK: - Minimalist Welcome Empty State

private struct WelcomeEmptyView: View {
    @EnvironmentObject var workspace: WorkspaceManager
    @EnvironmentObject var appState: AppState

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            VStack(spacing: 10) {
                // Iconic geometric vein mark
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(VeinTheme.elevated)
                        .frame(width: 58, height: 58)
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(VeinTheme.hairline, lineWidth: 1)
                        )
                    Image(systemName: "arrow.triangle.branch")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [VeinTheme.accent, VeinTheme.addText],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }

                Text("Vein")
                    .font(.system(size: 24, weight: .semibold))
                    .tracking(-0.4)
                    .foregroundColor(VeinTheme.textPrimary)

                Text("原生 macOS Git 客户端 — 多仓并行，极致性能，极简界面。")
                    .font(.system(size: 13))
                    .foregroundColor(VeinTheme.textSecondary)
            }

            HStack(spacing: 10) {
                Button {
                    workspace.openRepositoryDialog(inNewTab: true)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "folder")
                            .font(.system(size: 11.5))
                        Text("打开仓库")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8.5)
                    .background(VeinTheme.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    appState.isCloneSheetOpen = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.down.to.line")
                            .font(.system(size: 11))
                        Text("克隆远程仓库…")
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    .foregroundColor(VeinTheme.textPrimary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8.5)
                    .background(VeinTheme.elevated)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(VeinTheme.hairline, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)

                Button {
                    appState.initializeRepositoryDialog()
                } label: {
                    Text("初始化新仓库…")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(VeinTheme.textPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8.5)
                        .background(VeinTheme.elevated)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(VeinTheme.hairline, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
            }

            if !workspace.recentRepos.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("最近打开")
                        .font(.system(size: 10.5, weight: .semibold))
                        .tracking(0.5)
                        .foregroundColor(VeinTheme.textMuted)
                        .padding(.horizontal, 8)

                    VStack(spacing: 2) {
                        ForEach(workspace.recentRepos.prefix(6)) { repo in
                            Button {
                                workspace.openRepository(at: repo.url, inNewTab: true)
                            } label: {
                                HStack {
                                    Text(repo.name)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundColor(VeinTheme.textPrimary)
                                    Spacer()
                                    Text(repo.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(VeinTheme.textMuted)
                                        .lineLimit(1)
                                        .truncationMode(.head)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(VeinTheme.elevated.opacity(0.6))
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxWidth: 420)
                .padding(.top, 8)
            }

            Text("可一次拖入单个或多个 Git 文件夹，自动以多标签页打开")
                .font(.system(size: 11.2))
                .foregroundColor(VeinTheme.textMuted)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Minimalist Bottom Status Bar (24pt, P1-5)

private struct WorkspaceStatusBar: View {
    @EnvironmentObject var appState: AppState

    private var shortenedRepoPath: String {
        guard let path = appState.currentRepo?.path else { return "" }
        let home = NSHomeDirectory()
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

    private var fetchTimeDescription: String {
        guard let date = appState.lastFetchDate else { return "尚未获取" }
        let elapsed = max(0, Int(Date().timeIntervalSince(date)))
        if elapsed < 45 { return "刚刚获取" }
        if elapsed < 3600 { return "\(elapsed / 60) 分钟前获取" }
        if elapsed < 86400 { return "\(elapsed / 3600) 小时前获取" }
        return "\(elapsed / 86400) 天前获取"
    }

    var body: some View {
        let totals = appState.statusBarLineTotals
        let branchDisplay = appState.status.branchName.isEmpty ? "HEAD" : appState.status.branchName

        HStack(spacing: 10) {
            // Repo path (click to reveal in Finder)
            Button {
                appState.revealInFinder()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: appState.isLinkedWorktree ? "square.on.square" : "folder")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundColor(appState.isLinkedWorktree ? VeinTheme.accent : VeinTheme.textMuted)
                    Text(shortenedRepoPath)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundColor(VeinTheme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("点击在访达中显示当前仓库目录")

            if appState.isLinkedWorktree {
                Text("Worktree")
                    .font(.system(size: 9.2, weight: .semibold))
                    .foregroundColor(VeinTheme.accent)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(VeinTheme.accent.opacity(0.14))
                    .clipShape(Capsule())
            }

            statusDivider

            // Current branch + ahead/behind
            HStack(spacing: 4) {
                Image(systemName: "arrow.triangle.branch")
                    .font(.system(size: 9.2, weight: .semibold))
                    .foregroundColor(VeinTheme.accent)
                Text(branchDisplay)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundColor(VeinTheme.textPrimary)
                    .lineLimit(1)
                if appState.status.ahead > 0 {
                    Text("↑\(appState.status.ahead)")
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundColor(VeinTheme.addText)
                }
                if appState.status.behind > 0 {
                    Text("↓\(appState.status.behind)")
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundColor(VeinTheme.modText)
                }
            }

            Spacer(minLength: 12)

            // Changed files + line totals
            if appState.status.totalChanges > 0 {
                HStack(spacing: 5) {
                    Text("\(appState.status.totalChanges) 个变更文件")
                        .font(.system(size: 10.4, weight: .medium).monospacedDigit())
                        .foregroundColor(VeinTheme.textSecondary)
                    if totals.additions > 0 || totals.deletions > 0 {
                        HStack(spacing: 3.5) {
                            if totals.additions > 0 {
                                Text("+\(totals.additions)")
                                    .foregroundColor(VeinTheme.addText)
                            }
                            if totals.deletions > 0 {
                                Text("-\(totals.deletions)")
                                    .foregroundColor(VeinTheme.delText)
                            }
                        }
                        .font(.system(size: 10.2, weight: .semibold, design: .monospaced))
                    }
                }
                statusDivider
            } else {
                Text("工作区干净")
                    .font(.system(size: 10.4))
                    .foregroundColor(VeinTheme.textMuted)
                statusDivider
            }

            // Last Fetch time (click to fetch)
            Button {
                appState.fetch()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 9.2, weight: .medium))
                    Text(fetchTimeDescription)
                        .font(.system(size: 10.4))
                }
                .foregroundColor(VeinTheme.textSecondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("点击立即获取远程更新 (⌘R)")

            if let editor = appState.preferredEditor {
                statusDivider

                // Quick open preferred IDE (P2-2)
                Button {
                    appState.openInPreferredEditor()
                } label: {
                    HStack(spacing: 3.5) {
                        Image(systemName: editor.symbolName)
                            .font(.system(size: 9.2, weight: .medium))
                        Text(editor.name)
                            .font(.system(size: 10.4, weight: .medium))
                    }
                    .foregroundColor(VeinTheme.textSecondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("在 \(editor.name) 中打开当前仓库")
            }

            statusDivider

            // Quick open Terminal
            Button {
                appState.openInTerminal()
            } label: {
                HStack(spacing: 3.5) {
                    Image(systemName: "terminal")
                        .font(.system(size: 9.5, weight: .medium))
                    Text("终端")
                        .font(.system(size: 10.4, weight: .medium))
                }
                .foregroundColor(VeinTheme.textSecondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("在终端中打开当前仓库")
        }
        .padding(.horizontal, 12)
        .frame(height: 24)
        .background(VeinTheme.sidebar)
    }

    private var statusDivider: some View {
        Rectangle()
            .fill(VeinTheme.hairline)
            .frame(width: 1, height: 11)
    }
}
