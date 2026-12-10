import SwiftUI

struct HistoryView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        HSplitView {
            // Left: Search + High-Speed Native Commit Graph
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11.5))
                        .foregroundColor(VeinTheme.textMuted)

                    TextField("Filter commits…", text: Binding(
                        get: { appState.historySearch },
                        set: { appState.updateHistorySearch($0) }
                    ))
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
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

                    Button {
                        appState.showAllBranches.toggle()
                        Task { await appState.reloadCommits(silent: true) }
                    } label: {
                        Text(appState.showAllBranches ? "All" : "HEAD")
                            .font(.system(size: 10.2, weight: .semibold))
                            .foregroundColor(appState.showAllBranches ? VeinTheme.accent : VeinTheme.textSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(VeinTheme.elevated)
                            .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help(appState.showAllBranches ? "Showing all branches" : "Showing current branch only")
                }
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(VeinTheme.sidebar)

                Rectangle()
                    .fill(VeinTheme.hairline)
                    .frame(height: 1)

                if appState.graphRows.isEmpty {
                    DiffPlaceholderView(
                        icon: "clock",
                        title: appState.historySearch.isEmpty ? "No commits yet" : "No matching commits",
                        subtitle: appState.historySearch.isEmpty ? "Make your first commit in Changes" : "Try a different search term"
                    )
                } else {
                    NativeCommitGraphView(
                        rows: appState.graphRows,
                        selectedHash: appState.selectedCommit?.hash,
                        onSelect: { commit in appState.selectCommit(commit) },
                        onCopySHA: { commit in appState.copyToClipboard(commit.hash, label: "Copied \(commit.shortHash)") },
                        onCheckout: { commit in appState.checkoutCommit(commit) },
                        onCreateBranch: { commit in
                            appState.newBranchStartPoint = commit.hash
                            appState.isNewBranchSheetOpen = true
                        },
                        onCherryPick: { commit in appState.cherryPick(commit: commit) },
                        onRevert: { commit in appState.revert(commit: commit) }
                    )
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
    @State private var dummySelection: Set<Int> = []

    var body: some View {
        if let detail = appState.selectedCommitDetail {
            VStack(spacing: 0) {
                // Commit Header Card (minimalist, flat)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 10) {
                        Text(detail.summary.subject)
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundColor(VeinTheme.textPrimary)
                            .textSelection(.enabled)

                        Spacer()

                        Button {
                            appState.copyToClipboard(detail.summary.hash, label: "Copied \(detail.summary.shortHash)")
                        } label: {
                            HStack(spacing: 4) {
                                Text(detail.summary.shortHash)
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 9.5))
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
                        .help("Copy full SHA")
                    }

                    if !detail.body.isEmpty {
                        Text(detail.body)
                            .font(.system(size: 12))
                            .foregroundColor(VeinTheme.textSecondary)
                            .lineLimit(4)
                            .textSelection(.enabled)
                    }

                    HStack(spacing: 10) {
                        Text(detail.summary.authorName)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(VeinTheme.textPrimary)

                        Text(detail.summary.relativeDate)
                            .font(.system(size: 11.5))
                            .foregroundColor(VeinTheme.textMuted)

                        Spacer()

                        Text("\(detail.files.count) file\(detail.files.count == 1 ? "" : "s")")
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundColor(VeinTheme.textSecondary)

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
                                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                            .foregroundColor(VeinTheme.statusColor(for: file.kind))

                                        Text(file.fileName)
                                            .font(.system(size: 11.4, weight: active ? .semibold : .regular))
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
                        DiffPlaceholderView(icon: "doc.zipper", title: "Binary file", subtitle: diff.path)
                    } else if diff.isTooLarge {
                        DiffPlaceholderView(icon: "doc.text.magnifyingglass", title: "Diff omitted for speed", subtitle: "Exceeds 8,000 lines")
                    } else if diff.hunks.isEmpty {
                        DiffPlaceholderView(icon: "doc", title: "No textual diff", subtitle: diff.path)
                    } else {
                        NativeDiffView(
                            diff: diff,
                            mode: appState.diffDisplayMode,
                            isInteractive: false,
                            selectedLineIDs: $dummySelection
                        )
                    }
                } else {
                    DiffPlaceholderView(icon: "doc.plaintext", title: "Select a file", subtitle: "Inspect changes in this commit")
                }
            }
        } else {
            DiffPlaceholderView(
                icon: "point.topleft.down.curvedto.point.bottomright.up",
                title: "Select a commit",
                subtitle: "Right-click any commit to branch, cherry-pick, or revert"
            )
        }
    }
}
