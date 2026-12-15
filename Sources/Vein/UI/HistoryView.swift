import SwiftUI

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

                        Text("\(detail.files.count) 个文件")
                            .font(.system(size: 11 * fontScale, weight: .medium).monospacedDigit())
                            .foregroundColor(VeinTheme.textSecondary)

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

                // Compact Horizontal File Pills Strip
                if !detail.files.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(detail.files) { file in
                                let active = appState.selectedCommitFile?.id == file.id
                                Button {
                                    appState.selectCommitFile(file)
                                } label: {
                                    HStack(spacing: 5) {
                                        Text(file.kind.label)
                                            .font(.system(size: 9.5 * fontScale, weight: .bold, design: .monospaced))
                                            .foregroundColor(VeinTheme.statusColor(for: file.kind))

                                        Text(file.fileName)
                                            .font(.system(size: 11.4 * fontScale, weight: active ? .semibold : .regular))
                                            .foregroundColor(active ? VeinTheme.textPrimary : VeinTheme.textSecondary)

                                        if !file.isBinary && (file.additions > 0 || file.deletions > 0) {
                                            HStack(spacing: 3) {
                                                if file.additions > 0 {
                                                    Text("+\(file.additions)")
                                                        .foregroundColor(VeinTheme.addText)
                                                }
                                                if file.deletions > 0 {
                                                    Text("-\(file.deletions)")
                                                        .foregroundColor(VeinTheme.delText)
                                                }
                                            }
                                            .font(.system(size: 10, design: .monospaced))
                                        }
                                    }
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(active ? VeinTheme.selectedRow : VeinTheme.elevated)
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .stroke(active ? VeinTheme.accent.opacity(0.45) : VeinTheme.hairline, lineWidth: 1)
                                    )
                                }
                                .buttonStyle(.plain)
                                .help(file.path)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                    }
                    .background(VeinTheme.sidebar.opacity(0.55))

                    Rectangle()
                        .fill(VeinTheme.hairline)
                        .frame(height: 1)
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
                        NativeDiffView(
                            diff: diff,
                            mode: appState.diffDisplayMode,
                            isInteractive: false,
                            selectedLineIDs: $dummySelection
                        )
                    }
                } else {
                    DiffPlaceholderView(icon: "doc.plaintext", title: "选择文件查看改动", subtitle: "点击上方文件标签预览差异")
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
