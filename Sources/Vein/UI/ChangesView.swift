import SwiftUI
import AppKit

struct ChangesView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.veinFontScale) private var fontScale
    @State private var sidebarWidth: CGFloat = 278
    @State private var keyMonitor: Any?

    private var filteredStaged: [FileChange] {
        filterFiles(appState.status.staged)
    }

    private var filteredUnstaged: [FileChange] {
        filterFiles(appState.status.unstaged)
    }

    private func filterFiles(_ files: [FileChange]) -> [FileChange] {
        let q = appState.changesFileFilter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return files }
        return files.filter { $0.path.lowercased().contains(q) }
    }

    var body: some View {
        HSplitView {
            // Left Sidebar: Operation Banner + File Filter + Changes + Commit Composer
            VStack(spacing: 0) {
                RepoOperationBanner()

                if appState.status.hasChanges {
                    // 轻量文件筛选栏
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
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(VeinTheme.sidebar)

                    Rectangle()
                        .fill(VeinTheme.hairline)
                        .frame(height: 1)

                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            if !filteredStaged.isEmpty {
                                ChangeSectionHeader(
                                    title: "已暂存",
                                    count: filteredStaged.count,
                                    actionLabel: "取消全部",
                                    onAction: { appState.unstageAll() }
                                )
                                ForEach(filteredStaged) { file in
                                    FileChangeRow(
                                        file: file,
                                        isSelected: appState.selectedFile?.id == file.id,
                                        onSelect: { appState.selectFile(file) },
                                        onToggleStage: { appState.unstageFile(file) },
                                        onDiscard: { appState.confirmDiscard(file) }
                                    )
                                }
                            }

                            if !filteredUnstaged.isEmpty {
                                ChangeSectionHeader(
                                    title: "未暂存",
                                    count: filteredUnstaged.count,
                                    actionLabel: "暂存全部",
                                    onAction: { appState.stageAll() }
                                )
                                .padding(.top, filteredStaged.isEmpty ? 0 : 10)

                                ForEach(filteredUnstaged) { file in
                                    FileChangeRow(
                                        file: file,
                                        isSelected: appState.selectedFile?.id == file.id,
                                        onSelect: { appState.selectFile(file) },
                                        onToggleStage: { appState.stageFile(file) },
                                        onDiscard: { appState.confirmDiscard(file) }
                                    )
                                }
                            }

                            if filteredStaged.isEmpty && filteredUnstaged.isEmpty {
                                Text("没有匹配的变更文件")
                                    .font(.system(size: 11.8))
                                    .foregroundColor(VeinTheme.textMuted)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 32)
                            }
                        }
                        .padding(.vertical, 8)
                    }
                } else {
                    CleanWorkingTreeState()
                }

                Rectangle()
                    .fill(VeinTheme.hairline)
                    .frame(height: 1)

                CommitComposerView()
            }
            .frame(minWidth: 230, idealWidth: 278, maxWidth: 380)
            .background(VeinTheme.sidebar)

            // Right Pane: Diff Workspace
            DiffWorkspacePane()
                .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
                .background(VeinTheme.canvas)
        }
        .onAppear { installChangesKeyboardMonitor() }
        .onDisappear { removeChangesKeyboardMonitor() }
    }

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

            let visibleFiles = filteredStaged + filteredUnstaged
            guard !visibleFiles.isEmpty else { return event }

            switch event.keyCode {
            case 126: // Up arrow
                stepSelection(in: visibleFiles, delta: -1)
                return nil
            case 125: // Down arrow
                stepSelection(in: visibleFiles, delta: 1)
                return nil
            case 49: // Space: 暂存 / 取消暂存当前选中文件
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
                appState.selectFile(files[nextIdx])
            }
        } else if let first = files.first {
            appState.selectFile(first)
        }
    }
}

// MARK: - Section Header

private struct ChangeSectionHeader: View {
    @Environment(\.veinFontScale) private var fontScale
    let title: String
    let count: Int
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

            Spacer()

            Button(action: onAction) {
                Text(actionLabel)
                    .font(.system(size: 10.8 * fontScale, weight: .medium))
                    .foregroundColor(isHovered ? VeinTheme.textPrimary : VeinTheme.textSecondary)
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }
}

// MARK: - File Row

private struct FileChangeRow: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.veinFontScale) private var fontScale
    let file: FileChange
    let isSelected: Bool
    let onSelect: () -> Void
    let onToggleStage: () -> Void
    let onDiscard: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 8) {
            // Crisp monochrome-accent status glyph
            Text(file.kind.label)
                .font(.system(size: 10 * fontScale, weight: .bold, design: .monospaced))
                .foregroundColor(VeinTheme.statusColor(for: file.kind))
                .frame(width: ceil(16 * fontScale), height: ceil(16 * fontScale))
                .background(VeinTheme.statusColor(for: file.kind).opacity(0.13))
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))

            VStack(alignment: .leading, spacing: 1) {
                Text(file.fileName)
                    .font(.system(size: 12.2 * fontScale, weight: isSelected ? .semibold : .regular))
                    .foregroundColor(VeinTheme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if !file.directoryPath.isEmpty {
                    Text(file.directoryPath)
                        .font(.system(size: 10.4 * fontScale))
                        .foregroundColor(VeinTheme.textMuted)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
            }

            Spacer(minLength: 4)

            if isHovered {
                HStack(spacing: 4) {
                    if !file.isStaged {
                        Button(action: onDiscard) {
                            Image(systemName: "arrow.uturn.backward")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(VeinTheme.textSecondary)
                                .frame(width: 20, height: 20)
                                .background(VeinTheme.elevated)
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help("放弃改动")
                    }

                    Button(action: onToggleStage) {
                        Image(systemName: file.isStaged ? "minus" : "plus")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(file.isStaged ? VeinTheme.textPrimary : VeinTheme.addText)
                            .frame(width: 20, height: 20)
                            .background(VeinTheme.elevated)
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help(file.isStaged ? "取消暂存" : "暂存文件")
                }
            } else if let adds = file.additions, let dels = file.deletions, (adds > 0 || dels > 0) {
                HStack(spacing: 4) {
                    if adds > 0 {
                        Text("+\(adds)")
                            .font(.system(size: 10.2 * fontScale, design: .monospaced))
                            .foregroundColor(VeinTheme.addText.opacity(0.9))
                    }
                    if dels > 0 {
                        Text("-\(dels)")
                            .font(.system(size: 10.2 * fontScale, design: .monospaced))
                            .foregroundColor(VeinTheme.delText.opacity(0.9))
                    }
                }
            }
        }
        .frame(minHeight: ceil(22 * fontScale))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isSelected ? VeinTheme.selectedRow : (isHovered ? VeinTheme.hover : Color.clear))
        )
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture { onSelect() }
        .contextMenu {
            Button(file.isStaged ? "取消暂存" : "暂存文件") { onToggleStage() }
            if !file.isStaged {
                Button("放弃改动…", role: .destructive) { onDiscard() }
            }
            Divider()
            Button("复制相对路径") {
                appState.copyToClipboard(file.path, label: "已复制路径")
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

// MARK: - Compact Unified Commit Composer (All controls tucked cleanly inside input card)

private struct CommitComposerView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var aiCommit: AICommitService
    @Environment(\.veinFontScale) private var fontScale

    @State private var isExpanded = false
    @State private var isAIHovered = false
    @State private var isReviewHovered = false
    @State private var isAmendHovered = false
    @State private var isPushHovered = false
    @State private var isExpandHovered = false

    private var canCommit: Bool {
        let hasMessage = !appState.commitMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return hasMessage && (!appState.status.staged.isEmpty || appState.isAmend)
    }

    private var commitButtonTitle: String {
        switch (appState.isAmend, appState.autoPushAfterCommit) {
        case (true, true): return "修订↑"
        case (true, false): return "修订"
        case (false, true): return "提交↑"
        case (false, false): return "提交"
        }
    }

    private var editorHeight: CGFloat {
        ceil((isExpanded ? 148 : 66) * max(1.0, fontScale))
    }

    var body: some View {
        VStack(spacing: 0) {
            // 文本输入区：独立垂直留白，滚动绝不贴边裁切，且无悬浮图标遮挡文字
            ZStack(alignment: .topLeading) {
                if appState.commitMessage.isEmpty {
                    Text(appState.isAmend ? "修订上一次提交说明…" : "输入提交说明… (⌘↩)")
                        .font(.system(size: CommitTextView.fontSize * fontScale))
                        .foregroundColor(VeinTheme.textMuted)
                        .padding(.leading, CommitTextView.insetX)
                        .padding(.top, CommitTextView.insetY)
                        .allowsHitTesting(false)
                }

                CommitTextView(
                    text: $appState.commitMessage,
                    isStreaming: aiCommit.isGenerating
                )
            }
            .frame(height: editorHeight)
            .padding(.vertical, 6)

            Rectangle()
                .fill(VeinTheme.hairline.opacity(0.7))
                .frame(height: 1)
                .padding(.horizontal, 6)

            // 输入框内底栏：所有快捷开关与提交按钮集成在一行极简工具条中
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

                // 无已暂存文件时，提供极简一键暂存按钮
                if appState.status.staged.isEmpty && !appState.status.unstaged.isEmpty && !appState.isAmend {
                    Button {
                        appState.stageAll()
                    } label: {
                        Text("+暂存")
                            .font(.system(size: 10.2, weight: .medium))
                            .foregroundColor(VeinTheme.textSecondary)
                            .padding(.horizontal, 6.5)
                            .frame(height: 22)
                            .background(VeinTheme.elevated)
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .stroke(VeinTheme.hairline, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .help("暂存全部改动 (⇧⌘A)")
                }

                // 主提交按钮（内置于输入框右下角）
                Button {
                    appState.performCommit()
                } label: {
                    HStack(spacing: 4) {
                        Text(commitButtonTitle)
                            .font(.system(size: 11, weight: .semibold))
                        if !appState.status.staged.isEmpty && !appState.isAmend {
                            Text("\(appState.status.staged.count)")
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
                .help(appState.autoPushAfterCommit ? "提交并推送 (⌘↩)" : "提交 (⌘↩)")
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
}

// MARK: - Right Diff Workspace

private struct DiffWorkspacePane: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.veinFontScale) private var fontScale

    var body: some View {
        if let file = appState.selectedFile {
            VStack(spacing: 0) {
                // Ultra-clean file bar
                HStack(spacing: 10) {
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
                    }

                    Spacer()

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
                }
                .padding(.horizontal, 14)
                .frame(height: 38)
                .background(VeinTheme.canvas)

                Rectangle()
                    .fill(VeinTheme.hairline)
                    .frame(height: 1)

                // Content: 冲突文件优先使用内置冲突解决视图；二进制/删除类冲突提供专用兜底面板
                if file.kind == .unmerged {
                    if let conflictDoc = appState.currentConflictDoc {
                        ConflictResolverView(file: file, document: conflictDoc)
                    } else {
                        NonTextConflictResolverView(file: file)
                    }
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
                            selectedLineIDs: $appState.selectedDiffLineIDs,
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
        } else {
            DiffPlaceholderView(
                icon: "sparkles",
                title: "当前没有未提交改动",
                subtitle: "修改文件即可实时预览，或按 ⌘K 呼出命令面板"
            )
        }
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
