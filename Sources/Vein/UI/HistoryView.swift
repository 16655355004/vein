import SwiftUI
import AppKit

struct HistoryView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.veinFontScale) private var fontScale

    var body: some View {
        HSplitView {
            // Left: Search + High-Speed Native Commit Graph
            VStack(spacing: 0) {
                PaneFocusIndicatorBar(isActive: appState.activePane == .middle)

                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11.5))
                        .foregroundColor(VeinTheme.textMuted)

                    TextField(appState.historySearchScope.placeholder, text: Binding(
                        get: { appState.historySearch },
                        set: { appState.updateHistorySearch($0) }
                    ))
                    .textFieldStyle(.plain)
                    .font(.system(size: 12 * fontScale))
                    .foregroundColor(VeinTheme.textPrimary)

                    if !appState.historySearch.isEmpty {
                        Button {
                            appState.updateHistorySearch("")
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundColor(VeinTheme.textMuted)
                        }
                        .buttonStyle(.plain)
                    }

                    Menu {
                        ForEach(HistorySearchScope.allCases) { scope in
                            Button {
                                appState.setHistorySearchScope(scope)
                            } label: {
                                if appState.historySearchScope == scope {
                                    Label(scope.label, systemImage: "checkmark")
                                } else {
                                    Text(scope.label)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Text(appState.historySearchScope.label)
                                .font(.system(size: 10.2, weight: .medium))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8, weight: .semibold))
                        }
                        .foregroundColor(VeinTheme.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(VeinTheme.elevated)
                        .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("切换历史搜索维度（说明 / 作者 / 路径 / 哈希）")

                    Button {
                        appState.showAllBranches.toggle()
                        Task { await appState.reloadCommits(silent: true) }
                    } label: {
                        Text(appState.showAllBranches ? "全部分支" : "当前分支")
                            .font(.system(size: 10.2, weight: .semibold))
                            .foregroundColor(appState.showAllBranches ? VeinTheme.accent : VeinTheme.textSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(VeinTheme.elevated)
                            .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help(appState.showAllBranches ? "正在显示全部分支提交" : "仅显示当前分支提交")
                }
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(VeinTheme.midPane)

                Rectangle()
                    .fill(VeinTheme.hairline)
                    .frame(height: 1)

                if let refFilter = appState.historyRefFilter {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.triangle.branch")
                            .font(.system(size: 10))
                            .foregroundColor(VeinTheme.accent)
                        Text("正在查看分支：\(refFilter)")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(VeinTheme.textPrimary)
                            .lineLimit(1)
                        Spacer()
                        Button {
                            appState.clearHistoryRefFilter()
                        } label: {
                            Text("返回全部分支")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundColor(VeinTheme.accent)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(VeinTheme.accent.opacity(0.10))

                    Rectangle()
                        .fill(VeinTheme.hairline)
                        .frame(height: 1)
                }

                if appState.graphRows.isEmpty {
                    DiffPlaceholderView(
                        icon: "clock",
                        title: appState.historySearch.isEmpty ? "暂无提交记录" : "未找到匹配的提交",
                        subtitle: appState.historySearch.isEmpty ? "在「变更」页完成首次提交" : "尝试更换搜索关键词"
                    )
                } else {
                    NativeCommitGraphView(
                        rows: appState.graphRows,
                        selectedHash: appState.selectedCommit?.hash,
                        scrollRequestID: appState.historyScrollRequestID,
                        uncommittedChangesCount: (appState.historySearch.isEmpty && appState.historyRefFilter == nil) ? appState.status.totalChanges : 0,
                        onSelectUncommitted: {
                            appState.activeTab = .changes
                            appState.activePane = .middle
                        },
                        onSelect: { commit in appState.selectCommit(commit) },
                        onCopySHA: { commit in appState.copyToClipboard(commit.hash, label: "已复制 \(commit.shortHash)") },
                        onCopySubject: { commit in appState.copyToClipboard(commit.subject, label: "已复制提交说明") },
                        onCheckout: { commit in appState.checkoutCommit(commit) },
                        onCreateBranch: { commit in
                            appState.newBranchStartPoint = commit.hash
                            appState.isNewBranchSheetOpen = true
                        },
                        onCreateWorktree: { commit in appState.openNewWorktreeSheet(commit: commit) },
                        onCreateTag: { commit in appState.openNewTagSheet(for: commit) },
                        onCherryPick: { commit in appState.cherryPick(commit: commit) },
                        onRevert: { commit in appState.revert(commit: commit) },
                        onReset: { commit, mode in appState.requestReset(to: commit, mode: mode) }
                    )

                    if appState.hasMoreCommits {
                        Rectangle().fill(VeinTheme.hairline).frame(height: 1)
                        Button {
                            appState.loadMoreCommits()
                        } label: {
                            HStack(spacing: 6) {
                                if appState.isLoadingCommits {
                                    ProgressView().controlSize(.mini)
                                }
                                Text("加载更多历史提交（当前 \(appState.commits.count) 条）")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(VeinTheme.textSecondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(VeinTheme.midPane)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(minWidth: 320, idealWidth: 420, maxWidth: 580)
            .background(VeinTheme.midPane)
            .simultaneousGesture(TapGesture().onEnded { appState.activePane = .middle })

            // Right: Commit Inspector + Embedded Native Diff Viewer
            CommitInspectorPane()
                .frame(minWidth: 440, maxWidth: .infinity, maxHeight: .infinity)
                .background(VeinTheme.canvas)
                .simultaneousGesture(TapGesture().onEnded { appState.activePane = .detail })
        }
    }
}

// MARK: - Commit Inspector

private struct CommitInspectorPane: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.veinFontScale) private var fontScale
    @State private var dummySelection: Set<Int> = []
    @State private var activeHunkIndex: Int = 0
    @State private var hunkJumpNonce: Int = 0

    var body: some View {
        VStack(spacing: 0) {
            PaneFocusIndicatorBar(isActive: appState.activePane == .detail)

            if let detail = appState.selectedCommitDetail {
                // Commit Header Card (minimalist, flat)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 10) {
                        Text(detail.summary.subject)
                            .font(.system(size: 14.5 * fontScale, weight: .semibold))
                            .foregroundColor(VeinTheme.textPrimary)
                            .textSelection(.enabled)

                        Spacer()

                        Button {
                            appState.copyToClipboard(detail.summary.hash, label: "已复制 \(detail.summary.shortHash)")
                        } label: {
                            HStack(spacing: 4) {
                                Text(detail.summary.shortHash)
                                    .font(.system(size: 11 * fontScale, weight: .medium, design: .monospaced))
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 9.5 * fontScale))
                            }
                            .foregroundColor(VeinTheme.textSecondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(VeinTheme.elevated)
                            .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                    .stroke(VeinTheme.hairline, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .help("复制完整提交哈希")
                    }

                    if !detail.body.isEmpty {
                        Text(detail.body)
                            .font(.system(size: 12 * fontScale))
                            .foregroundColor(VeinTheme.textSecondary)
                            .lineLimit(5)
                            .textSelection(.enabled)
                    }

                    HStack(spacing: 8) {
                        Text(detail.summary.authorName)
                            .font(.system(size: 11.5 * fontScale, weight: .medium))
                            .foregroundColor(VeinTheme.textPrimary)

                        Text(detail.summary.relativeDate)
                            .font(.system(size: 11.5 * fontScale))
                            .foregroundColor(VeinTheme.textMuted)

                        Spacer()

                        if appState.currentCommitImageDiff == nil,
                           let diff = appState.currentCommitDiff,
                           !diff.isBinary, !diff.isTooLarge {
                            if diff.hunks.count > 1 {
                                DiffHunkStepper(
                                    hunkCount: diff.hunks.count,
                                    activeHunkIndex: $activeHunkIndex,
                                    hunkJumpNonce: $hunkJumpNonce
                                )
                            }
                            DiffContextModeMenu()
                            DiffSoftWrapToggle()
                        }

                        IgnoreWhitespaceToggle()

                        DiffModeToggle()
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(VeinTheme.canvas)

                Rectangle()
                    .fill(VeinTheme.hairline)
                    .frame(height: 1)

                // Vertical Scrollable, Filterable & Resizable Commit Files Panel
                if !detail.files.isEmpty {
                    CommitFilesPanel(detail: detail)
                }

                // File Diff (Image visual diff or Native text diff)
                if let imgSnap = appState.currentCommitImageDiff {
                    ImageDiffView(snapshot: imgSnap)
                } else if let diff = appState.currentCommitDiff {
                    if diff.isBinary {
                        DiffPlaceholderView(icon: "doc.zipper", title: "二进制文件", subtitle: diff.path)
                    } else if diff.isTooLarge {
                        DiffPlaceholderView(icon: "doc.text.magnifyingglass", title: "文件过大，已跳过预览", subtitle: "超过 8,000 行以保持流畅性能")
                    } else if diff.hunks.isEmpty {
                        DiffPlaceholderView(icon: "doc", title: "无文本差异", subtitle: diff.path)
                    } else {
                        SearchableDiffView(
                            diff: diff,
                            mode: appState.diffDisplayMode,
                            isInteractive: false,
                            softWrap: appState.diffSoftWrap,
                            selectedLineIDs: $dummySelection,
                            activeHunkIndex: $activeHunkIndex,
                            hunkJumpNonce: $hunkJumpNonce,
                            onCopied: { msg in appState.showToast(msg) }
                        )
                    }
                } else {
                    DiffPlaceholderView(icon: "doc.plaintext", title: "选择文件查看改动", subtitle: "点击上方变更文件预览差异")
                }
            } else {
                DiffPlaceholderView(
                    icon: "point.topleft.down.curvedto.point.bottomright.up",
                    title: "选择一次提交",
                    subtitle: "右键任意提交可创建分支、拣选或还原"
                )
            }
        }
        .onChange(of: appState.selectedCommitFile?.id) { _, _ in
            activeHunkIndex = 0
        }
    }
}

// MARK: - Commit Files Panel (Vertical Scrollable Tree/Flat List + Filter + Stepper + Drag Resize)

private struct CommitFilesPanel: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.veinFontScale) private var fontScale
    let detail: CommitDetail

    @State private var isCollapsed = false
    @State private var fileFilter = ""
    @State private var collapsedFolders: Set<String> = []
    @State private var customHeight: CGFloat? = nil
    @State private var dragBaseHeight: CGFloat? = nil
    @State private var isDividerHovered = false

    private var trimmedFilter: String {
        fileFilter.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredFiles: [CommitFileChange] {
        let q = trimmedFilter.lowercased()
        guard !q.isEmpty else { return detail.files }
        return detail.files.filter { $0.path.lowercased().contains(q) }
    }

    private var treeRows: [FlatFileTreeRow<CommitFileChange>] {
        let nodes = FileTreeBuilder.buildTree(from: filteredFiles, compactSingleChildFolders: true)
        return FileTreeBuilder.flatten(
            nodes,
            collapsedPaths: collapsedFolders,
            forceExpandAll: !trimmedFilter.isEmpty
        )
    }

    private var visibleOrderedFiles: [CommitFileChange] {
        appState.useFileTreeView
            ? FileTreeBuilder.visibleFiles(from: treeRows)
            : filteredFiles
    }

    private var totalAdditions: Int {
        detail.files.reduce(0) { $0 + ($1.isBinary ? 0 : $1.additions) }
    }

    private var totalDeletions: Int {
        detail.files.reduce(0) { $0 + ($1.isBinary ? 0 : $1.deletions) }
    }

    private var selectedIndexInVisible: Int? {
        guard let selectedID = appState.selectedCommitFile?.id else { return nil }
        return visibleOrderedFiles.firstIndex(where: { $0.id == selectedID })
    }

    private var rowHeight: CGFloat {
        ceil(25 * fontScale)
    }

    private var autoListHeight: CGFloat {
        let count = max(appState.useFileTreeView ? treeRows.count : filteredFiles.count, 1)
        let natural = CGFloat(count) * (rowHeight + 1) + 10
        let maxAuto = ceil(176 * fontScale)
        return min(max(natural, rowHeight + 10), maxAuto)
    }

    private var resolvedListHeight: CGFloat {
        if let customHeight {
            return min(max(customHeight, 72), 420)
        }
        return autoListHeight
    }

    var body: some View {
        VStack(spacing: 0) {
            // Toolbar header: collapse toggle, file count, totals, inline filter, tree toggle, prev/next stepper
            HStack(spacing: 8) {
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        isCollapsed.toggle()
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                            .font(.system(size: 8.5 * fontScale, weight: .bold))
                            .foregroundColor(VeinTheme.textMuted)
                            .frame(width: 10)

                        Text("变更文件")
                            .font(.system(size: 11 * fontScale, weight: .semibold))
                            .foregroundColor(VeinTheme.textPrimary)

                        Text("\(detail.files.count)")
                            .font(.system(size: 10 * fontScale, weight: .semibold).monospacedDigit())
                            .foregroundColor(VeinTheme.textSecondary)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1)
                            .background(VeinTheme.elevated)
                            .clipShape(Capsule())

                        if totalAdditions > 0 || totalDeletions > 0 {
                            HStack(spacing: 4) {
                                if totalAdditions > 0 {
                                    Text("+\(totalAdditions)")
                                        .foregroundColor(VeinTheme.addText)
                                }
                                if totalDeletions > 0 {
                                    Text("-\(totalDeletions)")
                                        .foregroundColor(VeinTheme.delText)
                                }
                            }
                            .font(.system(size: 10.2 * fontScale, weight: .medium, design: .monospaced))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(isCollapsed ? "展开变更文件列表" : "折叠变更文件列表以扩大 Diff 视野")

                if isCollapsed, let current = appState.selectedCommitFile {
                    HStack(spacing: 5) {
                        Text(current.kind.label)
                            .font(.system(size: 9.2 * fontScale, weight: .bold, design: .monospaced))
                            .foregroundColor(VeinTheme.statusColor(for: current.kind))
                        Text(current.path)
                            .font(.system(size: 10.8 * fontScale, design: .monospaced))
                            .foregroundColor(VeinTheme.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(VeinTheme.elevated.opacity(0.8))
                    .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                }

                Spacer(minLength: 6)

                if !isCollapsed && detail.files.count >= 5 {
                    HStack(spacing: 5) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 9.5))
                            .foregroundColor(VeinTheme.textMuted)
                        TextField("筛选文件…", text: $fileFilter)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11 * fontScale))
                            .foregroundColor(VeinTheme.textPrimary)
                        if !fileFilter.isEmpty {
                            Button {
                                fileFilter = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 10))
                                    .foregroundColor(VeinTheme.textMuted)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 7)
                    .frame(width: 150, height: 21)
                    .background(VeinTheme.canvas.opacity(0.85))
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .stroke(VeinTheme.hairline, lineWidth: 1)
                    )
                }

                if !isCollapsed {
                    Button {
                        withAnimation(.easeOut(duration: 0.14)) {
                            appState.useFileTreeView.toggle()
                        }
                    } label: {
                        Image(systemName: appState.useFileTreeView ? "list.bullet.indent" : "list.bullet")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(appState.useFileTreeView ? VeinTheme.accent : VeinTheme.textSecondary)
                            .frame(width: 21, height: 19)
                            .background(appState.useFileTreeView ? VeinTheme.accent.opacity(0.13) : VeinTheme.elevated)
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help(appState.useFileTreeView ? "当前：目录树视图（点击切换为扁平列表）" : "当前：扁平列表视图（点击切换为目录树）")
                }

                if visibleOrderedFiles.count > 1 {
                    HStack(spacing: 2) {
                        if let idx = selectedIndexInVisible {
                            Text("\(idx + 1)/\(visibleOrderedFiles.count)")
                                .font(.system(size: 10 * fontScale, weight: .medium).monospacedDigit())
                                .foregroundColor(VeinTheme.textMuted)
                                .padding(.trailing, 3)
                        }

                        Button {
                            stepFile(by: -1)
                        } label: {
                            Image(systemName: "chevron.up")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundColor(VeinTheme.textSecondary)
                                .frame(width: 20, height: 19)
                                .background(VeinTheme.elevated)
                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help("上一个文件")

                        Button {
                            stepFile(by: 1)
                        } label: {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundColor(VeinTheme.textSecondary)
                                .frame(width: 20, height: 19)
                                .background(VeinTheme.elevated)
                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help("下一个文件")
                    }
                }
            }
            .padding(.horizontal, 14)
            .frame(height: ceil(30 * fontScale))
            .background(VeinTheme.sidebar.opacity(0.85))

            if !isCollapsed {
                Rectangle()
                    .fill(VeinTheme.hairline)
                    .frame(height: 1)

                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: true) {
                        LazyVStack(alignment: .leading, spacing: 1) {
                            if filteredFiles.isEmpty {
                                Text("没有匹配的文件")
                                    .font(.system(size: 11.2 * fontScale))
                                    .foregroundColor(VeinTheme.textMuted)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 16)
                            } else if appState.useFileTreeView {
                                ForEach(treeRows) { row in
                                    switch row {
                                    case .folder(let depth, let folder, let isFolderCollapsed):
                                        CommitFolderRow(
                                            folder: folder,
                                            depth: depth,
                                            isCollapsed: isFolderCollapsed,
                                            rowHeight: rowHeight,
                                            onToggle: {
                                                withAnimation(.easeOut(duration: 0.12)) {
                                                    if collapsedFolders.contains(folder.fullPath) {
                                                        collapsedFolders.remove(folder.fullPath)
                                                    } else {
                                                        collapsedFolders.insert(folder.fullPath)
                                                    }
                                                }
                                            }
                                        )
                                    case .file(let depth, let file):
                                        CommitFileRow(
                                            file: file,
                                            depth: depth,
                                            showDirectoryPath: false,
                                            isSelected: appState.selectedCommitFile?.id == file.id,
                                            rowHeight: rowHeight,
                                            onSelect: { appState.selectCommitFile(file) }
                                        )
                                        .id(file.id)
                                    }
                                }
                            } else {
                                ForEach(filteredFiles) { file in
                                    CommitFileRow(
                                        file: file,
                                        depth: 0,
                                        showDirectoryPath: true,
                                        isSelected: appState.selectedCommitFile?.id == file.id,
                                        rowHeight: rowHeight,
                                        onSelect: { appState.selectCommitFile(file) }
                                    )
                                    .id(file.id)
                                }
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                    }
                    .scrollIndicators(.visible)
                    .frame(height: resolvedListHeight)
                    .background(VeinTheme.sidebar.opacity(0.45))
                    .onChange(of: appState.selectedCommitFile?.id) { _, newID in
                        guard let newID else { return }
                        withAnimation(.easeOut(duration: 0.16)) {
                            proxy.scrollTo(newID, anchor: .center)
                        }
                    }
                }

                // Draggable resize divider between file list and diff viewer
                ZStack {
                    Rectangle()
                        .fill(VeinTheme.hairline)
                        .frame(height: 1)

                    Capsule()
                        .fill(isDividerHovered || dragBaseHeight != nil ? VeinTheme.accent.opacity(0.75) : VeinTheme.textMuted.opacity(0.28))
                        .frame(width: 30, height: 2.5)
                }
                .frame(height: 7)
                .frame(maxWidth: .infinity)
                .background(VeinTheme.sidebar.opacity(0.35))
                .contentShape(Rectangle())
                .onHover { hovering in
                    if hovering != isDividerHovered {
                        isDividerHovered = hovering
                        if hovering {
                            NSCursor.resizeUpDown.push()
                        } else {
                            NSCursor.pop()
                        }
                    }
                }
                .onDisappear {
                    if isDividerHovered {
                        isDividerHovered = false
                        NSCursor.pop()
                    }
                }
                .onTapGesture(count: 2) {
                    withAnimation(.easeOut(duration: 0.16)) {
                        customHeight = nil
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 1)
                        .onChanged { value in
                            if dragBaseHeight == nil {
                                dragBaseHeight = resolvedListHeight
                            }
                            let proposed = (dragBaseHeight ?? resolvedListHeight) + value.translation.height
                            customHeight = min(max(proposed, 72), 420)
                        }
                        .onEnded { _ in
                            dragBaseHeight = nil
                        }
                )
                .help("上下拖动调整文件列表高度，双击恢复自动高度")
            } else {
                Rectangle()
                    .fill(VeinTheme.hairline)
                    .frame(height: 1)
            }
        }
        .onChange(of: detail.summary.hash) { _, _ in
            fileFilter = ""
            collapsedFolders = []
        }
    }

    private func stepFile(by delta: Int) {
        guard !visibleOrderedFiles.isEmpty else { return }
        if let currentIdx = selectedIndexInVisible {
            let nextIdx = (currentIdx + delta + visibleOrderedFiles.count) % visibleOrderedFiles.count
            appState.selectCommitFile(visibleOrderedFiles[nextIdx])
        } else if let first = visibleOrderedFiles.first {
            appState.selectCommitFile(first)
        }
    }
}

private struct CommitFolderRow: View {
    @Environment(\.veinFontScale) private var fontScale
    let folder: FileTreeFolder<CommitFileChange>
    let depth: Int
    let isCollapsed: Bool
    let rowHeight: CGFloat
    let onToggle: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 5) {
                Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                    .font(.system(size: 8.2 * fontScale, weight: .bold))
                    .foregroundColor(VeinTheme.textMuted)
                    .frame(width: 10)

                Image(systemName: "folder.fill")
                    .font(.system(size: 10.5 * fontScale))
                    .foregroundColor(VeinTheme.accent.opacity(0.75))

                Text(folder.displayPath)
                    .font(.system(size: 11 * fontScale, weight: .medium))
                    .foregroundColor(VeinTheme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Text("\(folder.fileCount)")
                    .font(.system(size: 9.2 * fontScale, weight: .medium).monospacedDigit())
                    .foregroundColor(VeinTheme.textMuted)
                    .padding(.horizontal, 4.5)
                    .padding(.vertical, 0.5)
                    .background(VeinTheme.elevated)
                    .clipShape(Capsule())

                Spacer(minLength: 6)

                if folder.totalAdditions > 0 || folder.totalDeletions > 0 {
                    HStack(spacing: 4) {
                        if folder.totalAdditions > 0 {
                            Text("+\(folder.totalAdditions)")
                                .foregroundColor(VeinTheme.addText.opacity(0.8))
                        }
                        if folder.totalDeletions > 0 {
                            Text("-\(folder.totalDeletions)")
                                .foregroundColor(VeinTheme.delText.opacity(0.8))
                        }
                    }
                    .font(.system(size: 9.6 * fontScale, design: .monospaced))
                }
            }
            .padding(.leading, 8 + CGFloat(depth) * 14)
            .padding(.trailing, 8)
            .frame(height: rowHeight)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(isHovered ? VeinTheme.hover : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

private struct CommitFileRow: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.veinFontScale) private var fontScale
    let file: CommitFileChange
    let depth: Int
    let showDirectoryPath: Bool
    let isSelected: Bool
    let rowHeight: CGFloat
    let onSelect: () -> Void
    @State private var isHovered = false

    private var iconInfo: FileSemanticIconInfo {
        FileSemanticIcon.info(forFileName: file.fileName, extension: file.treeFileExtension)
    }

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 6) {
                Text(file.kind.label)
                    .font(.system(size: 9.2 * fontScale, weight: .bold, design: .monospaced))
                    .foregroundColor(VeinTheme.statusColor(for: file.kind))
                    .frame(width: 15, height: 15)
                    .background(VeinTheme.statusColor(for: file.kind).opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))

                Image(systemName: iconInfo.symbolName)
                    .font(.system(size: 10.2 * fontScale))
                    .foregroundColor(iconInfo.tint.opacity(0.9))
                    .frame(width: 13)

                Text(file.fileName)
                    .font(.system(size: 11.4 * fontScale, weight: isSelected ? .semibold : .medium))
                    .foregroundColor(isSelected ? VeinTheme.textPrimary : VeinTheme.textSecondary)
                    .lineLimit(1)
                    .layoutPriority(2)

                if showDirectoryPath && !file.directoryPath.isEmpty {
                    Text(file.directoryPath)
                        .font(.system(size: 10.4 * fontScale, design: .monospaced))
                        .foregroundColor(VeinTheme.textMuted)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .layoutPriority(1)
                }

                Spacer(minLength: 8)

                if file.isBinary {
                    Text("BIN")
                        .font(.system(size: 9.5 * fontScale, weight: .semibold, design: .monospaced))
                        .foregroundColor(VeinTheme.textMuted)
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 1)
                        .background(VeinTheme.elevated)
                        .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
                } else if file.additions > 0 || file.deletions > 0 {
                    HStack(spacing: 4) {
                        if file.additions > 0 {
                            Text("+\(file.additions)")
                                .foregroundColor(VeinTheme.addText)
                        }
                        if file.deletions > 0 {
                            Text("-\(file.deletions)")
                                .foregroundColor(VeinTheme.delText)
                        }
                    }
                    .font(.system(size: 10.2 * fontScale, weight: .medium, design: .monospaced))
                    .fixedSize()
                }
            }
            .padding(.leading, 8 + CGFloat(depth) * 14)
            .padding(.trailing, 8)
            .frame(height: rowHeight)
            .background(
                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                    .fill(isSelected ? VeinTheme.selectedRow : (isHovered ? VeinTheme.hover : Color.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                    .stroke(isSelected ? VeinTheme.accent.opacity(0.38) : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(file.path)
        .contextMenu {
            Button("查看此文件历史") {
                appState.showFileHistory(relativePath: file.path)
            }
            Divider()
            Button("复制相对路径") {
                appState.copyToClipboard(file.path, label: "已复制路径")
            }
            Button("复制文件名") {
                appState.copyToClipboard(file.fileName, label: "已复制文件名")
            }
            Divider()
            if let editor = appState.preferredEditor {
                Button("在 \(editor.name) 中打开") {
                    appState.openInPreferredEditor(relativePath: file.path)
                }
            }
            Button("在访达中显示") {
                appState.revealInFinder(relativePath: file.path)
            }
        }
    }
}
