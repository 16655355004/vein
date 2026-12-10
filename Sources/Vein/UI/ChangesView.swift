import SwiftUI

struct ChangesView: View {
    @EnvironmentObject var appState: AppState
    @State private var sidebarWidth: CGFloat = 278

    var body: some View {
        HSplitView {
            // Left Sidebar: Changes + Commit Composer
            VStack(spacing: 0) {
                if appState.status.hasChanges {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            if !appState.status.staged.isEmpty {
                                ChangeSectionHeader(
                                    title: "STAGED",
                                    count: appState.status.staged.count,
                                    actionLabel: "Unstage All",
                                    onAction: { appState.unstageAll() }
                                )
                                ForEach(appState.status.staged) { file in
                                    FileChangeRow(
                                        file: file,
                                        isSelected: appState.selectedFile?.id == file.id,
                                        onSelect: { appState.selectFile(file) },
                                        onToggleStage: { appState.unstageFile(file) },
                                        onDiscard: { appState.confirmDiscard(file) }
                                    )
                                }
                            }

                            if !appState.status.unstaged.isEmpty {
                                ChangeSectionHeader(
                                    title: "CHANGES",
                                    count: appState.status.unstaged.count,
                                    actionLabel: "Stage All",
                                    onAction: { appState.stageAll() }
                                )
                                .padding(.top, appState.status.staged.isEmpty ? 0 : 10)

                                ForEach(appState.status.unstaged) { file in
                                    FileChangeRow(
                                        file: file,
                                        isSelected: appState.selectedFile?.id == file.id,
                                        onSelect: { appState.selectFile(file) },
                                        onToggleStage: { appState.stageFile(file) },
                                        onDiscard: { appState.confirmDiscard(file) }
                                    )
                                }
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
    }
}

// MARK: - Section Header

private struct ChangeSectionHeader: View {
    let title: String
    let count: Int
    let actionLabel: String
    let onAction: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 10.2, weight: .semibold))
                .tracking(0.8)
                .foregroundColor(VeinTheme.textMuted)

            Text("\(count)")
                .font(.system(size: 10.2, weight: .medium).monospacedDigit())
                .foregroundColor(VeinTheme.textSecondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(VeinTheme.elevated)
                .clipShape(Capsule())

            Spacer()

            Button(action: onAction) {
                Text(actionLabel)
                    .font(.system(size: 10.8, weight: .medium))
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
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundColor(VeinTheme.statusColor(for: file.kind))
                .frame(width: 16, height: 16)
                .background(VeinTheme.statusColor(for: file.kind).opacity(0.13))
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))

            VStack(alignment: .leading, spacing: 1) {
                Text(file.fileName)
                    .font(.system(size: 12.2, weight: isSelected ? .semibold : .regular))
                    .foregroundColor(VeinTheme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if !file.directoryPath.isEmpty {
                    Text(file.directoryPath)
                        .font(.system(size: 10.4))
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
                        .help("Discard changes")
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
                    .help(file.isStaged ? "Unstage file" : "Stage file")
                }
            } else if let adds = file.additions, let dels = file.deletions, (adds > 0 || dels > 0) {
                HStack(spacing: 4) {
                    if adds > 0 {
                        Text("+\(adds)")
                            .font(.system(size: 10.2, design: .monospaced))
                            .foregroundColor(VeinTheme.addText.opacity(0.9))
                    }
                    if dels > 0 {
                        Text("-\(dels)")
                            .font(.system(size: 10.2, design: .monospaced))
                            .foregroundColor(VeinTheme.delText.opacity(0.9))
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isSelected ? VeinTheme.selectedRow : (isHovered ? VeinTheme.hover : Color.clear))
        )
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture { onSelect() }
        .contextMenu {
            Button(file.isStaged ? "Unstage File" : "Stage File") { onToggleStage() }
            if !file.isStaged {
                Button("Discard Changes…", role: .destructive) { onDiscard() }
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
            Text("Working tree clean")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(VeinTheme.textSecondary)
            Text("Edits appear here live")
                .font(.system(size: 11.2))
                .foregroundColor(VeinTheme.textMuted)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Minimalist Commit Composer

private struct CommitComposerView: View {
    @EnvironmentObject var appState: AppState

    private var canCommit: Bool {
        let hasMessage = !appState.commitMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return hasMessage && (!appState.status.staged.isEmpty || appState.isAmend)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topLeading) {
                if appState.commitMessage.isEmpty {
                    Text(appState.isAmend ? "Amend commit message…" : "Commit summary…")
                        .font(.system(size: 12.2))
                        .foregroundColor(VeinTheme.textMuted)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 8)
                        .allowsHitTesting(false)
                }

                TextEditor(text: $appState.commitMessage)
                    .font(.system(size: 12.2))
                    .foregroundColor(VeinTheme.textPrimary)
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 4)
                    .frame(minHeight: 62, maxHeight: 94)
            }
            .background(VeinTheme.canvas)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(VeinTheme.hairline, lineWidth: 1)
            )

            HStack(spacing: 8) {
                Toggle(isOn: Binding(
                    get: { appState.isAmend },
                    set: { appState.toggleAmend($0) }
                )) {
                    Text("Amend")
                        .font(.system(size: 11.2, weight: .medium))
                        .foregroundColor(VeinTheme.textSecondary)
                }
                .toggleStyle(.checkbox)
                .controlSize(.small)

                Spacer()

                if appState.status.staged.isEmpty && !appState.status.unstaged.isEmpty && !appState.isAmend {
                    Button {
                        appState.stageAll()
                    } label: {
                        Text("Stage All")
                            .font(.system(size: 11.2, weight: .medium))
                            .foregroundColor(VeinTheme.textSecondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(VeinTheme.elevated)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(VeinTheme.hairline, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    appState.performCommit()
                } label: {
                    HStack(spacing: 5) {
                        Text(appState.isAmend ? "Amend" : "Commit")
                            .font(.system(size: 11.8, weight: .semibold))
                        if !appState.status.staged.isEmpty && !appState.isAmend {
                            Text("\(appState.status.staged.count)")
                                .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color.white.opacity(0.18))
                                .clipShape(Capsule())
                        }
                    }
                    .foregroundColor(canCommit ? .white : VeinTheme.textMuted)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(canCommit ? VeinTheme.accent : VeinTheme.elevated)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(!canCommit)
                .keyboardShortcut(.return, modifiers: [.command])
            }
        }
        .padding(12)
        .background(VeinTheme.sidebar)
    }
}

// MARK: - Right Diff Workspace

private struct DiffWorkspacePane: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        if let file = appState.selectedFile {
            VStack(spacing: 0) {
                // Ultra-clean file bar
                HStack(spacing: 10) {
                    Text(file.kind.description)
                        .font(.system(size: 10.2, weight: .semibold))
                        .foregroundColor(VeinTheme.statusColor(for: file.kind))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(VeinTheme.statusColor(for: file.kind).opacity(0.13))
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))

                    Text(file.path)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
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
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                    }

                    Spacer()

                    if !appState.selectedDiffLineIDs.isEmpty {
                        Text("\(appState.selectedDiffLineIDs.count) selected")
                            .font(.system(size: 10.8, weight: .medium))
                            .foregroundColor(VeinTheme.accent)
                        Button("Clear") {
                            appState.selectedDiffLineIDs = []
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.8, weight: .medium))
                        .foregroundColor(VeinTheme.textSecondary)
                    }

                    DiffModeToggle()

                    Button {
                        if file.isStaged {
                            appState.unstageFile(file)
                        } else {
                            appState.stageFile(file)
                        }
                    } label: {
                        Text(file.isStaged ? "Unstage File" : "Stage File")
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

                // Content
                if let diff = appState.currentWorkingDiff {
                    if diff.isBinary {
                        DiffPlaceholderView(icon: "doc.zipper", title: "Binary file changed", subtitle: file.path)
                    } else if diff.isTooLarge {
                        DiffPlaceholderView(icon: "doc.text.magnifyingglass", title: "Diff omitted for speed", subtitle: "File exceeds 8,000 lines")
                    } else if diff.hunks.isEmpty {
                        DiffPlaceholderView(icon: "doc", title: "No textual diff", subtitle: "Mode change, empty file, or rename without edits")
                    } else {
                        NativeDiffView(
                            diff: diff,
                            mode: appState.diffDisplayMode,
                            isInteractive: true,
                            selectedLineIDs: $appState.selectedDiffLineIDs,
                            onStageHunk: { hunk in appState.stageOrUnstageHunk(hunk) },
                            onDiscardHunk: { hunk in appState.discardHunk(hunk) },
                            onApplySelectedLines: { hunk in appState.applySelectedLines(in: hunk) }
                        )
                    }
                } else {
                    Spacer()
                }
            }
        } else {
            DiffPlaceholderView(
                icon: "sparkles",
                title: "Everything is clean",
                subtitle: "Modify a file or press ⌘K to jump anywhere"
            )
        }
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
