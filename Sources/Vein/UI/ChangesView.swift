import SwiftUI
import AppKit

struct ChangesView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.veinFontScale) private var fontScale
    @State private var keyMonitor: Any?

    // P0-1: Tree collapse state per section (default expanded)
    @State private var collapsedUnstagedFolders: Set<String> = []
    @State private var collapsedStagedFolders: Set<String> = []

    // P0-2: Resizable split ratio (Unstaged top / Staged bottom)
    @State private var unstagedSplitRatio: CGFloat = 0.55
    @State private var dragStartRatio: CGFloat? = nil
    @State private var isSplitDividerHovered = false

    // P0-3: Multi-selection & drag-and-drop state
    @State private var selectedUnstagedIDs: Set<String> = []
    @State private var selectedStagedIDs: Set<String> = []
    @State private var selectionAnchorID: String? = nil
    @State private var isUnstagedDropTargeted = false
    @State private var isStagedDropTargeted = false

    private var trimmedFilter: String {
        appState.changesFileFilter.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredUnstaged: [FileChange] {
        let base = filterFiles(appState.status.unstaged)
        // Prioritize unmerged conflict files at the top
        return base.sorted { lhs, rhs in
            if (lhs.kind == .unmerged) != (rhs.kind == .unmerged) {
                return lhs.kind == .unmerged
            }
            return lhs.path.localizedStandardCompare(rhs.path) == .orderedAscending
        }
    }

    private var filteredStaged: [FileChange] {
        filterFiles(appState.status.staged)
    }

    private var unstagedTreeRows: [FlatFileTreeRow<FileChange>] {
        let nodes = FileTreeBuilder.buildTree(from: filteredUnstaged, compactSingleChildFolders: true)
        return FileTreeBuilder.flatten(
            nodes,
            collapsedPaths: collapsedUnstagedFolders,
            forceExpandAll: !trimmedFilter.isEmpty
        )
    }

    private var stagedTreeRows: [FlatFileTreeRow<FileChange>] {
        let nodes = FileTreeBuilder.buildTree(from: filteredStaged, compactSingleChildFolders: true)
        return FileTreeBuilder.flatten(
            nodes,
            collapsedPaths: collapsedStagedFolders,
            forceExpandAll: !trimmedFilter.isEmpty
        )
    }

    private var visibleUnstagedFiles: [FileChange] {
        appState.useFileTreeView
            ? FileTreeBuilder.visibleFiles(from: unstagedTreeRows)
            : filteredUnstaged
    }

    private var visibleStagedFiles: [FileChange] {
        appState.useFileTreeView
            ? FileTreeBuilder.visibleFiles(from: stagedTreeRows)
            : filteredStaged
    }

    private var activeMultiSelectedUnstaged: [FileChange] {
        filteredUnstaged.filter { selectedUnstagedIDs.contains($0.id) }
    }

    private var activeMultiSelectedStaged: [FileChange] {
        filteredStaged.filter { selectedStagedIDs.contains($0.id) }
    }

    private var activeMultiSelection: (files: [FileChange], isStaged: Bool)? {
        let u = activeMultiSelectedUnstaged
        if u.count > 1 { return (u, false) }
        let s = activeMultiSelectedStaged
        if s.count > 1 { return (s, true) }
        return nil
    }

    private func filterFiles(_ files: [FileChange]) -> [FileChange] {
        let q = trimmedFilter.lowercased()
        guard !q.isEmpty else { return files }
        return files.filter { $0.path.lowercased().contains(q) }
    }

    var body: some View {
        HSplitView {
            // Left Sidebar: Operation Banner + File Filter + Independent Unstaged/Staged Panes + Commit Composer
            VStack(spacing: 0) {
                PaneFocusIndicatorBar(isActive: appState.activePane == .middle)
                RepoOperationBanner()

                if appState.status.hasChanges {
                    // File Filter + Tree/Flat View Toggle
                    HStack(spacing: 6) {
                        Image(systemName: "line.3.horizontal.decrease")
                            .font(.system(size: 10.5))
                            .foregroundColor(VeinTheme.textMuted)
                        TextField("筛选变更文件…", text: $appState.changesFileFilter)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11.5 * fontScale))
                            .foregroundColor(VeinTheme.textPrimary)
                        if !appState.changesFileFilter.isEmpty {
                            Button {
                                appState.changesFileFilter = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(VeinTheme.textMuted)
                            }
                            .buttonStyle(.plain)
                        }

                        // P0-1: Tree / Flat toggle
                        Button {
                            withAnimation(.easeOut(duration: 0.14)) {
                                appState.useFileTreeView.toggle()
                            }
                        } label: {
                            Image(systemName: appState.useFileTreeView ? "list.bullet.indent" : "list.bullet")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(appState.useFileTreeView ? VeinTheme.accent : VeinTheme.textSecondary)
                                .frame(width: 22, height: 22)
                                .background(appState.useFileTreeView ? VeinTheme.accent.opacity(0.13) : VeinTheme.elevated)
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help(appState.useFileTreeView ? "当前：目录树视图（点击切换为扁平列表）" : "当前：扁平列表视图（点击切换为目录树）")
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(VeinTheme.sidebar)

                    Rectangle()
                        .fill(VeinTheme.hairline)
                        .frame(height: 1)

                    // P0-3: Multi-selection batch action bar (when > 1 file selected)
                    if let multi = activeMultiSelection {
                        HStack(spacing: 6) {
                            Text("已选 \(multi.files.count) 项")
                                .font(.system(size: 10.5 * fontScale, weight: .semibold).monospacedDigit())
                                .foregroundColor(VeinTheme.accent)

                            Spacer(minLength: 4)

                            if !multi.isStaged {
                                Button {
                                    appState.requestDiscardFiles(multi.files)
                                } label: {
                                    Text("放弃")
                                        .font(.system(size: 10.2 * fontScale, weight: .medium))
                                        .foregroundColor(VeinTheme.delText)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(VeinTheme.delText.opacity(0.12))
                                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }

                            Button {
                                if multi.isStaged {
                                    appState.unstageFiles(multi.files)
                                } else {
                                    appState.stageFiles(multi.files)
                                }
                                clearMultiSelection()
                            } label: {
                                Text(multi.isStaged ? "取消暂存" : "批量暂存")
                                    .font(.system(size: 10.2 * fontScale, weight: .semibold))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(VeinTheme.accent)
                                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                            }
                            .buttonStyle(.plain)

                            Button {
                                clearMultiSelection()
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundColor(VeinTheme.textMuted)
                                    .frame(width: 18, height: 18)
                            }
                            .buttonStyle(.plain)
                            .help("取消多选")
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(VeinTheme.accent.opacity(0.08))

                        Rectangle()
                            .fill(VeinTheme.hairline)
                            .frame(height: 1)
                    }

                    // P0-2: Independent Resizable Unstaged (Top) & Staged (Bottom) Split Panes
                    GeometryReader { geo in
                        let totalH = max(geo.size.height, 80)
                        let hasUnstaged = !filteredUnstaged.isEmpty
                        let hasStaged = !filteredStaged.isEmpty
                        let collapsedStripHeight: CGFloat = ceil(30 * fontScale)
                        let dividerHeight: CGFloat = 7

                        if !hasUnstaged && !hasStaged {
                            Text("没有匹配的变更文件")
                                .font(.system(size: 11.8 * fontScale))
                                .foregroundColor(VeinTheme.textMuted)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else if hasUnstaged && hasStaged {
                            let usableH = max(totalH - dividerHeight, 120)
                            let minPaneH = min(92, usableH * 0.35)
                            let topH = min(max(usableH * unstagedSplitRatio, minPaneH), usableH - minPaneH)
                            let bottomH = usableH - topH

                            VStack(spacing: 0) {
                                unstagedPane
                                    .frame(height: topH)

                                splitResizeDivider(usableHeight: usableH)

                                stagedPane
                                    .frame(height: bottomH)
                            }
                        } else if hasUnstaged {
                            VStack(spacing: 0) {
                                unstagedPane
                                    .frame(height: max(totalH - collapsedStripHeight - 1, 60))

                                Rectangle()
                                    .fill(VeinTheme.hairline)
                                    .frame(height: 1)

                                collapsedSectionDropStrip(
                                    title: "已暂存",
                                    hint: "双击或拖入文件暂存",
                                    isDropTargeted: $isStagedDropTargeted,
                                    acceptsFromStaged: false
                                )
                                .frame(height: collapsedStripHeight)
                            }
                        } else {
                            VStack(spacing: 0) {
                                collapsedSectionDropStrip(
                                    title: "未暂存",
                                    hint: "拖入文件取消暂存",
                                    isDropTargeted: $isUnstagedDropTargeted,
                                    acceptsFromStaged: true
                                )
                                .frame(height: collapsedStripHeight)

                                Rectangle()
                                    .fill(VeinTheme.hairline)
                                    .frame(height: 1)

                                stagedPane
                                    .frame(height: max(totalH - collapsedStripHeight - 1, 60))
                            }
                        }
                    }
                } else {
                    CleanWorkingTreeState()
                }

                Rectangle()
                    .fill(VeinTheme.hairline)
                    .frame(height: 1)

                CommitComposerView()
            }
            .frame(minWidth: 240, idealWidth: 292, maxWidth: 420)
            .background(VeinTheme.midPane)
            .simultaneousGesture(TapGesture().onEnded { appState.activePane = .middle })

            // Right Pane: Diff Workspace
            DiffWorkspacePane()
                .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
                .background(VeinTheme.canvas)
                .simultaneousGesture(TapGesture().onEnded { appState.activePane = .detail })
        }
        .onAppear { installChangesKeyboardMonitor() }
        .onDisappear { removeChangesKeyboardMonitor() }
        .onChange(of: appState.status) { _, _ in
            pruneStaleSelection()
        }
    }

    // MARK: - Independent Panes (Unstaged Top, Staged Bottom)

    private var unstagedPane: some View {
        VStack(spacing: 0) {
            ChangeSectionHeader(
                title: "未暂存",
                count: filteredUnstaged.count,
                conflictCount: filteredUnstaged.filter { $0.kind == .unmerged }.count,
                actionLabel: "暂存全部",
                onAction: {
                    appState.stageAll()
                    clearMultiSelection()
                }
            )

            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(alignment: .leading, spacing: 1) {
                    if appState.useFileTreeView {
                        ForEach(unstagedTreeRows) { row in
                            switch row {
                            case .folder(let depth, let folder, let isCollapsed):
                                FileTreeFolderRow(
                                    folder: folder,
                                    depth: depth,
                                    isCollapsed: isCollapsed,
                                    isStagedSection: false,
                                    onToggleCollapse: { toggleFolderCollapse(folder.fullPath, isStaged: false) },
                                    onBatchStageToggle: { appState.stageFiles(folder.allFiles) },
                                    onBatchDiscard: { appState.requestDiscardFiles(folder.allFiles, scopeLabel: folder.fullPath) }
                                )
                                .draggable(ChangesDragPayload.encode(isStaged: false, paths: folder.allFiles.map(\.path)))
                            case .file(let depth, let file):
                                fileRowView(file: file, depth: depth, showDirectorySubtitle: false)
                            }
                        }
                    } else {
                        ForEach(filteredUnstaged) { file in
                            fileRowView(file: file, depth: 0, showDirectorySubtitle: true)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .background(isUnstagedDropTargeted ? VeinTheme.accent.opacity(0.08) : Color.clear)
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(isUnstagedDropTargeted ? VeinTheme.accent.opacity(0.65) : Color.clear, lineWidth: 1.5)
                .padding(2)
        )
        .dropDestination(for: String.self) { items, _ in
            handleDrop(items: items, ontoStagedSection: false)
        } isTargeted: { targeted in
            isUnstagedDropTargeted = targeted
        }
    }

    private var stagedPane: some View {
        VStack(spacing: 0) {
            ChangeSectionHeader(
                title: "已暂存",
                count: filteredStaged.count,
                conflictCount: 0,
                actionLabel: "取消全部",
                onAction: {
                    appState.unstageAll()
                    clearMultiSelection()
                }
            )

            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(alignment: .leading, spacing: 1) {
                    if appState.useFileTreeView {
                        ForEach(stagedTreeRows) { row in
                            switch row {
                            case .folder(let depth, let folder, let isCollapsed):
                                FileTreeFolderRow(
                                    folder: folder,
                                    depth: depth,
                                    isCollapsed: isCollapsed,
                                    isStagedSection: true,
                                    onToggleCollapse: { toggleFolderCollapse(folder.fullPath, isStaged: true) },
                                    onBatchStageToggle: { appState.unstageFiles(folder.allFiles) },
                                    onBatchDiscard: {}
                                )
                                .draggable(ChangesDragPayload.encode(isStaged: true, paths: folder.allFiles.map(\.path)))
                            case .file(let depth, let file):
                                fileRowView(file: file, depth: depth, showDirectorySubtitle: false)
                            }
                        }
                    } else {
                        ForEach(filteredStaged) { file in
                            fileRowView(file: file, depth: 0, showDirectorySubtitle: true)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .background(isStagedDropTargeted ? VeinTheme.accent.opacity(0.08) : Color.clear)
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(isStagedDropTargeted ? VeinTheme.accent.opacity(0.65) : Color.clear, lineWidth: 1.5)
                .padding(2)
        )
        .dropDestination(for: String.self) { items, _ in
            handleDrop(items: items, ontoStagedSection: true)
        } isTargeted: { targeted in
            isStagedDropTargeted = targeted
        }
    }

    @ViewBuilder
    private func fileRowView(file: FileChange, depth: Int, showDirectorySubtitle: Bool) -> some View {
        let isPrimarySelected = appState.selectedFile?.id == file.id
        let isMultiSelected = file.isStaged
            ? selectedStagedIDs.contains(file.id)
            : selectedUnstagedIDs.contains(file.id)
        let batchContextFiles = contextMenuBatchFiles(for: file)

        FileChangeRow(
            file: file,
            depth: depth,
            showDirectorySubtitle: showDirectorySubtitle,
            isSelected: isPrimarySelected || isMultiSelected,
            isPrimarySelected: isPrimarySelected,
            batchCount: batchContextFiles.count,
            onSelect: { handleFileClick(file) },
            onToggleStage: {
                if file.isStaged {
                    appState.unstageFile(file)
                } else {
                    appState.stageFile(file)
                }
            },
            onBatchStageToggle: {
                if file.isStaged {
                    appState.unstageFiles(batchContextFiles)
                } else {
                    appState.stageFiles(batchContextFiles)
                }
                if batchContextFiles.count > 1 { clearMultiSelection() }
            },
            onDiscard: {
                if batchContextFiles.count > 1 {
                    appState.requestDiscardFiles(batchContextFiles)
                } else {
                    appState.confirmDiscard(file)
                }
            }
        )
        .draggable(ChangesDragPayload.encode(isStaged: file.isStaged, paths: batchContextFiles.map(\.path)))
    }

    private func splitResizeDivider(usableHeight: CGFloat) -> some View {
        ZStack {
            Rectangle()
                .fill(VeinTheme.hairline)
                .frame(height: 1)

            Capsule()
                .fill(isSplitDividerHovered || dragStartRatio != nil ? VeinTheme.accent.opacity(0.8) : VeinTheme.textMuted.opacity(0.28))
                .frame(width: 28, height: 2.5)
        }
        .frame(height: 7)
        .frame(maxWidth: .infinity)
        .background(VeinTheme.sidebar)
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering != isSplitDividerHovered {
                isSplitDividerHovered = hovering
                if hovering {
                    NSCursor.resizeUpDown.push()
                } else {
                    NSCursor.pop()
                }
            }
        }
        .onDisappear {
            if isSplitDividerHovered {
                isSplitDividerHovered = false
                NSCursor.pop()
            }
        }
        .onTapGesture(count: 2) {
            withAnimation(.easeOut(duration: 0.16)) {
                unstagedSplitRatio = 0.5
            }
        }
        .gesture(
            DragGesture(minimumDistance: 1)
                .onChanged { value in
                    if dragStartRatio == nil {
                        dragStartRatio = unstagedSplitRatio
                    }
                    let base = dragStartRatio ?? unstagedSplitRatio
                    let delta = value.translation.height / max(usableHeight, 1)
                    unstagedSplitRatio = min(max(base + delta, 0.2), 0.8)
                }
                .onEnded { _ in
                    dragStartRatio = nil
                }
        )
        .help("上下拖动调整未暂存 / 已暂存区域高度，双击恢复均分")
    }

    private func collapsedSectionDropStrip(
        title: String,
        hint: String,
        isDropTargeted: Binding<Bool>,
        acceptsFromStaged: Bool
    ) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 10.2 * fontScale, weight: .semibold))
                .tracking(0.6)
                .foregroundColor(VeinTheme.textMuted)
            Text("0")
                .font(.system(size: 10 * fontScale, weight: .medium).monospacedDigit())
                .foregroundColor(VeinTheme.textMuted)
                .padding(.horizontal, 5)
                .padding(.vertical, 0.5)
                .background(VeinTheme.elevated)
                .clipShape(Capsule())
            Spacer()
            Text(isDropTargeted.wrappedValue ? "松开即可移动至此" : hint)
                .font(.system(size: 10 * fontScale))
                .foregroundColor(isDropTargeted.wrappedValue ? VeinTheme.accent : VeinTheme.textMuted.opacity(0.8))
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(isDropTargeted.wrappedValue ? VeinTheme.accent.opacity(0.12) : VeinTheme.sidebar.opacity(0.7))
        .overlay(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .stroke(isDropTargeted.wrappedValue ? VeinTheme.accent.opacity(0.7) : Color.clear, lineWidth: 1.5)
                .padding(2)
        )
        .dropDestination(for: String.self) { items, _ in
            handleDrop(items: items, ontoStagedSection: !acceptsFromStaged)
        } isTargeted: { targeted in
            isDropTargeted.wrappedValue = targeted
        }
    }

    // MARK: - Selection, Collapse & Drag-Drop Helpers

    private func toggleFolderCollapse(_ fullPath: String, isStaged: Bool) {
        withAnimation(.easeOut(duration: 0.12)) {
            if isStaged {
                if collapsedStagedFolders.contains(fullPath) {
                    collapsedStagedFolders.remove(fullPath)
                } else {
                    collapsedStagedFolders.insert(fullPath)
                }
            } else {
                if collapsedUnstagedFolders.contains(fullPath) {
                    collapsedUnstagedFolders.remove(fullPath)
                } else {
                    collapsedUnstagedFolders.insert(fullPath)
                }
            }
        }
    }

    private func handleFileClick(_ file: FileChange) {
        let mods = NSEvent.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let isCommand = mods.contains(.command)
        let isShift = mods.contains(.shift)

        if file.isStaged {
            selectedUnstagedIDs.removeAll()
            if isShift,
               let anchor = selectionAnchorID,
               let anchorIdx = visibleStagedFiles.firstIndex(where: { $0.id == anchor }),
               let targetIdx = visibleStagedFiles.firstIndex(where: { $0.id == file.id }) {
                let range = min(anchorIdx, targetIdx)...max(anchorIdx, targetIdx)
                selectedStagedIDs = Set(visibleStagedFiles[range].map(\.id))
            } else if isCommand {
                if selectedStagedIDs.isEmpty, let current = appState.selectedFile, current.isStaged {
                    selectedStagedIDs.insert(current.id)
                }
                if selectedStagedIDs.contains(file.id) {
                    selectedStagedIDs.remove(file.id)
                } else {
                    selectedStagedIDs.insert(file.id)
                }
                selectionAnchorID = file.id
            } else {
                selectedStagedIDs = [file.id]
                selectionAnchorID = file.id
            }
        } else {
            selectedStagedIDs.removeAll()
            if isShift,
               let anchor = selectionAnchorID,
               let anchorIdx = visibleUnstagedFiles.firstIndex(where: { $0.id == anchor }),
               let targetIdx = visibleUnstagedFiles.firstIndex(where: { $0.id == file.id }) {
                let range = min(anchorIdx, targetIdx)...max(anchorIdx, targetIdx)
                selectedUnstagedIDs = Set(visibleUnstagedFiles[range].map(\.id))
            } else if isCommand {
                if selectedUnstagedIDs.isEmpty, let current = appState.selectedFile, !current.isStaged {
                    selectedUnstagedIDs.insert(current.id)
                }
                if selectedUnstagedIDs.contains(file.id) {
                    selectedUnstagedIDs.remove(file.id)
                } else {
                    selectedUnstagedIDs.insert(file.id)
                }
                selectionAnchorID = file.id
            } else {
                selectedUnstagedIDs = [file.id]
                selectionAnchorID = file.id
            }
        }

        appState.selectFile(file)
    }

    private func contextMenuBatchFiles(for file: FileChange) -> [FileChange] {
        if file.isStaged {
            if selectedStagedIDs.contains(file.id) && activeMultiSelectedStaged.count > 1 {
                return activeMultiSelectedStaged
            }
        } else {
            if selectedUnstagedIDs.contains(file.id) && activeMultiSelectedUnstaged.count > 1 {
                return activeMultiSelectedUnstaged
            }
        }
        return [file]
    }

    private func clearMultiSelection() {
        selectedUnstagedIDs.removeAll()
        selectedStagedIDs.removeAll()
    }

    private func pruneStaleSelection() {
        let validUnstaged = Set(appState.status.unstaged.map(\.id))
        let validStaged = Set(appState.status.staged.map(\.id))
        selectedUnstagedIDs = selectedUnstagedIDs.intersection(validUnstaged)
        selectedStagedIDs = selectedStagedIDs.intersection(validStaged)
    }

    private func handleDrop(items: [String], ontoStagedSection: Bool) -> Bool {
        var matchedFiles: [FileChange] = []
        for item in items {
            guard let decoded = ChangesDragPayload.decode(item) else { continue }
            // Only act when dragging across sections
            guard decoded.isStaged != ontoStagedSection else { continue }
            let sourcePool = decoded.isStaged ? appState.status.staged : appState.status.unstaged
            let pathSet = Set(decoded.paths)
            matchedFiles.append(contentsOf: sourcePool.filter { pathSet.contains($0.path) })
        }
        guard !matchedFiles.isEmpty else { return false }
        if ontoStagedSection {
            appState.stageFiles(matchedFiles)
        } else {
            appState.unstageFiles(matchedFiles)
        }
        clearMultiSelection()
        return true
    }

    // MARK: - Keyboard Navigation (↑ / ↓ / Space)

    private func installChangesKeyboardMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard appState.activeTab == .changes,
                  !appState.isCommandPaletteOpen,
                  !appState.isBranchPopoverOpen,
                  !appState.isRepoPopoverOpen,
                  appState.pendingDestructiveAction == nil,
                  appState.filePendingDiscard == nil,
                  appState.pendingHardResetCommit == nil else {
                return event
            }
            // 不拦截任何文本输入焦点（筛选框、提交说明框、Diff 搜索框等）
            if let responder = NSApp.keyWindow?.firstResponder,
               responder is NSTextView || responder is NSTextField {
                return event
            }
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard mods.isEmpty else { return event }

            let visibleFiles = visibleUnstagedFiles + visibleStagedFiles
            guard !visibleFiles.isEmpty else { return event }

            switch event.keyCode {
            case 126: // Up arrow
                stepSelection(in: visibleFiles, delta: -1)
                return nil
            case 125: // Down arrow
                stepSelection(in: visibleFiles, delta: 1)
                return nil
            case 49: // Space: 暂存 / 取消暂存当前选中（支持多选批量）
                if let multi = activeMultiSelection {
                    if multi.isStaged {
                        appState.unstageFiles(multi.files)
                    } else {
                        appState.stageFiles(multi.files)
                    }
                    clearMultiSelection()
                    return nil
                }
                if let current = appState.selectedFile {
                    if current.isStaged {
                        appState.unstageFile(current)
                    } else {
                        appState.stageFile(current)
                    }
                    return nil
                }
                return event
            default:
                return event
            }
        }
    }

    private func removeChangesKeyboardMonitor() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }

    private func stepSelection(in files: [FileChange], delta: Int) {
        if let current = appState.selectedFile,
           let idx = files.firstIndex(where: { $0.id == current.id }) {
            let nextIdx = min(max(0, idx + delta), files.count - 1)
            if nextIdx != idx {
                let nextFile = files[nextIdx]
                clearMultiSelection()
                if nextFile.isStaged {
                    selectedStagedIDs = [nextFile.id]
                } else {
                    selectedUnstagedIDs = [nextFile.id]
                }
                selectionAnchorID = nextFile.id
                appState.selectFile(nextFile)
            }
        } else if let first = files.first {
            clearMultiSelection()
            if first.isStaged {
                selectedStagedIDs = [first.id]
            } else {
                selectedUnstagedIDs = [first.id]
            }
            selectionAnchorID = first.id
            appState.selectFile(first)
        }
    }
}

// MARK: - Drag Payload Codec

private enum ChangesDragPayload {
    private static let prefix = "vein-changes-drag:"

    static func encode(isStaged: Bool, paths: [String]) -> String {
        let tag = isStaged ? "S" : "U"
        return "\(prefix)\(tag):\(paths.joined(separator: "\n"))"
    }

    static func decode(_ raw: String) -> (isStaged: Bool, paths: [String])? {
        guard raw.hasPrefix(prefix) else { return nil }
        let rest = raw.dropFirst(prefix.count)
        guard rest.count >= 2 else { return nil }
        let tag = rest.prefix(1)
        guard tag == "S" || tag == "U", rest.dropFirst().first == ":" else { return nil }
        let payload = String(rest.dropFirst(2))
        let paths = payload.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        guard !paths.isEmpty else { return nil }
        return (tag == "S", paths)
    }
}

// MARK: - Section Header

private struct ChangeSectionHeader: View {
    @Environment(\.veinFontScale) private var fontScale
    let title: String
    let count: Int
    let conflictCount: Int
    let actionLabel: String
    let onAction: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 10.2 * fontScale, weight: .semibold))
                .tracking(0.8)
                .foregroundColor(VeinTheme.textMuted)

            Text("\(count)")
                .font(.system(size: 10.2 * fontScale, weight: .medium).monospacedDigit())
                .foregroundColor(VeinTheme.textSecondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(VeinTheme.elevated)
                .clipShape(Capsule())

            if conflictCount > 0 {
                Text("\(conflictCount) 冲突")
                    .font(.system(size: 9.6 * fontScale, weight: .semibold).monospacedDigit())
                    .foregroundColor(VeinTheme.delText)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(VeinTheme.delText.opacity(0.14))
                    .clipShape(Capsule())
            }

            Spacer()

            Button(action: onAction) {
                Text(actionLabel)
                    .font(.system(size: 10.8 * fontScale, weight: .medium))
                    .foregroundColor(isHovered ? VeinTheme.textPrimary : VeinTheme.textSecondary)
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
        }
        .padding(.horizontal, 12)
        .frame(height: ceil(28 * fontScale))
        .background(VeinTheme.sidebar.opacity(0.95))
    }
}

// MARK: - Tree Folder Row

private struct FileTreeFolderRow: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.veinFontScale) private var fontScale
    let folder: FileTreeFolder<FileChange>
    let depth: Int
    let isCollapsed: Bool
    let isStagedSection: Bool
    let onToggleCollapse: () -> Void
    let onBatchStageToggle: () -> Void
    let onBatchDiscard: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                .font(.system(size: 8.5 * fontScale, weight: .bold))
                .foregroundColor(VeinTheme.textMuted)
                .frame(width: 11)

            Image(systemName: isCollapsed ? "folder.fill" : "folder.fill")
                .font(.system(size: 11 * fontScale))
                .foregroundColor(VeinTheme.accent.opacity(0.75))

            Text(folder.displayPath)
                .font(.system(size: 11.4 * fontScale, weight: .medium))
                .foregroundColor(VeinTheme.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)

            Text("\(folder.fileCount)")
                .font(.system(size: 9.4 * fontScale, weight: .medium).monospacedDigit())
                .foregroundColor(VeinTheme.textMuted)
                .padding(.horizontal, 4.5)
                .padding(.vertical, 0.5)
                .background(VeinTheme.elevated)
                .clipShape(Capsule())

            Spacer(minLength: 4)

            if isHovered {
                HStack(spacing: 4) {
                    if !isStagedSection {
                        Button(action: onBatchDiscard) {
                            Image(systemName: "arrow.uturn.backward")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundColor(VeinTheme.delText.opacity(0.9))
                                .frame(width: 19, height: 19)
                                .background(VeinTheme.elevated)
                                .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help("放弃目录「\(folder.fullPath)」下全部 \(folder.fileCount) 个文件的改动")
                    }

                    Button(action: onBatchStageToggle) {
                        Image(systemName: isStagedSection ? "minus" : "plus")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(isStagedSection ? VeinTheme.textPrimary : VeinTheme.addText)
                            .frame(width: 19, height: 19)
                            .background(VeinTheme.elevated)
                            .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help(isStagedSection ? "取消暂存整个目录（\(folder.fileCount) 个文件）" : "暂存整个目录（\(folder.fileCount) 个文件）")
                }
            }
        }
        .padding(.leading, 8 + CGFloat(depth) * 14)
        .padding(.trailing, 8)
        .frame(height: ceil(24 * fontScale))
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isHovered ? VeinTheme.hover : Color.clear)
        )
        .padding(.horizontal, 5)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture { onToggleCollapse() }
        .contextMenu {
            Button(isStagedSection ? "取消暂存整个目录（\(folder.fileCount) 个文件）" : "暂存整个目录（\(folder.fileCount) 个文件）") {
                onBatchStageToggle()
            }
            if !isStagedSection {
                Button("放弃整个目录的改动…", role: .destructive) {
                    onBatchDiscard()
                }
            }
            Divider()
            Button("复制目录路径") {
                appState.copyToClipboard(folder.fullPath, label: "已复制目录路径")
            }
            Button("在访达中显示") {
                appState.revealInFinder(relativePath: folder.fullPath)
            }
        }
    }
}

// MARK: - File Row

private struct FileChangeRow: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.veinFontScale) private var fontScale
    let file: FileChange
    let depth: Int
    let showDirectorySubtitle: Bool
    let isSelected: Bool
    let isPrimarySelected: Bool
    let batchCount: Int
    let onSelect: () -> Void
    let onToggleStage: () -> Void
    let onBatchStageToggle: () -> Void
    let onDiscard: () -> Void
    @State private var isHovered = false
    @State private var isStageBtnHovered = false

    private var iconInfo: FileSemanticIconInfo {
        FileSemanticIcon.info(forFileName: file.fileName, extension: file.fileExtension)
    }

    var body: some View {
        HStack(spacing: 6) {
            // P0-3: Persistent subtle stage/unstage affordance (always visible & clickable)
            Button(action: onToggleStage) {
                Image(systemName: file.isStaged ? "checkmark.circle.fill" : "plus.circle")
                    .font(.system(size: 11.5 * fontScale, weight: .medium))
                    .foregroundColor(
                        file.isStaged
                            ? (isStageBtnHovered ? VeinTheme.delText : VeinTheme.addText.opacity(0.85))
                            : (isStageBtnHovered ? VeinTheme.addText : VeinTheme.textMuted.opacity(isHovered ? 0.9 : 0.45))
                    )
                    .frame(width: 16, height: 16)
            }
            .buttonStyle(.plain)
            .onHover { isStageBtnHovered = $0 }
            .help(file.isStaged ? "点击取消暂存" : "点击暂存文件")

            // Crisp monochrome-accent status glyph
            Text(file.kind.label)
                .font(.system(size: 9.4 * fontScale, weight: .bold, design: .monospaced))
                .foregroundColor(VeinTheme.statusColor(for: file.kind))
                .frame(width: ceil(15 * fontScale), height: ceil(15 * fontScale))
                .background(VeinTheme.statusColor(for: file.kind).opacity(0.13))
                .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))

            // P0-1: Semantic file-type icon
            Image(systemName: iconInfo.symbolName)
                .font(.system(size: 10.5 * fontScale))
                .foregroundColor(iconInfo.tint.opacity(0.9))
                .frame(width: 13)

            VStack(alignment: .leading, spacing: 0.5) {
                Text(file.fileName)
                    .font(.system(size: 11.8 * fontScale, weight: isPrimarySelected ? .semibold : .regular))
                    .foregroundColor(VeinTheme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if showDirectorySubtitle && !file.directoryPath.isEmpty {
                    Text(file.directoryPath)
                        .font(.system(size: 10 * fontScale))
                        .foregroundColor(VeinTheme.textMuted)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
            }

            Spacer(minLength: 4)

            if isHovered && !file.isStaged {
                Button(action: onDiscard) {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundColor(VeinTheme.textSecondary)
                        .frame(width: 19, height: 19)
                        .background(VeinTheme.elevated)
                        .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("放弃改动")
            } else if let adds = file.additions, let dels = file.deletions, (adds > 0 || dels > 0) {
                HStack(spacing: 3.5) {
                    if adds > 0 {
                        Text("+\(adds)")
                            .font(.system(size: 9.8 * fontScale, design: .monospaced))
                            .foregroundColor(VeinTheme.addText.opacity(0.9))
                    }
                    if dels > 0 {
                        Text("-\(dels)")
                            .font(.system(size: 9.8 * fontScale, design: .monospaced))
                            .foregroundColor(VeinTheme.delText.opacity(0.9))
                    }
                }
            }
        }
        .padding(.leading, 8 + CGFloat(depth) * 14)
        .padding(.trailing, 8)
        .padding(.vertical, showDirectorySubtitle && !file.directoryPath.isEmpty ? 4 : 3)
        .frame(minHeight: ceil(24 * fontScale))
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isSelected ? VeinTheme.selectedRow : (isHovered ? VeinTheme.hover : Color.clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(isSelected && !isPrimarySelected ? VeinTheme.accent.opacity(0.35) : Color.clear, lineWidth: 1)
        )
        .padding(.horizontal, 5)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture(count: 1) { onSelect() }
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                onToggleStage()
            }
        )
        .help("\(file.path)（双击快速\(file.isStaged ? "取消暂存" : "暂存")）")
        .contextMenu {
            if batchCount > 1 {
                Button(file.isStaged ? "取消暂存所选 \(batchCount) 个文件" : "暂存所选 \(batchCount) 个文件") {
                    onBatchStageToggle()
                }
                if !file.isStaged {
                    Button("放弃所选 \(batchCount) 个文件的改动…", role: .destructive) {
                        onDiscard()
                    }
                }
            } else {
                Button(file.isStaged ? "取消暂存" : "暂存文件") { onToggleStage() }
                if !file.isStaged {
                    Button("放弃改动…", role: .destructive) { onDiscard() }
                }
            }
            Divider()
            Button("查看此文件历史") {
                appState.showFileHistory(relativePath: file.path)
            }
            Button("复制相对路径") {
                appState.copyToClipboard(file.path, label: "已复制路径")
            }
            if let editor = appState.preferredEditor {
                Button("在 \(editor.name) 中打开") {
                    appState.openInPreferredEditor(relativePath: file.path)
                }
            }
            Button("在访达中显示") {
                appState.revealInFinder(relativePath: file.path)
            }
            Button("用默认应用打开") {
                appState.openFileInDefaultApp(relativePath: file.path)
            }
            if !file.isStaged && file.kind != .deleted {
                Divider()
                Button("添加到 .gitignore") {
                    appState.addFileToGitignore(file)
                }
            }
        }
    }
}

// MARK: - Clean Working Tree Empty State

private struct CleanWorkingTreeState: View {
    var body: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "checkmark.circle")
                .font(.system(size: 28, weight: .ultraLight))
                .foregroundColor(VeinTheme.textMuted)
            Text("工作区很干净")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(VeinTheme.textSecondary)
            Text("文件修改后会在此实时显示")
                .font(.system(size: 11.2))
                .foregroundColor(VeinTheme.textMuted)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Fork-Style Subject + Body Commit Composer

private struct CommitComposerView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var aiCommit: AICommitService
    @Environment(\.veinFontScale) private var fontScale

    @State private var isExpanded = false
    @State private var isAIHovered = false
    @State private var isReviewHovered = false
    @State private var isHistoryHovered = false
    @State private var isAmendHovered = false
    @State private var isPushHovered = false
    @State private var isExpandHovered = false

    private var messageParts: CommitMessageParts {
        CommitMessageParts.parse(appState.commitMessage)
    }

    private var subjectBinding: Binding<String> {
        Binding(
            get: { CommitMessageParts.parse(appState.commitMessage).subject },
            set: { newSubject in
                let sanitized = newSubject.replacingOccurrences(of: "\n", with: " ")
                var parts = CommitMessageParts.parse(appState.commitMessage)
                parts.subject = sanitized
                appState.commitMessage = parts.composed()
            }
        )
    }

    private var bodyBinding: Binding<String> {
        Binding(
            get: { CommitMessageParts.parse(appState.commitMessage).body },
            set: { newBody in
                var parts = CommitMessageParts.parse(appState.commitMessage)
                parts.body = newBody
                appState.commitMessage = parts.composed()
            }
        )
    }

    private var subjectLengthStatus: CommitSubjectLengthStatus {
        CommitMessageParts.subjectLengthStatus(for: messageParts.subject)
    }

    private var isStageAllAndCommitMode: Bool {
        appState.status.staged.isEmpty && !appState.status.unstaged.isEmpty && !appState.isAmend
    }

    private var canCommit: Bool {
        let hasMessage = !appState.commitMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return hasMessage && (!appState.status.staged.isEmpty || appState.isAmend || isStageAllAndCommitMode)
    }

    private var commitButtonTitle: String {
        if isStageAllAndCommitMode {
            return appState.autoPushAfterCommit ? "暂存并提交↑" : "暂存并提交"
        }
        switch (appState.isAmend, appState.autoPushAfterCommit) {
        case (true, true): return "修订↑"
        case (true, false): return "修订"
        case (false, true): return "提交↑"
        case (false, false): return "提交"
        }
    }

    private var commitCountBadge: Int? {
        guard !appState.isAmend else { return nil }
        if isStageAllAndCommitMode {
            return appState.status.unstaged.isEmpty ? nil : appState.status.unstaged.count
        }
        return appState.status.staged.isEmpty ? nil : appState.status.staged.count
    }

    private var recentCommitTemplates: [CommitSummary] {
        var seen: Set<String> = []
        var result: [CommitSummary] = []
        for commit in appState.commits {
            let clean = commit.subject.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty, seen.insert(clean).inserted else { continue }
            result.append(commit)
            if result.count >= 10 { break }
        }
        return result
    }

    private var bodyEditorHeight: CGFloat {
        ceil((isExpanded ? 124 : 46) * max(1.0, fontScale))
    }

    var body: some View {
        VStack(spacing: 0) {
            // P1-3: 标题输入行（单行 Subject + 实时 50/72 字数提示）
            HStack(spacing: 6) {
                TextField(
                    appState.isAmend ? "修订提交标题…" : "提交标题… (⌘↩)",
                    text: subjectBinding
                )
                .textFieldStyle(.plain)
                .font(.system(size: 12 * fontScale, weight: .medium))
                .foregroundColor(VeinTheme.textPrimary)
                .onSubmit {
                    if canCommit {
                        triggerPrimaryCommit()
                    }
                }

                let subjectLen = messageParts.subject.count
                if subjectLen > 0 {
                    Text("\(subjectLen)")
                        .font(.system(size: 9.8 * fontScale, weight: subjectLengthStatus == .overflow ? .semibold : .medium).monospacedDigit())
                        .foregroundColor(subjectCounterColor)
                        .padding(.horizontal, subjectLengthStatus == .overflow ? 4.5 : 2)
                        .padding(.vertical, 1)
                        .background(
                            subjectLengthStatus == .overflow
                                ? VeinTheme.modText.opacity(0.16)
                                : Color.clear
                        )
                        .clipShape(Capsule())
                        .help("标题字数：\(subjectLen)（推荐 ≤ 50 字，超过 72 字在终端或 PR 列表可能被截断）")
                }
            }
            .padding(.horizontal, 9)
            .frame(height: ceil(30 * fontScale))

            Rectangle()
                .fill(VeinTheme.hairline.opacity(0.55))
                .frame(height: 1)
                .padding(.horizontal, 6)

            // P1-3: 详细说明区（Body）
            ZStack(alignment: .topLeading) {
                if messageParts.body.isEmpty {
                    Text("详细说明（可选）…")
                        .font(.system(size: CommitTextView.fontSize * fontScale))
                        .foregroundColor(VeinTheme.textMuted.opacity(0.75))
                        .padding(.leading, CommitTextView.insetX)
                        .padding(.top, CommitTextView.insetY)
                        .allowsHitTesting(false)
                }

                CommitTextView(
                    text: bodyBinding,
                    isStreaming: aiCommit.isGenerating
                )
            }
            .frame(height: bodyEditorHeight)
            .padding(.vertical, 4)

            Rectangle()
                .fill(VeinTheme.hairline.opacity(0.7))
                .frame(height: 1)
                .padding(.horizontal, 6)

            // 输入框内底栏：AI 生成 / AI 审查 / 历史消息复用 / 修订 / 自动推送 / 展开 / 提交按钮
            HStack(spacing: 3) {
                // AI 生成（右键切换详略/语言/打开设置）
                Button {
                    appState.generateAICommitMessage()
                } label: {
                    Group {
                        if aiCommit.isGenerating {
                            ProgressView()
                                .controlSize(.mini)
                                .scaleEffect(0.7)
                        } else {
                            Image(systemName: "sparkles")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundColor(
                                    isAIHovered || aiCommit.config.isConfigured
                                        ? VeinTheme.accent
                                        : VeinTheme.textMuted
                                )
                        }
                    }
                    .frame(width: 22, height: 22)
                    .background(isAIHovered ? VeinTheme.elevated : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .buttonStyle(.plain)
                .onHover { isAIHovered = $0 }
                .disabled(!appState.status.hasChanges && !aiCommit.isGenerating)
                .help(aiCommit.isGenerating ? "点击取消 AI 生成" : "AI 生成提交说明（\(aiCommit.config.detailLevel.label)·\(aiCommit.config.language.label)，⌥⌘G，右键切换风格或设置）")
                .contextMenu {
                    ForEach(AICommitDetailLevel.allCases) { level in
                        Button {
                            aiCommit.setDetailLevel(level)
                            appState.generateAICommitMessage()
                        } label: {
                            if aiCommit.config.detailLevel == level {
                                Label("以「\(level.label)」模式生成", systemImage: "checkmark")
                            } else {
                                Text("以「\(level.label)」模式生成")
                            }
                        }
                    }
                    Divider()
                    ForEach(AICommitLanguage.allCases) { lang in
                        Button {
                            aiCommit.setLanguage(lang)
                            appState.generateAICommitMessage()
                        } label: {
                            if aiCommit.config.language == lang {
                                Label("语言：\(lang.label)", systemImage: "checkmark")
                            } else {
                                Text("语言：\(lang.label)")
                            }
                        }
                    }
                    Divider()
                    Button("AI 接口与风格设置…") {
                        appState.openAISettings(autoGenerateOnSave: false)
                    }
                }

                // AI 审查
                Button {
                    appState.reviewChangesWithAI()
                } label: {
                    Group {
                        if aiCommit.isReviewing {
                            ProgressView()
                                .controlSize(.mini)
                                .scaleEffect(0.7)
                        } else {
                            Image(systemName: "checkmark.shield")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundColor(isReviewHovered ? VeinTheme.accent : VeinTheme.textMuted)
                        }
                    }
                    .frame(width: 21, height: 22)
                    .background(isReviewHovered ? VeinTheme.elevated : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .buttonStyle(.plain)
                .onHover { isReviewHovered = $0 }
                .disabled(!appState.status.hasChanges && !aiCommit.isReviewing)
                .help("AI 提交前代码审查 (⇧⌥⌘R)")

                // P1-3: 最近提交消息复用
                Menu {
                    if recentCommitTemplates.isEmpty {
                        Text("暂无历史提交记录")
                    } else {
                        Section("复用最近提交说明") {
                            ForEach(recentCommitTemplates) { commit in
                                Button {
                                    appState.commitMessage = commit.subject
                                } label: {
                                    Text("\(commit.shortHash)  \(commit.subject)")
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                } label: {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(
                            recentCommitTemplates.isEmpty
                                ? VeinTheme.textMuted.opacity(0.45)
                                : (isHistoryHovered ? VeinTheme.textPrimary : VeinTheme.textMuted)
                        )
                        .frame(width: 21, height: 22)
                        .background(isHistoryHovered && !recentCommitTemplates.isEmpty ? VeinTheme.elevated : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .disabled(recentCommitTemplates.isEmpty)
                .onHover { isHistoryHovered = $0 }
                .help("复用最近 10 条提交说明")

                // 修订上次提交开关
                Button {
                    appState.toggleAmend(!appState.isAmend)
                } label: {
                    Text("修订")
                        .font(.system(size: 10, weight: appState.isAmend ? .semibold : .medium))
                        .foregroundColor(appState.isAmend ? VeinTheme.accent : (isAmendHovered ? VeinTheme.textPrimary : VeinTheme.textMuted))
                        .padding(.horizontal, 5.5)
                        .frame(height: 20)
                        .background(appState.isAmend ? VeinTheme.accent.opacity(0.15) : (isAmendHovered ? VeinTheme.elevated : Color.clear))
                        .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                }
                .buttonStyle(.plain)
                .onHover { isAmendHovered = $0 }
                .help(appState.isAmend ? "已开启：修订上一次提交 (Amend)" : "修订上一次提交 (Amend)")

                // 提交后自动推送开关
                Button {
                    appState.autoPushAfterCommit.toggle()
                } label: {
                    Image(systemName: appState.autoPushAfterCommit ? "arrow.up.circle.fill" : "arrow.up.circle")
                        .font(.system(size: 10.8, weight: .medium))
                        .foregroundColor(appState.autoPushAfterCommit ? VeinTheme.accent : (isPushHovered ? VeinTheme.textPrimary : VeinTheme.textMuted))
                        .frame(width: 21, height: 22)
                        .background(appState.autoPushAfterCommit ? VeinTheme.accent.opacity(0.14) : (isPushHovered ? VeinTheme.elevated : Color.clear))
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .buttonStyle(.plain)
                .onHover { isPushHovered = $0 }
                .help(appState.autoPushAfterCommit ? "已开启：提交后自动推送到远程" : "点击开启：提交后自动推送到远程")

                // 展开 / 收起输入框高度
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        isExpanded.toggle()
                    }
                } label: {
                    Image(systemName: isExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 9.2, weight: .medium))
                        .foregroundColor(isExpandHovered ? VeinTheme.textPrimary : VeinTheme.textMuted)
                        .frame(width: 20, height: 22)
                        .background(isExpandHovered ? VeinTheme.elevated : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .buttonStyle(.plain)
                .onHover { isExpandHovered = $0 }
                .help(isExpanded ? "收起输入框" : "展开输入框查看完整提交说明")

                Spacer(minLength: 2)

                // 主提交按钮（内置于输入框右下角，未暂存时自动变为「暂存并提交」）
                Button {
                    triggerPrimaryCommit()
                } label: {
                    HStack(spacing: 4) {
                        Text(commitButtonTitle)
                            .font(.system(size: 11, weight: .semibold))
                        if let count = commitCountBadge {
                            Text("\(count)")
                                .font(.system(size: 9.6, weight: .semibold).monospacedDigit())
                                .padding(.horizontal, 4.5)
                                .padding(.vertical, 0.5)
                                .background(Color.white.opacity(0.2))
                                .clipShape(Capsule())
                        }
                    }
                    .foregroundColor(canCommit ? .white : VeinTheme.textMuted)
                    .padding(.horizontal, 9)
                    .frame(height: 22)
                    .background(canCommit ? VeinTheme.accent : VeinTheme.elevated)
                    .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(!canCommit)
                .keyboardShortcut(.return, modifiers: [.command])
                .help(commitButtonHelpText)
            }
            .padding(.horizontal, 6)
            .frame(height: 30)
        }
        .background(VeinTheme.canvas)
        .clipShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                .stroke(VeinTheme.hairline, lineWidth: 1)
        )
        .padding(8)
        .background(VeinTheme.sidebar)
    }

    private var subjectCounterColor: Color {
        switch subjectLengthStatus {
        case .optimal: return VeinTheme.textMuted
        case .caution: return VeinTheme.textSecondary
        case .overflow: return VeinTheme.modText
        }
    }

    private var commitButtonHelpText: String {
        if isStageAllAndCommitMode {
            return appState.autoPushAfterCommit
                ? "暂存全部未暂存文件并提交推送 (⌘↩)"
                : "暂存全部未暂存文件并提交 (⌘↩)"
        }
        return appState.autoPushAfterCommit ? "提交并推送 (⌘↩)" : "提交 (⌘↩)"
    }

    private func triggerPrimaryCommit() {
        if isStageAllAndCommitMode {
            appState.stageAllAndCommit()
        } else {
            appState.performCommit()
        }
    }
}

// MARK: - Right Diff Workspace

private struct DiffWorkspacePane: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.veinFontScale) private var fontScale
    @State private var activeHunkIndex: Int = 0
    @State private var hunkJumpNonce: Int = 0

    var body: some View {
        VStack(spacing: 0) {
            PaneFocusIndicatorBar(isActive: appState.activePane == .detail)

            if let file = appState.selectedFile {
                VStack(spacing: 0) {
                    // Ultra-clean file bar
                    HStack(spacing: 8) {
                        Text(file.kind.description)
                            .font(.system(size: 10.2 * fontScale, weight: .semibold))
                            .foregroundColor(VeinTheme.statusColor(for: file.kind))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(VeinTheme.statusColor(for: file.kind).opacity(0.13))
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))

                        Text(file.path)
                            .font(.system(size: 12 * fontScale, weight: .medium, design: .monospaced))
                            .foregroundColor(VeinTheme.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        if let diff = appState.currentWorkingDiff, (diff.totalAdditions > 0 || diff.totalDeletions > 0) {
                            HStack(spacing: 5) {
                                Text("+\(diff.totalAdditions)")
                                    .foregroundColor(VeinTheme.addText)
                                Text("-\(diff.totalDeletions)")
                                    .foregroundColor(VeinTheme.delText)
                            }
                            .font(.system(size: 11 * fontScale, weight: .medium, design: .monospaced))
                            .fixedSize()
                        }

                        Spacer(minLength: 4)

                        if !appState.selectedDiffLineIDs.isEmpty {
                            Text("已选 \(appState.selectedDiffLineIDs.count) 行")
                                .font(.system(size: 10.8, weight: .medium))
                                .foregroundColor(VeinTheme.accent)
                            Button("清除") {
                                appState.selectedDiffLineIDs = []
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.8, weight: .medium))
                            .foregroundColor(VeinTheme.textSecondary)
                        }

                        if let diff = appState.currentWorkingDiff, !diff.hunks.isEmpty, appState.currentWorkingImageDiff == nil {
                            DiffHunkStepper(
                                hunkCount: diff.hunks.count,
                                activeHunkIndex: $activeHunkIndex,
                                hunkJumpNonce: $hunkJumpNonce
                            )
                            DiffContextModeMenu()
                            DiffSoftWrapToggle()
                        }

                        IgnoreWhitespaceToggle()

                        DiffModeToggle()

                        Button {
                            if file.isStaged {
                                appState.unstageFile(file)
                            } else {
                                appState.stageFile(file)
                            }
                        } label: {
                            Text(file.isStaged ? "取消暂存" : (file.kind == .unmerged ? "标记已解决" : "暂存文件"))
                                .font(.system(size: 11.2, weight: .medium))
                                .foregroundColor(VeinTheme.textPrimary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(VeinTheme.elevated)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .stroke(VeinTheme.hairline, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .fixedSize()
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 38)
                    .background(VeinTheme.canvas)

                    Rectangle()
                        .fill(VeinTheme.hairline)
                        .frame(height: 1)

                    // Content: 冲突文件优先使用内置冲突解决视图；图片支持可视化并排/滑块对比
                    if file.kind == .unmerged {
                        if let conflictDoc = appState.currentConflictDoc {
                            ConflictResolverView(file: file, document: conflictDoc)
                        } else {
                            NonTextConflictResolverView(file: file)
                        }
                    } else if let imageDiff = appState.currentWorkingImageDiff {
                        ImageDiffView(snapshot: imageDiff)
                    } else if let diff = appState.currentWorkingDiff {
                        if diff.isBinary {
                            DiffPlaceholderView(icon: "doc.zipper", title: "二进制文件已变更", subtitle: file.path)
                        } else if diff.isTooLarge {
                            DiffPlaceholderView(icon: "doc.text.magnifyingglass", title: "文件过大，已跳过预览", subtitle: "超过 8,000 行以保持流畅性能")
                        } else if diff.hunks.isEmpty {
                            DiffPlaceholderView(icon: "doc", title: "无文本差异", subtitle: "仅权限变更、空文件或纯重命名")
                        } else {
                            SearchableDiffView(
                                diff: diff,
                                mode: appState.diffDisplayMode,
                                isInteractive: true,
                                softWrap: appState.diffSoftWrap,
                                selectedLineIDs: $appState.selectedDiffLineIDs,
                                activeHunkIndex: $activeHunkIndex,
                                hunkJumpNonce: $hunkJumpNonce,
                                onStageHunk: { hunk in appState.stageOrUnstageHunk(hunk) },
                                onDiscardHunk: { hunk in appState.requestDiscardHunk(hunk) },
                                onApplySelectedLines: { hunk in appState.applySelectedLines(in: hunk) },
                                onCopied: { msg in appState.showToast(msg) }
                            )
                        }
                    } else {
                        Spacer()
                    }
                }
                .onChange(of: file.id) { _, _ in
                    activeHunkIndex = 0
                    hunkJumpNonce = 0
                }
            } else {
                DiffPlaceholderView(
                    icon: "sparkles",
                    title: "当前没有未提交改动",
                    subtitle: "修改文件即可实时预览，或按 ⌘K 呼出命令面板"
                )
            }
        }
    }
}

struct DiffHunkStepper: View {
    let hunkCount: Int
    @Binding var activeHunkIndex: Int
    @Binding var hunkJumpNonce: Int

    var body: some View {
        HStack(spacing: 2) {
            Button {
                step(-1)
            } label: {
                Image(systemName: "chevron.up")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(VeinTheme.textSecondary)
                    .frame(width: 19, height: 20)
            }
            .buttonStyle(.plain)
            .help("上一处改动块 (⌥↑)")

            Text("\(min(activeHunkIndex, max(0, hunkCount - 1)) + 1)/\(hunkCount)")
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundColor(VeinTheme.textMuted)
                .padding(.horizontal, 2)

            Button {
                step(1)
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(VeinTheme.textSecondary)
                    .frame(width: 19, height: 20)
            }
            .buttonStyle(.plain)
            .help("下一处改动块 (⌥↓)")
        }
        .padding(.horizontal, 3)
        .frame(height: 24)
        .background(VeinTheme.midPane)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(VeinTheme.hairline, lineWidth: 1)
        )
        .fixedSize()
    }

    private func step(_ delta: Int) {
        guard hunkCount > 0 else { return }
        activeHunkIndex = (activeHunkIndex + delta + hunkCount) % hunkCount
        hunkJumpNonce += 1
    }
}

struct DiffContextModeMenu: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        Menu {
            ForEach(DiffContextMode.allCases) { mode in
                Button {
                    appState.diffContextMode = mode
                } label: {
                    if appState.diffContextMode == mode {
                        Label("上下文：\(mode.label)", systemImage: "checkmark")
                    } else {
                        Text("上下文：\(mode.label)")
                    }
                }
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "arrow.up.and.down.text.horizontal")
                    .font(.system(size: 9.5, weight: .medium))
                Text(appState.diffContextMode.shortLabel)
                    .font(.system(size: 10.2, weight: appState.diffContextMode != .compact ? .semibold : .medium))
            }
            .foregroundColor(appState.diffContextMode != .compact ? VeinTheme.accent : VeinTheme.textMuted)
            .padding(.horizontal, 7)
            .frame(height: 24)
            .background(appState.diffContextMode != .compact ? VeinTheme.accent.opacity(0.14) : VeinTheme.midPane)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(appState.diffContextMode != .compact ? VeinTheme.accent.opacity(0.35) : VeinTheme.hairline, lineWidth: 1)
            )
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("切换 Diff 上下文展开行数（3 行 / 10 行 / 全文）")
    }
}

struct DiffSoftWrapToggle: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        Button {
            appState.diffSoftWrap.toggle()
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "text.word.spacing")
                    .font(.system(size: 9.5, weight: .medium))
                Text("折行")
                    .font(.system(size: 10.4, weight: appState.diffSoftWrap ? .semibold : .medium))
            }
            .foregroundColor(appState.diffSoftWrap ? VeinTheme.accent : VeinTheme.textMuted)
            .padding(.horizontal, 7)
            .frame(height: 24)
            .background(appState.diffSoftWrap ? VeinTheme.accent.opacity(0.14) : VeinTheme.midPane)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(appState.diffSoftWrap ? VeinTheme.accent.opacity(0.35) : VeinTheme.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help(appState.diffSoftWrap ? "已开启自动折行（点击恢复横向滚动）" : "点击开启长代码自动折行")
    }
}

struct IgnoreWhitespaceToggle: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        Button {
            appState.ignoreWhitespace.toggle()
        } label: {
            Text("忽略空白")
                .font(.system(size: 10.6, weight: appState.ignoreWhitespace ? .semibold : .medium))
                .foregroundColor(appState.ignoreWhitespace ? VeinTheme.accent : VeinTheme.textMuted)
                .padding(.horizontal, 7.5)
                .padding(.vertical, 4)
                .background(appState.ignoreWhitespace ? VeinTheme.accent.opacity(0.14) : VeinTheme.sidebar)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(appState.ignoreWhitespace ? VeinTheme.accent.opacity(0.35) : VeinTheme.hairline, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .help(appState.ignoreWhitespace ? "当前已忽略空白字符改动 (git diff -w)" : "点击忽略缩进与空白字符改动")
    }
}

struct DiffModeToggle: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        HStack(spacing: 1) {
            ForEach(DiffDisplayMode.allCases) { mode in
                let active = appState.diffDisplayMode == mode
                Button {
                    appState.setDiffDisplayMode(mode)
                } label: {
                    Text(mode.label)
                        .font(.system(size: 10.8, weight: active ? .semibold : .medium))
                        .foregroundColor(active ? VeinTheme.textPrimary : VeinTheme.textMuted)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(active ? VeinTheme.elevated : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(VeinTheme.sidebar)
        .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                .stroke(VeinTheme.hairline, lineWidth: 1)
        )
    }
}

struct DiffPlaceholderView: View {
    let icon: String
    let title: String
    let subtitle: String

    var body: some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: icon)
                .font(.system(size: 26, weight: .ultraLight))
                .foregroundColor(VeinTheme.textMuted)
            Text(title)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundColor(VeinTheme.textSecondary)
            Text(subtitle)
                .font(.system(size: 11.5))
                .foregroundColor(VeinTheme.textMuted)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(VeinTheme.canvas)
    }
}
