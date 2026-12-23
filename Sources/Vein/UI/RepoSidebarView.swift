import SwiftUI

/// Fork 风格可折叠仓库导航侧栏：
/// 集中管理本地分支（含领先/落后数、不切分支一键更新、并入指定分支）、远程分支、标签、贮藏与子模块。
struct RepoSidebarView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var workspace: WorkspaceManager
    @Environment(\.veinFontScale) private var fontScale

    @State private var filterText = ""
    @State private var expandWorktrees = true
    @State private var expandMainWorktreeGroup = true
    @State private var expandBranches = true
    @State private var expandRemotes = true
    @State private var expandTags = false
    @State private var expandStashes = true
    @State private var expandSubmodules = false
    @State private var expandedRemoteGroups: Set<String> = ["origin"]
    @State private var collapsedLocalBranchFolders: Set<String> = []
    @State private var collapsedRemoteBranchFolders: Set<String> = []

    private var query: String {
        filterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var filteredWorktrees: [WorktreeInfo] {
        guard !query.isEmpty else { return appState.worktrees }
        return appState.worktrees.filter {
            $0.displayName.lowercased().contains(query) ||
            ($0.branchName?.lowercased().contains(query) ?? false)
        }
    }

    private var localBranches: [BranchInfo] {
        let locals = appState.branches.filter { !$0.isRemote }
        guard !query.isEmpty else { return locals }
        return locals.filter { $0.name.lowercased().contains(query) }
    }

    private var localBranchTreeNodes: [BranchTreeNode] {
        BranchTreeBuilder.buildTree(from: localBranches, scopeID: "local", compactSingleChildFolders: true)
    }

    private var localBranchRows: [FlatBranchTreeRow] {
        BranchTreeBuilder.flatten(
            localBranchTreeNodes,
            collapsedFolderIDs: collapsedLocalBranchFolders,
            forceExpandAll: !query.isEmpty
        )
    }

    private var remoteGroups: [(remote: String, branches: [BranchInfo])] {
        let remotes = appState.branches.filter { $0.isRemote }
        let filtered = query.isEmpty ? remotes : remotes.filter { $0.name.lowercased().contains(query) }
        var map: [String: [BranchInfo]] = [:]
        for b in filtered {
            let remoteName = b.name.split(separator: "/", maxSplits: 1).first.map(String.init) ?? "origin"
            map[remoteName, default: []].append(b)
        }
        return map.keys.sorted().map { ($0, map[$0] ?? []) }
    }

    private var filteredTags: [TagInfo] {
        guard !query.isEmpty else { return appState.tags }
        return appState.tags.filter { $0.name.lowercased().contains(query) || $0.message.lowercased().contains(query) }
    }

    private var filteredStashes: [StashEntry] {
        guard !query.isEmpty else { return appState.stashes }
        return appState.stashes.filter { $0.message.lowercased().contains(query) || $0.ref.lowercased().contains(query) }
    }

    private var behindOtherLocalCount: Int {
        appState.branches.filter { !$0.isRemote && !$0.isCurrent && $0.behind > 0 }.count
    }

    var body: some View {
        VStack(spacing: 0) {
            // 顶部一级视图导航（Fork 风格：本地变更 / 提交历史），解放顶部标题栏空间
            VStack(spacing: 2) {
                SidebarPrimaryNavRow(
                    icon: "doc.badge.plus",
                    title: "本地变更",
                    badgeCount: appState.status.totalChanges,
                    isActive: appState.activeTab == .changes,
                    hasSubtleActivity: false,
                    helpText: "查看工作区改动与暂存 (⌘1)"
                ) {
                    appState.activeTab = .changes
                }

                SidebarPrimaryNavRow(
                    icon: "clock",
                    title: "提交历史",
                    badgeCount: 0,
                    isActive: appState.activeTab == .history && appState.selectedSidebarRefID == nil,
                    hasSubtleActivity: appState.activeTab == .history && appState.selectedSidebarRefID != nil,
                    helpText: "查看全部提交历史与分支图谱 (⌘2)"
                ) {
                    appState.selectedSidebarRefID = nil
                    if appState.historyRefFilter != nil {
                        appState.clearHistoryRefFilter()
                    }
                    appState.activeTab = .history
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
            .background(VeinTheme.sidebar)

            Rectangle().fill(VeinTheme.hairline).frame(height: 1)

            // 顶部快速筛选框
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10.5))
                    .foregroundColor(VeinTheme.textMuted)
                TextField("筛选工作树 / 分支 / 标签…", text: $filterText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5 * fontScale))
                    .foregroundColor(VeinTheme.textPrimary)
                if !filterText.isEmpty {
                    Button {
                        filterText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 10.5))
                            .foregroundColor(VeinTheme.textMuted)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(VeinTheme.sidebar)

            Rectangle().fill(VeinTheme.hairline).frame(height: 1)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    // 0. Worktrees（仅当存在附加工作树时展示，删除最后一个 Worktree 后自动收起，避免主仓库单独残留为 Worktrees 1）
                    if appState.worktrees.contains(where: { !$0.isMain }) {
                        SidebarSectionHeader(
                            title: "Worktrees",
                            count: filteredWorktrees.count,
                            isExpanded: $expandWorktrees
                        ) {
                            HStack(spacing: 4) {
                                if appState.prunableWorktreeCount > 0 {
                                    Button {
                                        appState.pruneWorktrees()
                                    } label: {
                                        HStack(spacing: 2) {
                                            Image(systemName: "exclamationmark.triangle.fill")
                                                .font(.system(size: 9))
                                            Text("清理")
                                                .font(.system(size: 9.2, weight: .semibold))
                                        }
                                        .foregroundColor(VeinTheme.modText)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 2)
                                        .background(VeinTheme.modText.opacity(0.14))
                                        .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                    .help("清理失效的 Worktree 记录 (git worktree prune)")
                                }

                                Button {
                                    appState.openNewWorktreeSheet()
                                } label: {
                                    Image(systemName: "plus")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundColor(VeinTheme.textSecondary)
                                        .frame(width: 18, height: 18)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help("新建 Worktree… (⌥⌘W)")
                            }
                        }

                        if expandWorktrees {
                            if let mainWT = filteredWorktrees.first(where: { $0.isMain }), query.isEmpty {
                                let linked = filteredWorktrees.filter { !$0.isMain }
                                SidebarWorktreeRow(
                                    worktree: mainWT,
                                    hasChildren: !linked.isEmpty,
                                    isGroupExpanded: $expandMainWorktreeGroup,
                                    indent: 0
                                )
                                if expandMainWorktreeGroup {
                                    ForEach(linked) { wt in
                                        SidebarWorktreeRow(
                                            worktree: wt,
                                            hasChildren: false,
                                            isGroupExpanded: .constant(false),
                                            indent: 14
                                        )
                                    }
                                }
                            } else {
                                ForEach(filteredWorktrees) { wt in
                                    SidebarWorktreeRow(
                                        worktree: wt,
                                        hasChildren: false,
                                        isGroupExpanded: .constant(false),
                                        indent: wt.isMain ? 0 : 14
                                    )
                                }
                            }
                        }
                    }

                    // 1. 本地分支
                    SidebarSectionHeader(
                        title: "本地分支",
                        count: localBranches.count,
                        isExpanded: $expandBranches
                    ) {
                        HStack(spacing: 4) {
                            if appState.activeOperation?.kind == .batchUpdate {
                                HStack(spacing: 4) {
                                    VeinSpinnerRing(color: VeinTheme.modText, size: 9.5, lineWidth: 1.5)
                                    Text("更新中")
                                        .font(.system(size: 9.2, weight: .semibold))
                                }
                                .foregroundColor(VeinTheme.modText)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(VeinTheme.modText.opacity(0.14))
                                .clipShape(Capsule())
                                .transition(.opacity.combined(with: .scale(scale: 0.92)))
                            } else if behindOtherLocalCount > 0 {
                                Button {
                                    appState.updateAllBehindBranches()
                                } label: {
                                    HStack(spacing: 2) {
                                        Image(systemName: "arrow.down.circle")
                                            .font(.system(size: 10, weight: .semibold))
                                        Text("\(behindOtherLocalCount)")
                                            .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                                    }
                                    .foregroundColor(VeinTheme.modText)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(VeinTheme.modText.opacity(0.14))
                                    .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                                .disabled(appState.isBranchOperationRunning)
                                .help("不切分支，一键快进更新所有落后的本地分支")
                            }

                            // P1-2: 分支按 `/` 分组 / 扁平列表切换
                            Button {
                                withAnimation(.easeOut(duration: 0.14)) {
                                    appState.useBranchTreeView.toggle()
                                }
                            } label: {
                                Image(systemName: appState.useBranchTreeView ? "list.bullet.indent" : "list.bullet")
                                    .font(.system(size: 9.8, weight: .medium))
                                    .foregroundColor(appState.useBranchTreeView ? VeinTheme.accent : VeinTheme.textMuted)
                                    .frame(width: 18, height: 18)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help(appState.useBranchTreeView ? "当前：按 / 命名空间分组（点击切换扁平列表）" : "当前：扁平分支列表（点击切换按 / 分组）")

                            Button {
                                appState.newBranchStartPoint = nil
                                appState.isNewBranchSheetOpen = true
                            } label: {
                                Image(systemName: "plus")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundColor(VeinTheme.textSecondary)
                                    .frame(width: 18, height: 18)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("新建分支 (⌘B)")
                        }
                    }

                    if expandBranches {
                        if appState.useBranchTreeView {
                            ForEach(localBranchRows) { row in
                                switch row {
                                case .folder(let depth, let folder, let isCollapsed):
                                    SidebarBranchFolderRow(
                                        folder: folder,
                                        depth: depth,
                                        baseIndent: 0,
                                        isCollapsed: isCollapsed,
                                        onToggleCollapse: {
                                            toggleBranchFolder(folder.id, isRemote: false)
                                        },
                                        onExpandAll: {
                                            withAnimation(.easeOut(duration: 0.14)) {
                                                collapsedLocalBranchFolders.removeAll()
                                            }
                                        },
                                        onCollapseAll: {
                                            withAnimation(.easeOut(duration: 0.14)) {
                                                collapsedLocalBranchFolders = BranchTreeBuilder.allFolderIDs(in: localBranchTreeNodes)
                                            }
                                        }
                                    )
                                case .branch(let depth, let displayName, let branch):
                                    SidebarBranchRow(
                                        branch: branch,
                                        displayTitle: displayName,
                                        indent: CGFloat(depth) * 12
                                    )
                                }
                            }
                        } else {
                            ForEach(localBranches) { branch in
                                SidebarBranchRow(branch: branch)
                            }
                        }
                    }

                    // 2. 远程分支
                    SidebarSectionHeader(
                        title: "远程分支",
                        count: remoteGroups.reduce(0) { $0 + $1.branches.count },
                        isExpanded: $expandRemotes
                    ) {
                        Button {
                            appState.fetch()
                        } label: {
                            Group {
                                if appState.activeOperation?.kind == .fetch {
                                    VeinSpinnerRing(color: VeinTheme.accent, size: 10.5, lineWidth: 1.5)
                                } else {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.system(size: 9.8, weight: .medium))
                                        .foregroundColor(VeinTheme.textMuted)
                                }
                            }
                            .frame(width: 18, height: 18)
                        }
                        .buttonStyle(.plain)
                        .disabled(appState.isSyncing)
                        .help("获取所有远程更新 (⌘R)")
                    }

                    if expandRemotes {
                        ForEach(remoteGroups, id: \.remote) { group in
                            let groupOpen = expandedRemoteGroups.contains(group.remote) || !query.isEmpty
                            Button {
                                if expandedRemoteGroups.contains(group.remote) {
                                    expandedRemoteGroups.remove(group.remote)
                                } else {
                                    expandedRemoteGroups.insert(group.remote)
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: groupOpen ? "chevron.down" : "chevron.right")
                                        .font(.system(size: 8.5, weight: .semibold))
                                        .foregroundColor(VeinTheme.textMuted)
                                        .frame(width: 10)
                                    Image(systemName: "cloud")
                                        .font(.system(size: 10))
                                        .foregroundColor(VeinTheme.textSecondary)
                                    Text(group.remote)
                                        .font(.system(size: 11.4 * fontScale, weight: .medium))
                                        .foregroundColor(VeinTheme.textSecondary)
                                    Spacer()
                                    Text("\(group.branches.count)")
                                        .font(.system(size: 9.8 * fontScale).monospacedDigit())
                                        .foregroundColor(VeinTheme.textMuted)
                                }
                                .padding(.horizontal, 12)
                                .frame(height: ceil(24 * fontScale))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if groupOpen {
                                if appState.useBranchTreeView {
                                    let remoteNodes = BranchTreeBuilder.buildTree(
                                        from: group.branches,
                                        stripPrefix: "\(group.remote)/",
                                        scopeID: "remote:\(group.remote)",
                                        compactSingleChildFolders: true
                                    )
                                    let remoteRows = BranchTreeBuilder.flatten(
                                        remoteNodes,
                                        collapsedFolderIDs: collapsedRemoteBranchFolders,
                                        forceExpandAll: !query.isEmpty
                                    )
                                    ForEach(remoteRows) { row in
                                        switch row {
                                        case .folder(let depth, let folder, let isCollapsed):
                                            SidebarBranchFolderRow(
                                                folder: folder,
                                                depth: depth,
                                                baseIndent: 12,
                                                isCollapsed: isCollapsed,
                                                onToggleCollapse: {
                                                    toggleBranchFolder(folder.id, isRemote: true)
                                                },
                                                onExpandAll: {
                                                    withAnimation(.easeOut(duration: 0.14)) {
                                                        let ids = BranchTreeBuilder.allFolderIDs(in: remoteNodes)
                                                        collapsedRemoteBranchFolders.subtract(ids)
                                                    }
                                                },
                                                onCollapseAll: {
                                                    withAnimation(.easeOut(duration: 0.14)) {
                                                        let ids = BranchTreeBuilder.allFolderIDs(in: remoteNodes)
                                                        collapsedRemoteBranchFolders.formUnion(ids)
                                                    }
                                                }
                                            )
                                        case .branch(let depth, let displayName, let branch):
                                            SidebarBranchRow(
                                                branch: branch,
                                                displayTitle: displayName,
                                                indent: 12 + CGFloat(depth) * 12
                                            )
                                        }
                                    }
                                } else {
                                    ForEach(group.branches) { branch in
                                        SidebarBranchRow(branch: branch, indent: 12)
                                    }
                                }
                            }
                        }
                    }

                    // 3. 标签
                    SidebarSectionHeader(
                        title: "标签",
                        count: filteredTags.count,
                        isExpanded: $expandTags
                    ) {
                        if let head = appState.commits.first {
                            Button {
                                appState.openNewTagSheet(for: head)
                            } label: {
                                Image(systemName: "plus")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundColor(VeinTheme.textMuted)
                                    .frame(width: 18, height: 18)
                            }
                            .buttonStyle(.plain)
                            .help("在最新提交创建标签")
                        }
                    }

                    if expandTags {
                        if filteredTags.isEmpty {
                            emptyHint("暂无标签")
                        } else {
                            ForEach(filteredTags) { tag in
                                SidebarTagRow(tag: tag)
                            }
                        }
                    }

                    // 4. 贮藏
                    SidebarSectionHeader(
                        title: "贮藏",
                        count: filteredStashes.count,
                        isExpanded: $expandStashes
                    ) {
                        Button {
                            appState.stashChanges()
                        } label: {
                            Image(systemName: "tray.and.arrow.down")
                                .font(.system(size: 9.8, weight: .medium))
                                .foregroundColor(appState.status.hasChanges ? VeinTheme.textSecondary : VeinTheme.textMuted.opacity(0.45))
                                .frame(width: 18, height: 18)
                        }
                        .buttonStyle(.plain)
                        .disabled(!appState.status.hasChanges)
                        .help("贮藏当前改动 (⌥⌘S)")
                    }

                    if expandStashes {
                        if filteredStashes.isEmpty {
                            emptyHint("暂无贮藏")
                        } else {
                            ForEach(filteredStashes) { stash in
                                SidebarStashRow(stash: stash)
                            }
                        }
                    }

                    // 5. 子模块（仅当存在时展示，零噪音）
                    if !appState.submodules.isEmpty {
                        SidebarSectionHeader(
                            title: "子模块",
                            count: appState.submodules.count,
                            isExpanded: $expandSubmodules
                        ) {
                            EmptyView()
                        }

                        if expandSubmodules {
                            ForEach(appState.submodules) { sub in
                                Button {
                                    if let root = appState.currentRepo?.url {
                                        workspace.openRepository(at: root.appendingPathComponent(sub.path), inNewTab: true)
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "shippingbox")
                                            .font(.system(size: 10))
                                            .foregroundColor(VeinTheme.textMuted)
                                        Text(sub.path)
                                            .font(.system(size: 11.2, design: .monospaced))
                                            .foregroundColor(VeinTheme.textSecondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        Spacer()
                                        Text(sub.commitHash)
                                            .font(.system(size: 9.8, design: .monospaced))
                                            .foregroundColor(VeinTheme.textMuted)
                                    }
                                    .padding(.horizontal, 12)
                                    .frame(height: 25)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help("在新标签页打开子模块 \(sub.path)")
                            }
                        }
                    }
                }
                .padding(.vertical, 6)
            }
        }
        .background(VeinTheme.sidebar)
    }

    private func toggleBranchFolder(_ folderID: String, isRemote: Bool) {
        withAnimation(.easeOut(duration: 0.12)) {
            if isRemote {
                if collapsedRemoteBranchFolders.contains(folderID) {
                    collapsedRemoteBranchFolders.remove(folderID)
                } else {
                    collapsedRemoteBranchFolders.insert(folderID)
                }
            } else {
                if collapsedLocalBranchFolders.contains(folderID) {
                    collapsedLocalBranchFolders.remove(folderID)
                } else {
                    collapsedLocalBranchFolders.insert(folderID)
                }
            }
        }
    }

    private func emptyHint(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10.8))
            .foregroundColor(VeinTheme.textMuted)
            .padding(.horizontal, 24)
            .padding(.vertical, 4)
    }
}

private struct SidebarPrimaryNavRow: View {
    @Environment(\.veinFontScale) private var fontScale
    let icon: String
    let title: String
    let badgeCount: Int
    let isActive: Bool
    let hasSubtleActivity: Bool
    let helpText: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 11 * fontScale, weight: isActive ? .semibold : .medium))
                    .foregroundColor(isActive || hasSubtleActivity ? VeinTheme.accent : VeinTheme.textSecondary)
                    .frame(width: 15)

                Text(title)
                    .font(.system(size: 11.8 * fontScale, weight: isActive ? .semibold : .medium))
                    .foregroundColor(isActive ? VeinTheme.textPrimary : VeinTheme.textSecondary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if badgeCount > 0 {
                    Text("\(badgeCount)")
                        .font(.system(size: 10 * fontScale, weight: .semibold).monospacedDigit())
                        .foregroundColor(isActive ? VeinTheme.accent : VeinTheme.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(isActive ? VeinTheme.accent.opacity(0.18) : VeinTheme.elevated)
                        .clipShape(Capsule())
                } else if hasSubtleActivity {
                    Circle()
                        .fill(VeinTheme.accent.opacity(0.7))
                        .frame(width: 5, height: 5)
                        .padding(.trailing, 3)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: ceil(27 * fontScale))
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isActive ? VeinTheme.selectedRow : (isHovered ? VeinTheme.hover : Color.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(isActive ? VeinTheme.accent.opacity(0.28) : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(helpText)
    }
}

private struct SidebarSectionHeader<Trailing: View>: View {
    @Environment(\.veinFontScale) private var fontScale
    let title: String
    let count: Int
    @Binding var isExpanded: Bool
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 5) {
            Button {
                withAnimation(.easeOut(duration: 0.14)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 8.5 * fontScale, weight: .bold))
                        .foregroundColor(VeinTheme.textMuted)
                        .frame(width: 10)
                    Text(title)
                        .font(.system(size: 10.6 * fontScale, weight: .semibold))
                        .foregroundColor(VeinTheme.textSecondary)
                    if count > 0 {
                        Text("\(count)")
                            .font(.system(size: 9.5 * fontScale, weight: .medium).monospacedDigit())
                            .foregroundColor(VeinTheme.textMuted)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Spacer()

            trailing()
        }
        .padding(.horizontal, 10)
        .padding(.top, 7)
        .padding(.bottom, 3)
    }
}

private struct SidebarWorktreeRow: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var workspace: WorkspaceManager
    @Environment(\.veinFontScale) private var fontScale
    let worktree: WorktreeInfo
    let hasChildren: Bool
    @Binding var isGroupExpanded: Bool
    var indent: CGFloat = 0
    @State private var isHovered = false

    private var isOpenInOtherTab: Bool {
        !worktree.isCurrent && workspace.isPathOpenInTab(worktree.path)
    }

    private var isBranchRefMissing: Bool {
        appState.isWorktreeBranchDeleted(worktree)
    }

    private var helpDescription: String {
        var parts: [String] = [worktree.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")]
        if let branch = worktree.branchName {
            parts.append(isBranchRefMissing ? "分支：\(branch)（已在外部删除）" : "分支：\(branch)")
        } else if worktree.isDetached {
            parts.append("分离 HEAD (\(worktree.shortHash))")
        } else if worktree.isBare {
            parts.append("Bare 仓库")
        }
        if worktree.isLocked {
            parts.append(worktree.lockReason.map { "已锁定：\($0)" } ?? "已锁定")
        }
        if worktree.isPrunable {
            parts.append("目录已丢失，可清理")
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 5) {
            if hasChildren {
                Button {
                    withAnimation(.easeOut(duration: 0.14)) {
                        isGroupExpanded.toggle()
                    }
                } label: {
                    Image(systemName: isGroupExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 8 * fontScale, weight: .bold))
                        .foregroundColor(VeinTheme.textMuted)
                        .frame(width: 11, height: 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Spacer().frame(width: 11)
            }

            Image(systemName: worktree.isPrunable ? "exclamationmark.triangle" : (worktree.isCurrent ? "folder.fill" : "folder"))
                .font(.system(size: 10.2 * fontScale, weight: worktree.isCurrent ? .semibold : .regular))
                .foregroundColor(
                    worktree.isPrunable
                        ? VeinTheme.modText
                        : (worktree.isCurrent ? VeinTheme.accent : VeinTheme.textMuted)
                )
                .frame(width: 14, height: 14)

            Text(worktree.displayName)
                .font(.system(size: 11.6 * fontScale, weight: worktree.isCurrent ? .semibold : .regular))
                .foregroundColor(
                    worktree.isPrunable
                        ? VeinTheme.textMuted
                        : (worktree.isCurrent ? VeinTheme.textPrimary : VeinTheme.textSecondary)
                )
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer(minLength: 4)

            if worktree.isPrunable {
                Text("失效")
                    .font(.system(size: 9 * fontScale, weight: .semibold))
                    .foregroundColor(VeinTheme.modText)
                    .padding(.horizontal, 4.5)
                    .padding(.vertical, 1)
                    .background(VeinTheme.modText.opacity(0.14))
                    .clipShape(Capsule())
            } else {
                HStack(spacing: 4) {
                    if isBranchRefMissing {
                        Text("分支已删")
                            .font(.system(size: 8.8 * fontScale, weight: .semibold))
                            .foregroundColor(VeinTheme.modText)
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 1)
                            .background(VeinTheme.modText.opacity(0.14))
                            .clipShape(Capsule())
                    }
                    if worktree.isLocked {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 8.8 * fontScale))
                            .foregroundColor(VeinTheme.modText)
                    }
                    if isOpenInOtherTab {
                        Circle()
                            .fill(VeinTheme.addText)
                            .frame(width: 5.5, height: 5.5)
                    }
                }
            }
        }
        .padding(.leading, 8 + indent)
        .padding(.trailing, 8)
        .frame(height: ceil(25 * fontScale))
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(worktree.isCurrent ? VeinTheme.selectedRow.opacity(0.65) : (isHovered ? VeinTheme.hover : Color.clear))
        )
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture {
            guard !worktree.isCurrent else { return }
            appState.openWorktree(worktree, inNewTab: true)
        }
        .help(helpDescription)
        .contextMenu {
            if !worktree.isCurrent && !worktree.isBare && !worktree.isPrunable {
                Button("在新标签页打开") {
                    appState.openWorktree(worktree, inNewTab: true)
                }
                Button("在当前标签页打开") {
                    appState.openWorktree(worktree, inNewTab: false)
                }
                Divider()
            }

            if !worktree.isPrunable {
                Button("在访达中显示") {
                    appState.revealWorktreeInFinder(worktree)
                }
                Button("在终端中打开") {
                    appState.openWorktreeInTerminal(worktree)
                }
            }
            Button("复制路径") {
                appState.copyToClipboard(worktree.path, label: "已复制 Worktree 路径")
            }

            if !worktree.isMain {
                Divider()
                if worktree.isPrunable {
                    Button("清理失效 Worktree (Prune)") {
                        appState.pruneWorktrees()
                    }
                } else {
                    Button(worktree.isLocked ? "解锁 Worktree" : "锁定 Worktree") {
                        appState.toggleLockWorktree(worktree)
                    }
                    Button("移动 Worktree…") {
                        appState.requestMoveWorktree(worktree)
                    }
                    .disabled(worktree.isLocked)
                }
                Divider()
                Button("移除 Worktree…", role: .destructive) {
                    appState.requestRemoveWorktree(worktree)
                }
            }
        }
    }
}

private struct SidebarBranchFolderRow: View {
    @Environment(\.veinFontScale) private var fontScale
    let folder: BranchTreeFolder
    let depth: Int
    let baseIndent: CGFloat
    let isCollapsed: Bool
    let onToggleCollapse: () -> Void
    let onExpandAll: () -> Void
    let onCollapseAll: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                .font(.system(size: 8 * fontScale, weight: .bold))
                .foregroundColor(VeinTheme.textMuted)
                .frame(width: 10)

            Image(systemName: "folder.fill")
                .font(.system(size: 10 * fontScale))
                .foregroundColor(folder.containsCurrent ? VeinTheme.accent.opacity(0.9) : VeinTheme.textMuted.opacity(0.85))

            Text(folder.displayPath)
                .font(.system(size: 11.4 * fontScale, weight: folder.containsCurrent ? .semibold : .medium))
                .foregroundColor(folder.containsCurrent ? VeinTheme.textPrimary : VeinTheme.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer(minLength: 4)

            if isCollapsed && (folder.totalAhead > 0 || folder.totalBehind > 0) {
                HStack(spacing: 3) {
                    if folder.totalAhead > 0 {
                        Text("\(folder.totalAhead)↑")
                            .foregroundColor(VeinTheme.addText)
                    }
                    if folder.totalBehind > 0 {
                        Text("\(folder.totalBehind)↓")
                            .foregroundColor(VeinTheme.modText)
                    }
                }
                .font(.system(size: 9.2 * fontScale, weight: .semibold).monospacedDigit())
            }

            Text("\(folder.branchCount)")
                .font(.system(size: 9.4 * fontScale, weight: .medium).monospacedDigit())
                .foregroundColor(VeinTheme.textMuted)
                .padding(.horizontal, 4.5)
                .padding(.vertical, 0.5)
                .background(VeinTheme.elevated)
                .clipShape(Capsule())
        }
        .padding(.leading, 10 + baseIndent + CGFloat(depth) * 12)
        .padding(.trailing, 8)
        .frame(height: ceil(24 * fontScale))
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isHovered ? VeinTheme.hover : Color.clear)
        )
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture { onToggleCollapse() }
        .help("分支分组：\(folder.fullPath)（共 \(folder.branchCount) 个分支）")
        .contextMenu {
            Button("展开全部分组", action: onExpandAll)
            Button("折叠全部分组", action: onCollapseAll)
        }
    }
}

private struct SidebarBranchRow: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.veinFontScale) private var fontScale
    let branch: BranchInfo
    var displayTitle: String? = nil
    var indent: CGFloat = 0
    @State private var isHovered = false
    @State private var isMergeDropTargeted = false

    private var displayName: String {
        if let displayTitle { return displayTitle }
        if branch.isRemote, let slash = branch.name.firstIndex(of: "/") {
            return String(branch.name[branch.name.index(after: slash)...])
        }
        return branch.name
    }

    private var otherLocalBranches: [BranchInfo] {
        appState.branches.filter { !$0.isRemote && $0.name != branch.name }
    }

    private var isSidebarSelected: Bool {
        appState.selectedSidebarRefID == branch.id && appState.activeTab == .history
    }

    private var activeOperationForBranch: ActiveGitOperation? {
        guard let op = appState.activeOperation else { return nil }
        return op.involves(branch: branch) ? op : nil
    }

    private var completionFeedbackForBranch: BranchCompletionFeedback? {
        appState.recentBranchFeedback[branch.name]
    }

    private var otherWorktreeForBranch: WorktreeInfo? {
        guard !branch.isRemote && !branch.isCurrent else { return nil }
        return appState.worktree(forLocalBranch: branch.name)
    }

    private var prunableWorktreeForBranch: WorktreeInfo? {
        guard !branch.isRemote && !branch.isCurrent else { return nil }
        return appState.prunableWorktree(forLocalBranch: branch.name)
    }

    var body: some View {
        let activeOp = activeOperationForBranch
        let completionFeedback = activeOp == nil ? completionFeedbackForBranch : nil
        let otherWT = otherWorktreeForBranch
        let staleWT = otherWT == nil ? prunableWorktreeForBranch : nil

        HStack(spacing: 6) {
            Group {
                if let activeOp {
                    VeinSpinnerRing(
                        color: activeOp.kind.tintColor,
                        size: 11.5 * fontScale,
                        lineWidth: 1.7
                    )
                    .transition(.opacity.combined(with: .scale(scale: 0.75)))
                } else if let feedback = completionFeedback {
                    Image(systemName: feedback.isSuccess ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .font(.system(size: 10.5 * fontScale, weight: .semibold))
                        .foregroundColor(feedback.isSuccess ? VeinTheme.addText : VeinTheme.delText)
                        .transition(.opacity.combined(with: .scale(scale: 0.75)))
                } else {
                    Image(systemName: branch.isCurrent ? "checkmark" : "arrow.triangle.branch")
                        .font(.system(size: 9.8, weight: branch.isCurrent ? .bold : .medium))
                        .foregroundColor(branch.isCurrent ? VeinTheme.accent : (isSidebarSelected ? VeinTheme.accent : VeinTheme.textMuted))
                }
            }
            .frame(width: 14, height: 14)

            Text(displayName)
                .font(.system(size: 11.6 * fontScale, weight: (branch.isCurrent || isSidebarSelected || activeOp != nil) ? .semibold : .regular))
                .foregroundColor((branch.isCurrent || isSidebarSelected || activeOp != nil) ? VeinTheme.textPrimary : VeinTheme.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)

            if let otherWT {
                Image(systemName: "square.on.square")
                    .font(.system(size: 8.8 * fontScale))
                    .foregroundColor(VeinTheme.accent.opacity(0.85))
                    .help("已在 Worktree「\(otherWT.displayName)」检出")
            } else if let staleWT {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 8.8 * fontScale))
                    .foregroundColor(VeinTheme.modText.opacity(0.9))
                    .help("原 Worktree「\(staleWT.displayName)」目录已不存在，切换或删除分支时将自动清理失效记录")
            }

            Spacer(minLength: 4)

            // 实时动画状态 / 完成反馈 / 悬停快捷操作
            if let activeOp {
                BranchActivityPill(
                    kind: activeOp.kind,
                    label: activeOp.roleBadge(for: branch),
                    fontScale: fontScale
                )
                .transition(.opacity.combined(with: .scale(scale: 0.9)))
            } else if let feedback = completionFeedback {
                BranchCompletionPill(
                    feedback: feedback,
                    fontScale: fontScale
                )
                .transition(.opacity.combined(with: .scale(scale: 0.9)))
            } else if isHovered {
                HStack(spacing: 3) {
                    if !branch.isRemote && branch.behind > 0 {
                        Button {
                            if branch.isCurrent {
                                appState.pull()
                            } else {
                                appState.updateBranchFastForward(branch)
                            }
                        } label: {
                            Text("\(branch.behind)↓")
                                .font(.system(size: 9.8 * fontScale, weight: .semibold).monospacedDigit())
                                .foregroundColor(VeinTheme.modText)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(VeinTheme.modText.opacity(0.18))
                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(appState.isBranchOperationRunning)
                        .help(branch.isCurrent ? "拉取最新提交" : "无需切分支，立即快进更新 \(branch.name)")
                    }

                    if !branch.isRemote && branch.ahead > 0 {
                        Button {
                            appState.pushLocalBranch(branch)
                        } label: {
                            Text("\(branch.ahead)↑")
                                .font(.system(size: 9.8 * fontScale, weight: .semibold).monospacedDigit())
                                .foregroundColor(VeinTheme.addText)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(VeinTheme.addText.opacity(0.18))
                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(appState.isBranchOperationRunning)
                        .help("推送 \(branch.name) 的 \(branch.ahead) 个提交到远程")
                    }

                    Button {
                        appState.openMergeIntoBranchSheet(source: branch)
                    } label: {
                        Image(systemName: "arrow.triangle.merge")
                            .font(.system(size: 9.8, weight: .semibold))
                            .foregroundColor(VeinTheme.accent)
                            .frame(width: 18, height: 18)
                            .background(VeinTheme.elevated)
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(appState.isBranchOperationRunning)
                    .help("将 \(branch.name) 并入指定分支…")
                }
            } else if !branch.isRemote && (branch.ahead > 0 || branch.behind > 0) {
                HStack(spacing: 4) {
                    if branch.ahead > 0 {
                        Text("\(branch.ahead)↑")
                            .foregroundColor(VeinTheme.addText)
                    }
                    if branch.behind > 0 {
                        Text("\(branch.behind)↓")
                            .foregroundColor(VeinTheme.modText)
                    }
                }
                .font(.system(size: 10 * fontScale, weight: .semibold).monospacedDigit())
            }
        }
        .padding(.leading, 12 + indent)
        .padding(.trailing, 8)
        .frame(height: ceil(26 * fontScale))
        .background {
            if isMergeDropTargeted && !branch.isRemote {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(VeinTheme.accent.opacity(0.18))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(VeinTheme.accent, lineWidth: 1.5)
                    )
            } else if let activeOp {
                OperationShimmerBackground(color: activeOp.kind.tintColor, cornerRadius: 6)
            } else if let feedback = completionFeedback {
                let color = feedback.isSuccess ? VeinTheme.addText : VeinTheme.delText
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(color.opacity(0.10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(color.opacity(0.28), lineWidth: 1)
                    )
            } else {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isSidebarSelected ? VeinTheme.selectedRow : (isHovered ? VeinTheme.hover : (branch.isCurrent ? VeinTheme.selectedRow.opacity(0.45) : Color.clear)))
            }
        }
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
        .draggable("vein-branch:\(branch.id)")
        .dropDestination(for: String.self) { items, _ in
            guard !branch.isRemote, !appState.isBranchOperationRunning else { return false }
            guard let payload = items.first, payload.hasPrefix("vein-branch:") else { return false }
            let sourceID = String(payload.dropFirst("vein-branch:".count))
            guard let sourceBranch = appState.branches.first(where: { $0.id == sourceID }),
                  sourceBranch.id != branch.id,
                  sourceBranch.name != branch.name else {
                return false
            }
            appState.openMergeIntoBranchSheet(source: sourceBranch, suggestedTarget: branch)
            return true
        } isTargeted: { targeted in
            isMergeDropTargeted = !branch.isRemote && targeted
        }
        .animation(.easeInOut(duration: 0.2), value: activeOp?.id)
        .animation(.easeInOut(duration: 0.2), value: completionFeedback?.id)
        .onHover { isHovered = $0 }
        .onTapGesture(count: 2) {
            if !branch.isCurrent {
                appState.checkoutBranch(branch)
            }
        }
        .onTapGesture(count: 1) {
            appState.locateBranchInHistory(branch)
        }
        .contextMenu {
            // 同步操作（拉取 / 推送直接收拢在分支右键菜单内，不再分离）
            if !branch.isRemote {
                if branch.isCurrent {
                    Button("拉取 \(branch.name)\(branch.behind > 0 ? " (↓\(branch.behind))" : "")") {
                        appState.pull()
                    }
                    Button("推送 \(branch.name)\(branch.ahead > 0 ? " (↑\(branch.ahead))" : "")") {
                        appState.push(forceWithLease: false)
                    }
                    Button("安全强推 (--force-with-lease)…") {
                        appState.pendingForcePush = true
                    }
                } else {
                    Button("拉取 / 快进更新 \(branch.name)\(branch.behind > 0 ? " (↓\(branch.behind))" : "")") {
                        appState.updateBranchFastForward(branch)
                    }
                    Button("推送 \(branch.name) 到远程\(branch.ahead > 0 ? " (↑\(branch.ahead))" : "")") {
                        appState.pushLocalBranch(branch)
                    }
                }
                Divider()
            }

            if !branch.isCurrent {
                Button("切换到 \(branch.name)") {
                    appState.checkoutBranch(branch)
                }
            }
            Button("在历史图谱中定位提交") {
                appState.locateBranchInHistory(branch)
            }

            Divider()

            if !branch.isCurrent {
                let currentName = appState.status.branchName
                if !branch.isRemote && branch.behind > 0 {
                    Button("先更新 \(branch.name) 再合并到当前分支 (\(currentName))") {
                        appState.updateAndMergeIntoCurrent(branch)
                    }
                }
                Button("合并 \(branch.name) 到当前分支 (\(currentName))") {
                    appState.mergeBranch(branch)
                }
                Button("将当前分支 (\(currentName)) 变基到 \(branch.name)") {
                    appState.rebaseBranch(branch)
                }
            }

            if !otherLocalBranches.isEmpty {
                Menu("并入指定分支") {
                    if otherLocalBranches.count <= 6 {
                        Section("直接并入（本地直接合并）") {
                            ForEach(otherLocalBranches) { target in
                                Button("直接并入 \(target.name)") {
                                    appState.quickMergeBranch(source: branch, into: target, updateFirst: false)
                                }
                                .disabled(appState.isBranchOperationRunning)
                            }
                        }
                        Section("更新并入（先拉取快进再合并）") {
                            ForEach(otherLocalBranches) { target in
                                Button("更新并入 \(target.name)\(target.behind > 0 ? " (↓\(target.behind))" : "")") {
                                    appState.quickMergeBranch(source: branch, into: target, updateFirst: true)
                                }
                                .disabled(appState.isBranchOperationRunning)
                            }
                        }
                    } else {
                        Menu("直接并入") {
                            ForEach(otherLocalBranches) { target in
                                Button("直接并入 \(target.name)") {
                                    appState.quickMergeBranch(source: branch, into: target, updateFirst: false)
                                }
                                .disabled(appState.isBranchOperationRunning)
                            }
                        }
                        Menu("更新并入") {
                            ForEach(otherLocalBranches) { target in
                                Button("更新并入 \(target.name)\(target.behind > 0 ? " (↓\(target.behind))" : "")") {
                                    appState.quickMergeBranch(source: branch, into: target, updateFirst: true)
                                }
                                .disabled(appState.isBranchOperationRunning)
                            }
                        }
                    }
                    Divider()
                    Button("自定义合并选项…") {
                        appState.openMergeIntoBranchSheet(source: branch)
                    }
                    .disabled(appState.isBranchOperationRunning)
                }
            } else {
                Button("并入指定分支…") {
                    appState.openMergeIntoBranchSheet(source: branch)
                }
                .disabled(appState.isBranchOperationRunning)
            }

            Divider()

            if let otherWT {
                Button("在 Worktree 中打开 (\(otherWT.displayName))") {
                    appState.openWorktree(otherWT, inNewTab: true)
                }
            } else {
                if staleWT != nil {
                    Button("清理失效 Worktree 记录 (Prune)") {
                        appState.pruneWorktrees()
                    }
                }
                Button("在新建 Worktree 中检出…") {
                    appState.openNewWorktreeSheet(branch: branch)
                }
            }

            Button("基于此分支新建分支…") {
                appState.newBranchStartPoint = branch.name
                appState.isNewBranchSheetOpen = true
            }

            Button("复制分支名") {
                appState.copyToClipboard(branch.name, label: "已复制分支名")
            }

            if !branch.isCurrent && !branch.isRemote {
                Divider()
                Button("删除分支") {
                    appState.deleteBranch(branch, force: false)
                }
                Button("强制删除分支 (-D)", role: .destructive) {
                    appState.requestForceDeleteBranch(branch)
                }
            }
        }
    }
}

private struct SidebarTagRow: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.veinFontScale) private var fontScale
    let tag: TagInfo
    @State private var isHovered = false

    private var isSidebarSelected: Bool {
        appState.selectedSidebarRefID == "tag:\(tag.name)" && appState.activeTab == .history
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "tag")
                .font(.system(size: 9.5 * fontScale))
                .foregroundColor(VeinTheme.modText)
                .frame(width: 13)
            Text(tag.name)
                .font(.system(size: 11.4 * fontScale, weight: isSidebarSelected ? .semibold : .regular, design: .monospaced))
                .foregroundColor(isSidebarSelected ? VeinTheme.textPrimary : VeinTheme.textSecondary)
                .lineLimit(1)
            Spacer()
            Text(tag.commitHash)
                .font(.system(size: 9.8 * fontScale, design: .monospaced))
                .foregroundColor(VeinTheme.textMuted)
        }
        .padding(.horizontal, 12)
        .frame(height: ceil(25 * fontScale))
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isSidebarSelected ? VeinTheme.selectedRow : (isHovered ? VeinTheme.hover : Color.clear))
        )
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture {
            appState.locateTagInHistory(tag)
        }
        .contextMenu {
            Button("在历史图谱中定位提交") { appState.locateTagInHistory(tag) }
            Button("推送标签到 origin") { appState.pushTag(tag) }
            Button("复制标签名") { appState.copyToClipboard(tag.name, label: "已复制标签名") }
            Divider()
            Button("删除本地标签", role: .destructive) { appState.requestDeleteTag(tag) }
        }
    }
}

private struct SidebarStashRow: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.veinFontScale) private var fontScale
    let stash: StashEntry
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "tray")
                .font(.system(size: 9.8 * fontScale))
                .foregroundColor(VeinTheme.textMuted)
                .frame(width: 13)
            Text(stash.message)
                .font(.system(size: 11.3 * fontScale))
                .foregroundColor(VeinTheme.textSecondary)
                .lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 12)
        .frame(height: ceil(25 * fontScale))
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isHovered ? VeinTheme.hover : Color.clear)
        )
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture { appState.openStashPreview(stash) }
        .contextMenu {
            Button("预览贮藏改动") { appState.openStashPreview(stash) }
            Button("应用贮藏 (Apply)") { appState.applyStash(stash) }
            Button("弹出贮藏 (Pop)") { appState.popStash(stash) }
            Divider()
            Button("删除贮藏 (Drop)", role: .destructive) { appState.requestDropStash(stash) }
        }
    }
}

// MARK: - 更新并入指定分支弹窗

struct MergeIntoBranchSheet: View {
    @EnvironmentObject var appState: AppState
    let request: MergeBranchRequest

    @State private var selectedSourceID: String = ""
    @State private var selectedTargetID: String = ""
    @State private var updateTargetFirst: Bool = true
    @State private var pushTargetAfter: Bool = false
    @State private var returnToOriginalBranch: Bool = true

    private var allSourceCandidates: [BranchInfo] {
        appState.branches
    }

    private var localTargetCandidates: [BranchInfo] {
        appState.branches.filter { !$0.isRemote && $0.id != selectedSourceID }
    }

    private var selectedSource: BranchInfo? {
        allSourceCandidates.first(where: { $0.id == selectedSourceID })
    }

    private var selectedTarget: BranchInfo? {
        localTargetCandidates.first(where: { $0.id == selectedTargetID })
    }

    private var needsCleanWorktreeWarning: Bool {
        guard let target = selectedTarget else { return false }
        return !target.isCurrent && appState.status.hasChanges
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerSection
            branchPickerCard
            optionsSection
            if needsCleanWorktreeWarning {
                warningBanner
            }
            footerButtons
        }
        .padding(18)
        .frame(width: 410)
        .background(VeinTheme.sidebar)
        .onAppear {
            selectedSourceID = request.sourceBranch.id
            if let suggested = request.suggestedTarget, suggested.id != request.sourceBranch.id {
                selectedTargetID = suggested.id
            } else if let current = appState.branches.first(where: { $0.isCurrent && !$0.isRemote && $0.id != request.sourceBranch.id }) {
                selectedTargetID = current.id
            } else if let firstLocal = appState.branches.first(where: { !$0.isRemote && $0.id != request.sourceBranch.id }) {
                selectedTargetID = firstLocal.id
            }
        }
        .onChange(of: selectedSourceID) { _, newSource in
            if selectedTargetID == newSource {
                selectedTargetID = localTargetCandidates.first?.id ?? ""
            }
        }
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Image(systemName: "arrow.triangle.merge")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(VeinTheme.accent)
                Text("合并到指定分支")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(VeinTheme.textPrimary)
            }

            Text("可将任意分支更新并直接并入指定目标本地分支，合并完成后自动切回你当前的开发分支。")
                .font(.system(size: 11.4))
                .foregroundColor(VeinTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var branchPickerCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("源分支（要合入的内容）")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(VeinTheme.textSecondary)
                Picker("", selection: $selectedSourceID) {
                    ForEach(allSourceCandidates) { branch in
                        Text(branchLabel(branch)).tag(branch.id)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity)
                .disabled(appState.isMergingBranches)
            }

            AnimatedMergeFlowConnector(
                isActive: appState.isMergingBranches,
                statusText: appState.activeOperation?.title
            )
            .animation(.spring(response: 0.28, dampingFraction: 0.84), value: appState.isMergingBranches)

            VStack(alignment: .leading, spacing: 4) {
                Text("目标分支（接收合并的本地分支）")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(VeinTheme.textSecondary)
                Picker("", selection: $selectedTargetID) {
                    ForEach(localTargetCandidates) { branch in
                        Text(branchLabel(branch)).tag(branch.id)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity)
                .disabled(appState.isMergingBranches)
            }
        }
        .padding(12)
        .background(VeinTheme.canvas)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(appState.isMergingBranches ? VeinTheme.accent.opacity(0.35) : VeinTheme.hairline, lineWidth: 1)
        )
    }

    private var optionsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("合并前先拉取并快进更新相关分支", isOn: $updateTargetFirst)
                .toggleStyle(.checkbox)
                .controlSize(.small)
                .font(.system(size: 11.8))

            Toggle("合并成功后自动推送目标分支到远程", isOn: $pushTargetAfter)
                .toggleStyle(.checkbox)
                .controlSize(.small)
                .font(.system(size: 11.8))

            if let target = selectedTarget, !target.isCurrent {
                Toggle("合并完成后自动切回原分支（\(appState.status.branchName)）", isOn: $returnToOriginalBranch)
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                    .font(.system(size: 11.8))
            }
        }
        .disabled(appState.isMergingBranches)
        .opacity(appState.isMergingBranches ? 0.65 : 1)
    }

    private var warningBanner: some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundColor(VeinTheme.modText)
            Text("当前工作区有未提交改动，切换目标分支前建议先提交或贮藏（⌥⌘S）。")
                .font(.system(size: 11))
                .foregroundColor(VeinTheme.modText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(8)
        .background(VeinTheme.modText.opacity(0.11))
        .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
    }

    private var footerButtons: some View {
        HStack {
            Spacer()
            Button("取消") {
                appState.mergeBranchRequest = nil
            }
            .keyboardShortcut(.escape, modifiers: [])
            .disabled(appState.isMergingBranches)

            Button {
                guard let src = selectedSource, let dst = selectedTarget else { return }
                appState.executeMergeBranch(
                    source: src,
                    into: dst,
                    updateTargetFirst: updateTargetFirst,
                    pushTargetAfter: pushTargetAfter,
                    returnToOriginalBranch: returnToOriginalBranch
                )
            } label: {
                HStack(spacing: 6) {
                    if appState.isMergingBranches {
                        VeinSpinnerRing(color: .white, size: 11.5, lineWidth: 1.7)
                        Text("合并中…")
                    } else {
                        Text("执行合并")
                    }
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(
                    (selectedSource == nil || selectedTarget == nil)
                        ? VeinTheme.accent.opacity(0.35)
                        : VeinTheme.accent
                )
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.return, modifiers: [])
            .disabled(selectedSource == nil || selectedTarget == nil || appState.isMergingBranches)
        }
    }

    private func branchLabel(_ branch: BranchInfo) -> String {
        var text = branch.name
        if branch.isCurrent { text += "（当前）" }
        if branch.behind > 0 { text += " ↓\(branch.behind)" }
        if branch.ahead > 0 { text += " ↑\(branch.ahead)" }
        return text
    }
}
