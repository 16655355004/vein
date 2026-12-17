import SwiftUI
import AppKit

struct HistoryView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.veinFontScale) private var fontScale

    var body: some View {
        HSplitView {
            // Left: Search + High-Speed Native Commit Graph
            VStack(spacing: 0) {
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
                .background(VeinTheme.sidebar)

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
                            .background(VeinTheme.sidebar)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(minWidth: 320, idealWidth: 420, maxWidth: 580)
            .background(VeinTheme.sidebar)

            // Right: Commit Inspector + Embedded Native Diff Viewer
            CommitInspectorPane()
                .frame(minWidth: 440, maxWidth: .infinity, maxHeight: .infinity)
                .background(VeinTheme.canvas)
        }
    }
}

// MARK: - Commit Inspector

private struct CommitInspectorPane: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.veinFontScale) private var fontScale
    @State private var dummySelection: Set<Int> = []

    var body: some View {
        if let detail = appState.selectedCommitDetail {
            VStack(spacing: 0) {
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

                    HStack(spacing: 10) {
                        Text(detail.summary.authorName)
                            .font(.system(size: 11.5 * fontScale, weight: .medium))
                            .foregroundColor(VeinTheme.textPrimary)

                        Text(detail.summary.relativeDate)
                            .font(.system(size: 11.5 * fontScale))
                            .foregroundColor(VeinTheme.textMuted)

                        Spacer()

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

                // File Diff
                if let diff = appState.currentCommitDiff {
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
                            selectedLineIDs: $dummySelection,
                            onCopied: { msg in appState.showToast(msg) }
                        )
                    }
                } else {
                    DiffPlaceholderView(icon: "doc.plaintext", title: "选择文件查看改动", subtitle: "点击上方变更文件预览差异")
                }
            }
        } else {
            DiffPlaceholderView(
                icon: "point.topleft.down.curvedto.point.bottomright.up",
                title: "选择一次提交",
                subtitle: "右键任意提交可创建分支、拣选或还原"
            )
        }
    }
}

// MARK: - Commit Files Panel (Vertical Scrollable List + Filter + Stepper + Drag Resize)

private struct CommitFilesPanel: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.veinFontScale) private var fontScale
    let detail: CommitDetail

    @State private var isCollapsed = false
    @State private var fileFilter = ""
    @State private var customHeight: CGFloat? = nil
    @State private var dragBaseHeight: CGFloat? = nil
    @State private var isDividerHovered = false

    private var filteredFiles: [CommitFileChange] {
        let q = fileFilter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return detail.files }
        return detail.files.filter { $0.path.lowercased().contains(q) }
    }

    private var totalAdditions: Int {
        detail.files.reduce(0) { $0 + ($1.isBinary ? 0 : $1.additions) }
    }

    private var totalDeletions: Int {
        detail.files.reduce(0) { $0 + ($1.isBinary ? 0 : $1.deletions) }
    }

    private var selectedIndexInFiltered: Int? {
        guard let selectedID = appState.selectedCommitFile?.id else { return nil }
        return filteredFiles.firstIndex(where: { $0.id == selectedID })
    }

    private var rowHeight: CGFloat {
        ceil(26 * fontScale)
    }

    private var autoListHeight: CGFloat {
        let count = max(filteredFiles.count, 1)
        let natural = CGFloat(count) * (rowHeight + 1) + 10
        let maxAuto = ceil(166 * fontScale)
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
            // Toolbar header: collapse toggle, file count, totals, inline filter, prev/next stepper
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
                    .frame(width: 156, height: 21)
                    .background(VeinTheme.canvas.opacity(0.85))
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .stroke(VeinTheme.hairline, lineWidth: 1)
                    )
                }

                if filteredFiles.count > 1 {
                    HStack(spacing: 2) {
                        if let idx = selectedIndexInFiltered {
                            Text("\(idx + 1)/\(filteredFiles.count)")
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
                            } else {
                                ForEach(filteredFiles) { file in
                                    CommitFileRow(
                                        file: file,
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
        }
    }

    private func stepFile(by delta: Int) {
        guard !filteredFiles.isEmpty else { return }
        if let currentIdx = selectedIndexInFiltered {
            let nextIdx = (currentIdx + delta + filteredFiles.count) % filteredFiles.count
            appState.selectCommitFile(filteredFiles[nextIdx])
        } else if let first = filteredFiles.first {
            appState.selectCommitFile(first)
        }
    }
}

private struct CommitFileRow: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.veinFontScale) private var fontScale
    let file: CommitFileChange
    let isSelected: Bool
    let rowHeight: CGFloat
    let onSelect: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 7) {
                Text(file.kind.label)
                    .font(.system(size: 9.2 * fontScale, weight: .bold, design: .monospaced))
                    .foregroundColor(VeinTheme.statusColor(for: file.kind))
                    .frame(width: 16, height: 16)
                    .background(VeinTheme.statusColor(for: file.kind).opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))

                Text(file.fileName)
                    .font(.system(size: 11.5 * fontScale, weight: isSelected ? .semibold : .medium))
                    .foregroundColor(isSelected ? VeinTheme.textPrimary : VeinTheme.textSecondary)
                    .lineLimit(1)
                    .layoutPriority(2)

                if !file.directoryPath.isEmpty {
                    Text(file.directoryPath)
                        .font(.system(size: 10.6 * fontScale, design: .monospaced))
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
            .padding(.horizontal, 8)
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
            Button("复制相对路径") {
                appState.copyToClipboard(file.path, label: "已复制路径")
            }
            Button("复制文件名") {
                appState.copyToClipboard(file.fileName, label: "已复制文件名")
            }
            Divider()
            Button("在访达中显示") {
                appState.revealInFinder(relativePath: file.path)
            }
        }
    }
}
