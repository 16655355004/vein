import SwiftUI

// MARK: - Repository Switcher Popover

struct RepoSwitcherPopover: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var workspace: WorkspaceManager

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("仓库列表（点击在新标签页打开/切换）")
                    .font(.system(size: 10.2, weight: .semibold))
                    .foregroundColor(VeinTheme.textMuted)
                Spacer()
                HStack(spacing: 10) {
                    Button {
                        appState.isRepoPopoverOpen = false
                        appState.isCloneSheetOpen = true
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.down.to.line")
                                .font(.system(size: 9.5, weight: .semibold))
                            Text("克隆…")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundColor(VeinTheme.textSecondary)
                    }
                    .buttonStyle(.plain)

                    Button {
                        appState.isRepoPopoverOpen = false
                        workspace.openRepositoryDialog(inNewTab: true)
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "plus")
                                .font(.system(size: 10, weight: .semibold))
                            Text("打开…")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundColor(VeinTheme.accent)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Rectangle().fill(VeinTheme.hairline).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    if appState.worktrees.count > 1 {
                        HStack {
                            Text("当前仓库 Worktrees")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(VeinTheme.textMuted)
                            Spacer()
                            Button {
                                appState.isRepoPopoverOpen = false
                                appState.openNewWorktreeSheet()
                            } label: {
                                HStack(spacing: 2) {
                                    Image(systemName: "plus")
                                        .font(.system(size: 9, weight: .semibold))
                                    Text("新建")
                                        .font(.system(size: 10.2, weight: .medium))
                                }
                                .foregroundColor(VeinTheme.accent)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 10)
                        .padding(.top, 4)
                        .padding(.bottom, 2)

                        ForEach(appState.worktrees) { wt in
                            let isOpenInTab = workspace.isPathOpenInTab(wt.path)
                            let branchMissing = appState.isWorktreeBranchDeleted(wt)
                            let subtitleText: String = {
                                if let branch = wt.branchName {
                                    return branchMissing ? "\(branch)（分支已删除）" : branch
                                }
                                if wt.isDetached {
                                    return wt.shortHash.isEmpty ? "分离 HEAD" : "分离 HEAD (\(wt.shortHash))"
                                }
                                return wt.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
                            }()
                            Button {
                                appState.isRepoPopoverOpen = false
                                if !wt.isCurrent {
                                    appState.openWorktree(wt, inNewTab: true)
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(wt.isCurrent ? VeinTheme.accent : (isOpenInTab ? VeinTheme.addText : Color.clear))
                                        .frame(width: 6, height: 6)

                                    Image(systemName: wt.isMain ? "folder.fill" : "square.on.square")
                                        .font(.system(size: 10.5))
                                        .foregroundColor(wt.isCurrent ? VeinTheme.accent : VeinTheme.textMuted)

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(wt.displayName)
                                            .font(.system(size: 12, weight: wt.isCurrent ? .semibold : .medium))
                                            .foregroundColor(wt.isPrunable ? VeinTheme.textMuted : VeinTheme.textPrimary)
                                            .lineLimit(1)
                                        Text(subtitleText)
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundColor(branchMissing ? VeinTheme.modText : VeinTheme.textMuted)
                                            .lineLimit(1)
                                    }

                                    Spacer()

                                    if wt.isMain {
                                        Text("主工作树")
                                            .font(.system(size: 9.2, weight: .medium))
                                            .foregroundColor(VeinTheme.textMuted)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1.5)
                                            .background(VeinTheme.elevated)
                                            .clipShape(Capsule())
                                    } else if wt.isPrunable {
                                        Text("失效")
                                            .font(.system(size: 9.2, weight: .semibold))
                                            .foregroundColor(VeinTheme.modText)
                                    } else if branchMissing {
                                        Text("分支已删")
                                            .font(.system(size: 9.2, weight: .semibold))
                                            .foregroundColor(VeinTheme.modText)
                                    } else if wt.isLocked {
                                        Image(systemName: "lock.fill")
                                            .font(.system(size: 9.5))
                                            .foregroundColor(VeinTheme.modText)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(wt.isCurrent ? VeinTheme.selectedRow : Color.clear)
                                .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }

                        Rectangle()
                            .fill(VeinTheme.hairline)
                            .frame(height: 1)
                            .padding(.vertical, 5)
                            .padding(.horizontal, 6)
                    }

                    if workspace.recentRepos.isEmpty {
                        Text("暂无最近打开的仓库")
                            .font(.system(size: 12))
                            .foregroundColor(VeinTheme.textMuted)
                            .padding(16)
                    } else {
                        ForEach(workspace.recentRepos) { repo in
                            let isCurrent = appState.currentRepo?.path == repo.path
                            let isOpenInTab = workspace.tabs.contains(where: { $0.currentRepo?.path == repo.path })
                            Button {
                                appState.isRepoPopoverOpen = false
                                workspace.openRepository(at: repo.url, inNewTab: true)
                            } label: {
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(isCurrent ? VeinTheme.accent : (isOpenInTab ? VeinTheme.addText : Color.clear))
                                        .frame(width: 6, height: 6)

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(repo.name)
                                            .font(.system(size: 12.2, weight: isCurrent ? .semibold : .medium))
                                            .foregroundColor(VeinTheme.textPrimary)
                                        Text(repo.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                                            .font(.system(size: 10.2, design: .monospaced))
                                            .foregroundColor(VeinTheme.textMuted)
                                            .lineLimit(1)
                                            .truncationMode(.head)
                                    }

                                    Spacer()

                                    if isOpenInTab && !isCurrent {
                                        Text("已打开")
                                            .font(.system(size: 9.5, weight: .medium))
                                            .foregroundColor(VeinTheme.addText)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1.5)
                                            .background(VeinTheme.addText.opacity(0.13))
                                            .clipShape(Capsule())
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(isCurrent ? VeinTheme.selectedRow : Color.clear)
                                .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("在新标签页打开") {
                                    appState.isRepoPopoverOpen = false
                                    workspace.openRepository(at: repo.url, inNewTab: true)
                                }
                                Button("在当前标签页打开") {
                                    appState.isRepoPopoverOpen = false
                                    workspace.openRepository(at: repo.url, inNewTab: false)
                                }
                                Divider()
                                Button("从最近列表移除", role: .destructive) {
                                    workspace.removeRecentRepo(repo)
                                }
                            }
                        }
                    }
                }
                .padding(6)
            }
            .frame(height: min(max(CGFloat(workspace.recentRepos.count) * 44 + 14, 96), 260))

            Rectangle().fill(VeinTheme.hairline).frame(height: 1)

            HStack(spacing: 12) {
                Button {
                    appState.isRepoPopoverOpen = false
                    appState.revealInFinder()
                } label: {
                    Label("访达", systemImage: "folder")
                        .font(.system(size: 11.2))
                        .foregroundColor(VeinTheme.textSecondary)
                }
                .buttonStyle(.plain)

                Button {
                    appState.isRepoPopoverOpen = false
                    appState.openInTerminal()
                } label: {
                    Label("终端", systemImage: "terminal")
                        .font(.system(size: 11.2))
                        .foregroundColor(VeinTheme.textSecondary)
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    appState.isRepoPopoverOpen = false
                    appState.initializeRepositoryDialog()
                } label: {
                    Text("初始化新仓库…")
                        .font(.system(size: 11.2))
                        .foregroundColor(VeinTheme.textSecondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .frame(width: 310)
        .background(VeinTheme.sidebar)
    }
}

// MARK: - Branch & Stash Manager Popover

struct BranchAndStashPopover: View {
    @EnvironmentObject var appState: AppState
    @State private var filter = ""
    @State private var section: SectionTab = .branches

    enum SectionTab: String, CaseIterable {
        case branches = "分支"
        case stashes = "贮藏"
        case tags = "标签"
    }

    private var filteredBranches: [BranchInfo] {
        let q = filter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return appState.branches }
        return appState.branches.filter { $0.name.lowercased().contains(q) }
    }

    private var filteredTags: [TagInfo] {
        let q = filter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return appState.tags }
        return appState.tags.filter {
            $0.name.lowercased().contains(q) || $0.message.lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top segmented + New Branch button
            HStack(spacing: 8) {
                HStack(spacing: 2) {
                    ForEach(SectionTab.allCases, id: \.self) { tab in
                        let active = section == tab
                        Button {
                            if section != tab {
                                section = tab
                                filter = ""
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(tab.rawValue)
                                    .font(.system(size: 11.2, weight: active ? .semibold : .medium))
                                if tab == .stashes && !appState.stashes.isEmpty {
                                    Text("\(appState.stashes.count)")
                                        .font(.system(size: 9.8, weight: .semibold).monospacedDigit())
                                        .foregroundColor(VeinTheme.accent)
                                } else if tab == .tags && !appState.tags.isEmpty {
                                    Text("\(appState.tags.count)")
                                        .font(.system(size: 9.8, weight: .semibold).monospacedDigit())
                                        .foregroundColor(VeinTheme.modText)
                                }
                            }
                            .foregroundColor(active ? VeinTheme.textPrimary : VeinTheme.textSecondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(active ? VeinTheme.elevated : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(VeinTheme.canvas)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                Spacer()

                if section == .branches {
                    Button {
                        appState.isBranchPopoverOpen = false
                        appState.newBranchStartPoint = nil
                        appState.isNewBranchSheetOpen = true
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "plus")
                                .font(.system(size: 10, weight: .semibold))
                            Text("新建")
                                .font(.system(size: 11.2, weight: .medium))
                        }
                        .foregroundColor(VeinTheme.accent)
                    }
                    .buttonStyle(.plain)
                } else if section == .stashes {
                    Button {
                        appState.isBranchPopoverOpen = false
                        appState.stashChanges()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "tray.and.arrow.down")
                                .font(.system(size: 10, weight: .semibold))
                            Text("贮藏")
                                .font(.system(size: 11.2, weight: .medium))
                        }
                        .foregroundColor(appState.status.hasChanges ? VeinTheme.accent : VeinTheme.textMuted)
                    }
                    .buttonStyle(.plain)
                    .disabled(!appState.status.hasChanges)
                } else if let headCommit = appState.commits.first {
                    Button {
                        appState.isBranchPopoverOpen = false
                        appState.openNewTagSheet(for: headCommit)
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "tag")
                                .font(.system(size: 10, weight: .semibold))
                            Text("打标")
                                .font(.system(size: 11.2, weight: .medium))
                        }
                        .foregroundColor(VeinTheme.accent)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(10)

            if section == .branches || section == .tags {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundColor(VeinTheme.textMuted)
                    TextField(section == .branches ? "搜索分支…" : "搜索标签…", text: $filter)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundColor(VeinTheme.textPrimary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(VeinTheme.canvas)
                .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        .stroke(VeinTheme.hairline, lineWidth: 1)
                )
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
            }

            Rectangle().fill(VeinTheme.hairline).frame(height: 1)

            if section == .branches {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(filteredBranches) { branch in
                            BranchRowItem(branch: branch)
                        }
                    }
                    .padding(6)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if section == .stashes {
                if appState.stashes.isEmpty {
                    VStack(spacing: 6) {
                        Spacer()
                        Text("暂无贮藏")
                            .font(.system(size: 12.2, weight: .medium))
                            .foregroundColor(VeinTheme.textSecondary)
                        Text("按 ⌥⌘S 可临时贮藏当前改动")
                            .font(.system(size: 11))
                            .foregroundColor(VeinTheme.textMuted)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(appState.stashes) { stash in
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(stash.message)
                                            .font(.system(size: 11.8, weight: .medium))
                                            .foregroundColor(VeinTheme.textPrimary)
                                            .lineLimit(1)
                                        Text("\(stash.ref) · \(stash.relativeDate)")
                                            .font(.system(size: 10.2, design: .monospaced))
                                            .foregroundColor(VeinTheme.textMuted)
                                    }
                                    Spacer()
                                    Button("预览") { appState.openStashPreview(stash) }
                                        .buttonStyle(.plain)
                                        .font(.system(size: 10.6, weight: .medium))
                                        .foregroundColor(VeinTheme.textSecondary)
                                    Button("应用") { appState.applyStash(stash) }
                                        .buttonStyle(.plain)
                                        .font(.system(size: 10.6, weight: .medium))
                                        .foregroundColor(VeinTheme.textSecondary)
                                    Button("弹出") { appState.popStash(stash) }
                                        .buttonStyle(.plain)
                                        .font(.system(size: 10.6, weight: .medium))
                                        .foregroundColor(VeinTheme.accent)
                                    Button("删除") {
                                        appState.isBranchPopoverOpen = false
                                        appState.requestDropStash(stash)
                                    }
                                        .buttonStyle(.plain)
                                        .font(.system(size: 10.6, weight: .medium))
                                        .foregroundColor(VeinTheme.delText)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(VeinTheme.elevated.opacity(0.6))
                                .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                                .contentShape(Rectangle())
                                .onTapGesture { appState.openStashPreview(stash) }
                            }
                        }
                        .padding(6)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                if filteredTags.isEmpty {
                    VStack(spacing: 6) {
                        Spacer()
                        Text(appState.tags.isEmpty ? "暂无标签" : "未找到匹配的标签")
                            .font(.system(size: 12.2, weight: .medium))
                            .foregroundColor(VeinTheme.textSecondary)
                        Text("在「历史」页右键任意提交可快速创建标签")
                            .font(.system(size: 11))
                            .foregroundColor(VeinTheme.textMuted)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(filteredTags) { tag in
                                HStack(spacing: 8) {
                                    Image(systemName: "tag.fill")
                                        .font(.system(size: 9.5))
                                        .foregroundColor(VeinTheme.modText)
                                    VStack(alignment: .leading, spacing: 1.5) {
                                        Text(tag.name)
                                            .font(.system(size: 11.8, weight: .semibold, design: .monospaced))
                                            .foregroundColor(VeinTheme.textPrimary)
                                            .lineLimit(1)
                                        Text("\(tag.commitHash)\(tag.relativeDate.isEmpty ? "" : " · \(tag.relativeDate)")")
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundColor(VeinTheme.textMuted)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Button("推送") { appState.pushTag(tag) }
                                        .buttonStyle(.plain)
                                        .font(.system(size: 10.6, weight: .medium))
                                        .foregroundColor(VeinTheme.accent)
                                    Button("删除") {
                                        appState.isBranchPopoverOpen = false
                                        appState.requestDeleteTag(tag)
                                    }
                                        .buttonStyle(.plain)
                                        .font(.system(size: 10.6, weight: .medium))
                                        .foregroundColor(VeinTheme.delText)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6.5)
                                .background(VeinTheme.elevated.opacity(0.6))
                                .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    appState.isBranchPopoverOpen = false
                                    appState.locateTagInHistory(tag)
                                }
                                .help(tag.message.isEmpty ? tag.name : tag.message)
                            }
                        }
                        .padding(6)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .frame(width: 356, height: 380)
        .background(VeinTheme.sidebar)
    }
}

private struct BranchRowItem: View {
    @EnvironmentObject var appState: AppState
    let branch: BranchInfo
    @State private var isHovered = false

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

        HStack(spacing: 8) {
            Group {
                if let activeOp {
                    VeinSpinnerRing(color: activeOp.kind.tintColor, size: 12, lineWidth: 1.7)
                } else if let feedback = completionFeedback {
                    Image(systemName: feedback.isSuccess ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(feedback.isSuccess ? VeinTheme.addText : VeinTheme.delText)
                } else {
                    Image(systemName: branch.isCurrent ? "checkmark" : (branch.isRemote ? "cloud" : "arrow.triangle.branch"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(branch.isCurrent ? VeinTheme.accent : VeinTheme.textMuted)
                }
            }
            .frame(width: 14, height: 14)

            Text(branch.name)
                .font(.system(size: 12, weight: (branch.isCurrent || activeOp != nil) ? .semibold : .regular, design: .monospaced))
                .foregroundColor((branch.isCurrent || activeOp != nil) ? VeinTheme.textPrimary : VeinTheme.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)

            if let otherWT {
                Image(systemName: "square.on.square")
                    .font(.system(size: 9.2))
                    .foregroundColor(VeinTheme.accent.opacity(0.85))
                    .help("已在 Worktree「\(otherWT.displayName)」检出")
            } else if let staleWT {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 9.2))
                    .foregroundColor(VeinTheme.modText.opacity(0.9))
                    .help("原 Worktree「\(staleWT.displayName)」目录已不存在，切换或删除分支时将自动清理失效记录")
            }

            Spacer()

            if let activeOp {
                BranchActivityPill(kind: activeOp.kind, label: activeOp.roleBadge(for: branch))
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
            } else if let feedback = completionFeedback {
                BranchCompletionPill(feedback: feedback)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
            } else if !branch.isCurrent && isHovered {
                HStack(spacing: 4) {
                    if !branch.isRemote && branch.behind > 0 {
                        Button("更新↓\(branch.behind)") {
                            appState.updateBranchFastForward(branch)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundColor(VeinTheme.modText)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 2)
                        .background(VeinTheme.modText.opacity(0.15))
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .disabled(appState.isBranchOperationRunning)
                        .help("不切分支，快进更新 \(branch.name)")
                    }

                    Button("并入…") {
                        appState.openMergeIntoBranchSheet(source: branch)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.2, weight: .medium))
                    .foregroundColor(VeinTheme.accent)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(VeinTheme.elevated)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .disabled(appState.isBranchOperationRunning)
                    .help("将 \(branch.name) 并入指定分支")

                    if !branch.isRemote {
                        Button {
                            appState.deleteBranch(branch)
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 10))
                                .foregroundColor(VeinTheme.delText)
                        }
                        .buttonStyle(.plain)
                        .padding(3)
                    }
                }
            } else {
                HStack(spacing: 5) {
                    if !branch.isRemote && branch.ahead > 0 {
                        Text("\(branch.ahead)↑")
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                            .foregroundColor(VeinTheme.addText)
                    }
                    if !branch.isRemote && branch.behind > 0 {
                        Text("\(branch.behind)↓")
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                            .foregroundColor(VeinTheme.modText)
                    }
                    Text(branch.commitHash)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(VeinTheme.textMuted)
                }
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 30)
        .background {
            if let activeOp {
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
                    .fill(branch.isCurrent ? VeinTheme.selectedRow : (isHovered ? VeinTheme.hover : Color.clear))
            }
        }
        .contentShape(Rectangle())
        .animation(.easeInOut(duration: 0.2), value: activeOp?.id)
        .animation(.easeInOut(duration: 0.2), value: completionFeedback?.id)
        .onHover { isHovered = $0 }
        .onTapGesture {
            if !branch.isCurrent {
                appState.checkoutBranch(branch)
            }
        }
        .contextMenu {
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
                Button("切换到 \(branch.name)") { appState.checkoutBranch(branch) }
                if !branch.isRemote && branch.behind > 0 {
                    Button("先更新再合并到当前分支") {
                        appState.updateAndMergeIntoCurrent(branch)
                    }
                }
                Button("合并到当前分支") { appState.mergeBranch(branch) }
                Button("将当前分支变基到 \(branch.name)") { appState.rebaseBranch(branch) }
            }
            let otherLocalBranches = appState.branches.filter { !$0.isRemote && $0.name != branch.name }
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
                    appState.isBranchPopoverOpen = false
                    appState.openWorktree(otherWT, inNewTab: true)
                }
            } else {
                if staleWT != nil {
                    Button("清理失效 Worktree 记录 (Prune)") {
                        appState.isBranchPopoverOpen = false
                        appState.pruneWorktrees()
                    }
                }
                Button("在新建 Worktree 中检出…") {
                    appState.isBranchPopoverOpen = false
                    appState.openNewWorktreeSheet(branch: branch)
                }
            }
            Button("复制分支名") {
                appState.copyToClipboard(branch.name, label: "已复制分支名")
            }
            if !branch.isCurrent && !branch.isRemote {
                Divider()
                Button("删除分支") { appState.deleteBranch(branch, force: false) }
                Button("强制删除分支 (-D)", role: .destructive) {
                    appState.isBranchPopoverOpen = false
                    appState.requestForceDeleteBranch(branch)
                }
            }
        }
    }
}

// MARK: - New Branch Sheet

struct NewBranchSheet: View {
    @EnvironmentObject var appState: AppState
    @State private var name = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("新建分支")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(VeinTheme.textPrimary)

            if let start = appState.newBranchStartPoint {
                Text("基于提交 \(String(start.prefix(7))) 创建")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundColor(VeinTheme.textSecondary)
            }

            TextField("feature/new-branch", text: $name)
                .textFieldStyle(.plain)
                .font(.system(size: 13, design: .monospaced))
                .foregroundColor(VeinTheme.textPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(VeinTheme.canvas)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(VeinTheme.hairline, lineWidth: 1)
                )
                .focused($isFocused)
                .onSubmit {
                    submit()
                }

            HStack {
                Spacer()
                Button("取消") {
                    appState.isNewBranchSheetOpen = false
                }
                .keyboardShortcut(.escape, modifiers: [])

                Button("创建并切换") {
                    submit()
                }
                .keyboardShortcut(.return, modifiers: [])
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 340)
        .background(VeinTheme.sidebar)
        .onAppear { isFocused = true }
    }

    private func submit() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        appState.createBranch(name: trimmed, startPoint: appState.newBranchStartPoint)
    }
}

// MARK: - AI 提交说明与审查设置弹窗（多厂商预设 + 详略模式 + 自定义规范）

struct AISettingsSheet: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var aiCommit: AICommitService

    @State private var baseURL: String = ""
    @State private var model: String = ""
    @State private var apiKey: String = ""
    @State private var detailLevel: AICommitDetailLevel = .detailed
    @State private var language: AICommitLanguage = .chinese
    @State private var customRules: String = ""
    @State private var redactSensitiveData: Bool = true
    @State private var trustRepoCommitRules: Bool = false
    @FocusState private var focusedField: Field?

    enum Field { case baseURL, model, apiKey, customRules }

    private var isEndpointValid: Bool {
        AIConfig.normalizeCompletionsURL(baseURL) != nil
    }

    private var canSave: Bool {
        isEndpointValid && !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                HStack(spacing: 7) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundColor(VeinTheme.accent)
                    Text("AI 接口与提交风格设置")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundColor(VeinTheme.textPrimary)
                }

                Spacer()
            }

            // 多厂商一键预设（DeepSeek / 通义千问 / OpenAI / Ollama）
            HStack(spacing: 6) {
                Text("快速预设")
                    .font(.system(size: 10.8, weight: .medium))
                    .foregroundColor(VeinTheme.textMuted)
                ForEach(AIProviderPreset.presets) { preset in
                    let matched = baseURL.trimmingCharacters(in: .whitespacesAndNewlines) == preset.baseURL
                    Button {
                        baseURL = preset.baseURL
                        model = preset.model
                    } label: {
                        Text(preset.name)
                            .font(.system(size: 10.6, weight: matched ? .semibold : .medium))
                            .foregroundColor(matched ? VeinTheme.accent : VeinTheme.textSecondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(matched ? VeinTheme.accent.opacity(0.14) : VeinTheme.elevated)
                            .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                    .stroke(matched ? VeinTheme.accent.opacity(0.35) : VeinTheme.hairline, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                fieldBlock(title: "API 地址（兼容 OpenAI 格式）") {
                    TextField("https://api.deepseek.com/v1", text: $baseURL)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.2, design: .monospaced))
                        .foregroundColor(VeinTheme.textPrimary)
                        .focused($focusedField, equals: .baseURL)
                }

                HStack(spacing: 10) {
                    fieldBlock(title: "模型名称") {
                        TextField("deepseek-chat", text: $model)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.2, design: .monospaced))
                            .foregroundColor(VeinTheme.textPrimary)
                            .focused($focusedField, equals: .model)
                    }

                    fieldBlock(title: "API Key（存于钥匙串）") {
                        SecureField("sk-…（Ollama 可留空）", text: $apiKey)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.2, design: .monospaced))
                            .foregroundColor(VeinTheme.textPrimary)
                            .focused($focusedField, equals: .apiKey)
                            .onSubmit { saveAndClose() }
                    }
                }

                // 详略程度 + 输出语言
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("生成详略度")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(VeinTheme.textSecondary)
                        Picker("", selection: $detailLevel) {
                            ForEach(AICommitDetailLevel.allCases) { level in
                                Text(level.label).tag(level)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        Text("输出语言")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(VeinTheme.textSecondary)
                        Picker("", selection: $language) {
                            ForEach(AICommitLanguage.allCases) { lang in
                                Text(lang.label).tag(lang)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 140)
                    }
                }

                Text(detailLevel.description)
                    .font(.system(size: 10.8))
                    .foregroundColor(VeinTheme.textMuted)

                fieldBlock(title: "自定义提交规范（可选）") {
                    TextField("例如：每条正文带模块名、开头加 Emoji 或关联 Jira 单号…", text: $customRules)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.8))
                        .foregroundColor(VeinTheme.textPrimary)
                        .focused($focusedField, equals: .customRules)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Toggle("外发前自动过滤敏感文件（.env / 密钥文件）并脱敏凭据", isOn: $redactSensitiveData)
                        .toggleStyle(.checkbox)
                        .controlSize(.small)
                        .font(.system(size: 11.2))
                        .foregroundColor(VeinTheme.textPrimary)

                    if appState.currentRepo != nil {
                        Toggle(
                            appState.currentRepoHasCommitRulesFile
                                ? "信任并加载当前仓库的 .vein-commit-rules 提交规范"
                                : "允许读取当前仓库的 .vein-commit-rules（默认不信任外部仓库规则）",
                            isOn: $trustRepoCommitRules
                        )
                        .toggleStyle(.checkbox)
                        .controlSize(.small)
                        .font(.system(size: 11.2))
                        .foregroundColor(VeinTheme.textSecondary)
                    }
                }
                .padding(.top, 2)
            }

            if !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isEndpointValid {
                Text("接口地址无效，请使用 https:// 或本机 http://localhost")
                    .font(.system(size: 11))
                    .foregroundColor(VeinTheme.delText)
            }

            HStack {
                Spacer()
                Button("取消") {
                    appState.generateAIAfterSettingsSave = false
                    appState.reviewAIAfterSettingsSave = false
                    appState.isAISettingsSheetOpen = false
                }
                .keyboardShortcut(.escape, modifiers: [])

                Button(appState.generateAIAfterSettingsSave ? "保存并生成" : (appState.reviewAIAfterSettingsSave ? "保存并审查" : "保存")) {
                    saveAndClose()
                }
                .keyboardShortcut(.return, modifiers: [])
                .disabled(!canSave)
            }
            .padding(.top, 2)
        }
        .padding(18)
        .frame(width: 470)
        .background(VeinTheme.sidebar)
        .onAppear {
            baseURL = aiCommit.config.baseURL
            model = aiCommit.config.model
            apiKey = aiCommit.config.apiKey
            detailLevel = aiCommit.config.detailLevel
            language = aiCommit.config.language
            customRules = aiCommit.config.customRules
            redactSensitiveData = aiCommit.config.redactSensitiveData
            if let repoPath = appState.currentRepo?.path {
                trustRepoCommitRules = aiCommit.isRepositoryRulesTrusted(for: repoPath)
            } else {
                trustRepoCommitRules = false
            }
            focusedField = apiKey.isEmpty ? .apiKey : .baseURL
        }
    }

    @ViewBuilder
    private func fieldBlock<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(VeinTheme.textSecondary)
            content()
                .padding(.horizontal, 10)
                .padding(.vertical, 7.5)
                .background(VeinTheme.canvas)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(VeinTheme.hairline, lineWidth: 1)
                )
        }
    }

    private func saveAndClose() {
        guard canSave else { return }
        let shouldGenerate = appState.generateAIAfterSettingsSave
        let shouldReview = appState.reviewAIAfterSettingsSave
        appState.generateAIAfterSettingsSave = false
        appState.reviewAIAfterSettingsSave = false
        aiCommit.saveConfig(
            baseURL: baseURL,
            model: model,
            apiKey: apiKey,
            detailLevel: detailLevel,
            language: language,
            customRules: customRules,
            redactSensitiveData: redactSensitiveData
        )
        if let repoPath = appState.currentRepo?.path {
            aiCommit.setRepositoryRulesTrusted(trustRepoCommitRules, for: repoPath)
        }
        appState.isAISettingsSheetOpen = false
        if shouldGenerate && aiCommit.config.isConfigured {
            appState.generateAICommitMessage()
        } else if shouldReview && aiCommit.config.isConfigured {
            appState.reviewChangesWithAI()
        } else {
            appState.showToast("已保存 AI 接口与提交风格配置")
        }
    }
}

// MARK: - 克隆远程仓库弹窗

struct CloneRepositorySheet: View {
    @EnvironmentObject var appState: AppState
    @State private var remoteURL = ""
    @State private var parentFolder = NSHomeDirectory()
    @State private var folderName = ""
    @State private var userEditedFolderName = false
    @FocusState private var isFocused: Bool

    private var canClone: Bool {
        !remoteURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !folderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !appState.isCloning
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 7) {
                Image(systemName: "arrow.down.to.line.compact")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(VeinTheme.accent)
                Text("克隆远程仓库")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(VeinTheme.textPrimary)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("仓库地址（HTTPS 或 SSH）")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(VeinTheme.textSecondary)
                TextField("https://github.com/user/repo.git", text: $remoteURL)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.2, design: .monospaced))
                    .foregroundColor(VeinTheme.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(VeinTheme.canvas)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(VeinTheme.hairline, lineWidth: 1))
                    .focused($isFocused)
                    .onChange(of: remoteURL) { _, newValue in
                        if !userEditedFolderName {
                            folderName = GitRepository.suggestedRepoName(from: newValue)
                        }
                    }
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("保存位置")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(VeinTheme.textSecondary)
                HStack(spacing: 8) {
                    Text(parentFolder.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        .font(.system(size: 11.8, design: .monospaced))
                        .foregroundColor(VeinTheme.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.head)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7.5)
                        .background(VeinTheme.canvas)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(VeinTheme.hairline, lineWidth: 1))

                    Button("选择…") {
                        pickParentFolder()
                    }
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("目录名称")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(VeinTheme.textSecondary)
                TextField("repo-name", text: $folderName)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.2, design: .monospaced))
                    .foregroundColor(VeinTheme.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7.5)
                    .background(VeinTheme.canvas)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(VeinTheme.hairline, lineWidth: 1))
                    .onChange(of: folderName) { _, newVal in
                        let suggested = GitRepository.suggestedRepoName(from: remoteURL)
                        userEditedFolderName = !newVal.isEmpty && newVal != suggested
                    }
                    .onSubmit { startClone() }
            }

            HStack {
                if appState.isCloning {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("正在克隆仓库…")
                            .font(.system(size: 11.2))
                            .foregroundColor(VeinTheme.textSecondary)
                    }
                }
                Spacer()
                Button("取消") {
                    appState.isCloneSheetOpen = false
                }
                .keyboardShortcut(.escape, modifiers: [])
                .disabled(appState.isCloning)

                Button("克隆并打开") {
                    startClone()
                }
                .keyboardShortcut(.return, modifiers: [])
                .disabled(!canClone)
            }
        }
        .padding(18)
        .frame(width: 420)
        .background(VeinTheme.sidebar)
        .onAppear {
            if let current = appState.currentRepo {
                parentFolder = current.url.deletingLastPathComponent().path
            }
            isFocused = true
        }
    }

    private func pickParentFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "选择目录"
        if panel.runModal() == .OK, let url = panel.url {
            parentFolder = url.path
        }
    }

    private func startClone() {
        guard canClone else { return }
        let dest = URL(fileURLWithPath: parentFolder)
            .appendingPathComponent(folderName.trimmingCharacters(in: .whitespacesAndNewlines))
        appState.cloneRepository(remoteURL: remoteURL, destinationURL: dest)
    }
}

// MARK: - 新建标签弹窗

struct NewTagSheet: View {
    @EnvironmentObject var appState: AppState
    @State private var tagName = ""
    @State private var message = ""
    @State private var pushToOrigin = false
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("新建标签")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(VeinTheme.textPrimary)

            if let commit = appState.tagTargetCommit {
                Text("目标提交：\(commit.shortHash) · \(commit.subject)")
                    .font(.system(size: 11.2))
                    .foregroundColor(VeinTheme.textSecondary)
                    .lineLimit(1)
            }

            TextField("例如 v1.2.0", text: $tagName)
                .textFieldStyle(.plain)
                .font(.system(size: 13, design: .monospaced))
                .foregroundColor(VeinTheme.textPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(VeinTheme.canvas)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(VeinTheme.hairline, lineWidth: 1))
                .focused($isFocused)
                .onSubmit { submit() }

            TextField("附注说明（可选，留空则创建轻量标签）", text: $message)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .foregroundColor(VeinTheme.textPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 7.5)
                .background(VeinTheme.canvas)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(VeinTheme.hairline, lineWidth: 1))

            Toggle("创建后立即推送到 origin", isOn: $pushToOrigin)
                .toggleStyle(.checkbox)
                .controlSize(.small)
                .font(.system(size: 11.5))

            HStack {
                Spacer()
                Button("取消") {
                    appState.isNewTagSheetOpen = false
                    appState.tagTargetCommit = nil
                }
                .keyboardShortcut(.escape, modifiers: [])

                Button("创建标签") {
                    submit()
                }
                .keyboardShortcut(.return, modifiers: [])
                .disabled(tagName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 360)
        .background(VeinTheme.sidebar)
        .onAppear { isFocused = true }
    }

    private func submit() {
        let trimmed = tagName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        appState.createTag(name: trimmed, message: message, pushToOrigin: pushToOrigin)
    }
}

// MARK: - Stash 改动预览弹窗

struct StashPreviewSheet: View {
    @EnvironmentObject var appState: AppState
    @State private var dummySelection: Set<Int> = []

    var body: some View {
        if let preview = appState.stashPreview {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(preview.stash.message)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(VeinTheme.textPrimary)
                            .lineLimit(1)
                        Text("\(preview.stash.ref) · \(preview.stash.relativeDate) · \(preview.files.count) 个文件")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(VeinTheme.textMuted)
                    }

                    Spacer()

                    Button("应用") {
                        appState.applyStash(preview.stash)
                        appState.stashPreview = nil
                    }
                    Button("弹出") {
                        appState.popStash(preview.stash)
                        appState.stashPreview = nil
                    }
                    Button("关闭") {
                        appState.stashPreview = nil
                    }
                    .keyboardShortcut(.escape, modifiers: [])
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(VeinTheme.sidebar)

                Rectangle().fill(VeinTheme.hairline).frame(height: 1)

                if preview.isLoading {
                    VStack {
                        Spacer()
                        ProgressView("正在加载贮藏内容…")
                            .controlSize(.small)
                        Spacer()
                    }
                } else if preview.files.isEmpty {
                    DiffPlaceholderView(icon: "tray", title: "此贮藏没有文件改动", subtitle: preview.stash.ref)
                } else {
                    ScrollView(.vertical, showsIndicators: true) {
                        LazyVStack(alignment: .leading, spacing: 1) {
                            ForEach(preview.files) { file in
                                let active = preview.selectedFile?.id == file.id
                                Button {
                                    appState.selectStashPreviewFile(file)
                                } label: {
                                    HStack(spacing: 7) {
                                        Text(file.kind.label)
                                            .font(.system(size: 9.2, weight: .bold, design: .monospaced))
                                            .foregroundColor(VeinTheme.statusColor(for: file.kind))
                                            .frame(width: 16, height: 16)
                                            .background(VeinTheme.statusColor(for: file.kind).opacity(0.14))
                                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                        Text(file.fileName)
                                            .font(.system(size: 11.4, weight: active ? .semibold : .medium))
                                            .foregroundColor(active ? VeinTheme.textPrimary : VeinTheme.textSecondary)
                                            .lineLimit(1)
                                        if !file.directoryPath.isEmpty {
                                            Text(file.directoryPath)
                                                .font(.system(size: 10.4, design: .monospaced))
                                                .foregroundColor(VeinTheme.textMuted)
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                        }
                                        Spacer(minLength: 8)
                                        if !file.isBinary && (file.additions > 0 || file.deletions > 0) {
                                            HStack(spacing: 4) {
                                                if file.additions > 0 {
                                                    Text("+\(file.additions)").foregroundColor(VeinTheme.addText)
                                                }
                                                if file.deletions > 0 {
                                                    Text("-\(file.deletions)").foregroundColor(VeinTheme.delText)
                                                }
                                            }
                                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                                        }
                                    }
                                    .padding(.horizontal, 8)
                                    .frame(height: 25)
                                    .background(active ? VeinTheme.selectedRow : Color.clear)
                                    .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                            .stroke(active ? VeinTheme.accent.opacity(0.38) : Color.clear, lineWidth: 1)
                                    )
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help(file.path)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                    }
                    .scrollIndicators(.visible)
                    .frame(height: min(max(CGFloat(preview.files.count) * 26 + 12, 38), 144))
                    .background(VeinTheme.sidebar.opacity(0.5))

                    Rectangle().fill(VeinTheme.hairline).frame(height: 1)

                    if let diff = preview.diff, !diff.hunks.isEmpty {
                        NativeDiffView(
                            diff: diff,
                            mode: appState.diffDisplayMode,
                            isInteractive: false,
                            selectedLineIDs: $dummySelection
                        )
                    } else {
                        DiffPlaceholderView(icon: "doc.plaintext", title: "无可预览的文本差异", subtitle: preview.selectedFile?.path ?? "")
                    }
                }
            }
            .frame(minWidth: 740, minHeight: 500)
            .background(VeinTheme.canvas)
        }
    }
}

// MARK: - AI 提交前代码审查结果弹窗

struct AIReviewSheet: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var aiCommit: AICommitService

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.shield.fill")
                    .font(.system(size: 14))
                    .foregroundColor(VeinTheme.accent)
                Text("AI 提交前代码审查")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundColor(VeinTheme.textPrimary)
                Text(aiCommit.config.model)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundColor(VeinTheme.textMuted)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(VeinTheme.elevated)
                    .clipShape(RoundedRectangle(cornerRadius: 4.5))

                Spacer()

                if !aiCommit.isReviewing && !appState.aiReviewResult.isEmpty {
                    Button("复制报告") {
                        appState.copyToClipboard(appState.aiReviewResult, label: "已复制审查报告")
                    }
                    .font(.system(size: 11.2))
                }

                Button("关闭") {
                    if aiCommit.isReviewing {
                        aiCommit.cancelReview()
                    }
                    appState.isAIReviewSheetOpen = false
                }
                .keyboardShortcut(.escape, modifiers: [])
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(VeinTheme.sidebar)

            Rectangle().fill(VeinTheme.hairline).frame(height: 1)

            if aiCommit.isReviewing {
                VStack(spacing: 12) {
                    Spacer()
                    ProgressView()
                        .controlSize(.regular)
                    Text("正在分析当前变更中的潜在风险与边界条件…")
                        .font(.system(size: 12.2))
                        .foregroundColor(VeinTheme.textSecondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = appState.aiReviewError {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 24, weight: .light))
                        .foregroundColor(VeinTheme.delText)
                    Text(error)
                        .font(.system(size: 12.2))
                        .foregroundColor(VeinTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                    HStack(spacing: 8) {
                        Button("重试") { appState.reviewChangesWithAI() }
                        Button("AI 设置…") {
                            appState.isAIReviewSheetOpen = false
                            appState.openAISettings(autoReviewOnSave: true)
                        }
                    }
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    Text(appState.aiReviewResult)
                        .font(.system(size: 12.8))
                        .lineSpacing(5)
                        .foregroundColor(VeinTheme.textPrimary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                }
            }
        }
        .frame(width: 540, height: 400)
        .background(VeinTheme.canvas)
    }
}

// MARK: - 新版本更新日志预览弹窗

struct UpdateReleaseNotesSheet: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var updater: AppUpdaterService

    private var activeRelease: AppReleaseInfo? {
        updater.readyRelease ?? updater.availableRelease
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                    .font(.system(size: 15))
                    .foregroundColor(VeinTheme.addText)
                Text(activeRelease.map { "Vein v\($0.version) 更新说明" } ?? "更新说明")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundColor(VeinTheme.textPrimary)
                Spacer()
                Text("当前 v\(updater.currentVersion)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(VeinTheme.textMuted)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(VeinTheme.sidebar)

            Rectangle().fill(VeinTheme.hairline).frame(height: 1)

            ScrollView {
                Text(activeRelease?.releaseNotes.isEmpty == false ? activeRelease!.releaseNotes : "暂无详细更新日志。")
                    .font(.system(size: 12.4))
                    .lineSpacing(4)
                    .foregroundColor(VeinTheme.textPrimary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }

            Rectangle().fill(VeinTheme.hairline).frame(height: 1)

            HStack {
                if let release = activeRelease {
                    Button("在 GitHub 查看") {
                        NSWorkspace.shared.open(release.htmlURL)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5))
                    .foregroundColor(VeinTheme.textSecondary)
                }

                Spacer()

                Button("稍后") {
                    appState.isUpdateNotesSheetOpen = false
                }
                .keyboardShortcut(.escape, modifiers: [])

                if updater.readyRelease != nil {
                    Button("立即重启更新") {
                        appState.isUpdateNotesSheetOpen = false
                        updater.applyStagedUpdateAndRestart()
                    }
                    .keyboardShortcut(.return, modifiers: [])
                } else if let release = updater.availableRelease {
                    Button("下载更新") {
                        appState.isUpdateNotesSheetOpen = false
                        updater.downloadAndStage(release, silent: false)
                    }
                    .keyboardShortcut(.return, modifiers: [])
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(VeinTheme.sidebar)
        }
        .frame(width: 480, height: 360)
        .background(VeinTheme.canvas)
    }
}
