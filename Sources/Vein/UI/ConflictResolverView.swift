import SwiftUI

/// 仓库处于合并 / 变基 / 拣选 / 还原中时显示的顶部极简状态条。
struct RepoOperationBanner: View {
    @EnvironmentObject var appState: AppState

    private var conflictCount: Int {
        appState.status.unstaged.filter { $0.kind == .unmerged }.count
    }

    var body: some View {
        if let badge = appState.status.repoState.badgeText {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(conflictCount > 0 ? VeinTheme.delText : VeinTheme.addText)
                        .frame(width: 6.5, height: 6.5)

                    Text("正在\(badge)")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(VeinTheme.textPrimary)

                    Spacer()

                    if conflictCount > 0 {
                        Text("\(conflictCount) 个冲突")
                            .font(.system(size: 10.2, weight: .semibold).monospacedDigit())
                            .foregroundColor(VeinTheme.delText)
                    } else {
                        Text("冲突已清空")
                            .font(.system(size: 10.2, weight: .medium))
                            .foregroundColor(VeinTheme.addText)
                    }
                }

                HStack(spacing: 6) {
                    Button {
                        appState.continueRepoOperation()
                    } label: {
                        Text("继续")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(conflictCount == 0 ? .white : VeinTheme.textMuted)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(conflictCount == 0 ? VeinTheme.accent : VeinTheme.elevated)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(conflictCount > 0)
                    .help(conflictCount > 0 ? "请先解决全部冲突并暂存文件" : "继续当前 Git 操作")

                    Button {
                        appState.requestAbortRepoOperation()
                    } label: {
                        Text("中止")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(VeinTheme.delText)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(VeinTheme.delText.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(VeinTheme.delText.opacity(0.28), lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .help("中止并恢复到操作前的状态")
                }
            }
            .padding(10)
            .background(VeinTheme.elevated)
            .overlay(
                Rectangle()
                    .fill(VeinTheme.hairline)
                    .frame(height: 1),
                alignment: .bottom
            )
        }
    }
}

/// 冲突文件块级解决视图：清晰对比当前更改 (Ours) 与传入更改 (Theirs)，支持逐块或整文件一键解决。
struct ConflictResolverView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.veinFontScale) private var fontScale
    let file: FileChange
    let document: ConflictDocument

    var body: some View {
        VStack(spacing: 0) {
            // 顶部快捷操作栏
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: document.hasConflicts ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundColor(document.hasConflicts ? VeinTheme.delText : VeinTheme.addText)
                    Text(document.hasConflicts ? "剩余 \(document.conflicts.count) 处冲突" : "所有冲突标记已清除")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(VeinTheme.textPrimary)
                }

                Spacer()

                if appState.canUndoConflictResolution {
                    Button {
                        appState.undoConflictResolution()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.uturn.backward")
                                .font(.system(size: 10, weight: .semibold))
                            Text("撤销上一步")
                                .font(.system(size: 10.8, weight: .medium))
                        }
                        .foregroundColor(VeinTheme.textPrimary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(VeinTheme.elevated)
                        .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                .stroke(VeinTheme.hairline, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .help("撤销上一步冲突解决操作")
                }

                if document.hasConflicts {
                    actionPill("全部采用当前", color: VeinTheme.addText) {
                        appState.resolveAllConflictsInCurrentFile(choice: .ours)
                    }
                    actionPill("全部采用传入", color: VeinTheme.accent) {
                        appState.resolveAllConflictsInCurrentFile(choice: .theirs)
                    }
                    actionPill("全部保留双方", color: VeinTheme.textSecondary) {
                        appState.resolveAllConflictsInCurrentFile(choice: .both)
                    }
                } else {
                    Button {
                        appState.stageFile(file)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .bold))
                            Text("标记已解决并暂存")
                                .font(.system(size: 11.2, weight: .semibold))
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4.5)
                        .background(VeinTheme.addText)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    appState.openFileInDefaultApp(relativePath: file.path)
                } label: {
                    Image(systemName: "arrow.up.forward.app")
                        .font(.system(size: 11))
                        .foregroundColor(VeinTheme.textSecondary)
                        .frame(width: 24, height: 24)
                        .background(VeinTheme.elevated)
                        .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                .stroke(VeinTheme.hairline, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .help("在外部默认编辑器中打开此文件")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(VeinTheme.sidebar.opacity(0.65))

            Rectangle().fill(VeinTheme.hairline).frame(height: 1)

            if document.hasConflicts {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(Array(document.segments.enumerated()), id: \.offset) { idx, segment in
                            switch segment {
                            case .normal(let lines):
                                normalContextBlock(lines: lines)
                            case .conflict(let block):
                                ConflictBlockCard(block: block) { choice in
                                    appState.resolveConflictBlock(block.id, choice: choice)
                                }
                            }
                        }
                    }
                    .padding(14)
                }
            } else {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "checkmark.seal")
                        .font(.system(size: 28, weight: .ultraLight))
                        .foregroundColor(VeinTheme.addText)
                    Text("冲突标记已全部解决")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(VeinTheme.textPrimary)
                    Text("点击下方按钮将 \(file.fileName) 标记为已解决并加入暂存区")
                        .font(.system(size: 11.8))
                        .foregroundColor(VeinTheme.textSecondary)

                    HStack(spacing: 8) {
                        Button {
                            appState.stageFile(file)
                        } label: {
                            Text("标记已解决并暂存")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(VeinTheme.addText)
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        Button {
                            appState.resolveConflictUsingGitSide(path: file.path, useOurs: true)
                        } label: {
                            Text("直接用当前版本覆盖")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundColor(VeinTheme.textSecondary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .background(VeinTheme.elevated)
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(VeinTheme.canvas)
    }

    @ViewBuilder
    private func normalContextBlock(lines: [String]) -> some View {
        let preview: [String] = {
            if lines.count <= 8 { return lines }
            return Array(lines.prefix(3)) + ["  ⋯ 省略 \(lines.count - 6) 行未冲突上下文 ⋯"] + Array(lines.suffix(3))
        }()
        VStack(alignment: .leading, spacing: 1) {
            ForEach(Array(preview.enumerated()), id: \.offset) { _, line in
                Text(line.isEmpty ? " " : line)
                    .font(.system(size: 11.5 * fontScale, design: .monospaced))
                    .foregroundColor(VeinTheme.textMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(VeinTheme.sidebar.opacity(0.45))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private func actionPill(_ title: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.8, weight: .medium))
                .foregroundColor(color)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(color.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                        .stroke(color.opacity(0.28), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }
}

private struct ConflictBlockCard: View {
    @Environment(\.veinFontScale) private var fontScale
    let block: ConflictBlock
    let onResolve: (ConflictResolutionChoice) -> Void
    @State private var showBaseSection = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 冲突块头部与三个一键决策按钮
            HStack(spacing: 8) {
                Text("冲突 #\(block.id + 1)")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(VeinTheme.delText)
                Text("第 \(block.startLine) 行起")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundColor(VeinTheme.textMuted)

                if let baseLines = block.baseLines {
                    Button {
                        withAnimation(.easeOut(duration: 0.14)) {
                            showBaseSection.toggle()
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: showBaseSection ? "chevron.down" : "chevron.right")
                                .font(.system(size: 8.5, weight: .semibold))
                            Text("共同祖先 (\(baseLines.count) 行)")
                                .font(.system(size: 10, weight: .medium))
                        }
                        .foregroundColor(VeinTheme.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(VeinTheme.canvas.opacity(0.7))
                        .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help("展开或收起 diff3 共同祖先版本 (Base)")
                }

                Spacer()

                resolveButton("采用当前", tint: VeinTheme.addText) { onResolve(.ours) }
                resolveButton("采用传入", tint: VeinTheme.accent) { onResolve(.theirs) }
                resolveButton("保留双方", tint: VeinTheme.modText) { onResolve(.both) }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(VeinTheme.elevated)

            Rectangle().fill(VeinTheme.hairline).frame(height: 1)

            // 当前更改 (Ours)
            codeSection(
                label: "当前更改 · \(block.oursLabel)",
                lines: block.oursLines,
                accent: VeinTheme.addText,
                bg: Color(nsColor: VeinTheme.nsAddBg)
            )

            // 可折叠 diff3 共同祖先 (Base)
            if showBaseSection, let baseLines = block.baseLines {
                Rectangle().fill(VeinTheme.hairline).frame(height: 1)
                codeSection(
                    label: "共同祖先 · Base",
                    lines: baseLines,
                    accent: VeinTheme.textSecondary,
                    bg: VeinTheme.sidebar.opacity(0.6)
                )
            }

            Rectangle().fill(VeinTheme.hairline).frame(height: 1)

            // 传入更改 (Theirs)
            codeSection(
                label: "传入更改 · \(block.theirsLabel)",
                lines: block.theirsLines,
                accent: VeinTheme.accent,
                bg: VeinTheme.accent.opacity(0.09)
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                .stroke(VeinTheme.hairline, lineWidth: 1)
        )
    }

    private func codeSection(label: String, lines: [String], accent: Color, bg: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundColor(accent)
                .padding(.horizontal, 10)
                .padding(.top, 6)

            if lines.isEmpty {
                Text("（空内容 / 删除）")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(VeinTheme.textMuted)
                    .italic()
                    .padding(.horizontal, 10)
                    .padding(.bottom, 7)
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        Text(line.isEmpty ? " " : line)
                            .font(.system(size: 11.8 * fontScale, design: .monospaced))
                            .foregroundColor(VeinTheme.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 7)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(bg)
    }

    private func resolveButton(_ title: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.6, weight: .semibold))
                .foregroundColor(tint)
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(tint.opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// 二进制冲突或修改/删除类冲突的专用解决视图（当无法解析为文本冲突标记时自动兜底）。
struct NonTextConflictResolverView: View {
    @EnvironmentObject var appState: AppState
    let file: FileChange

    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 30, weight: .ultraLight))
                .foregroundColor(VeinTheme.delText)
            Text("二进制或修改/删除冲突")
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundColor(VeinTheme.textPrimary)
            Text("\(file.path) 无法按文本冲突标记逐块合并，请选择保留哪一侧版本或删除此文件：")
                .font(.system(size: 11.8))
                .foregroundColor(VeinTheme.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)

            HStack(spacing: 10) {
                Button {
                    appState.resolveConflictUsingGitSide(path: file.path, useOurs: true)
                } label: {
                    Text("采用当前版本 (Ours)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(VeinTheme.addText)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    appState.resolveConflictUsingGitSide(path: file.path, useOurs: false)
                } label: {
                    Text("采用传入版本 (Theirs)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(VeinTheme.accent)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    appState.removeConflictedFile(path: file.path)
                } label: {
                    Text("删除此文件并暂存")
                        .font(.system(size: 11.8, weight: .medium))
                        .foregroundColor(VeinTheme.delText)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(VeinTheme.delText.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(VeinTheme.delText.opacity(0.28), lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
            }

            Button {
                appState.openFileInDefaultApp(relativePath: file.path)
            } label: {
                Label("在外部应用中打开", systemImage: "arrow.up.forward.app")
                    .font(.system(size: 11.2, weight: .medium))
                    .foregroundColor(VeinTheme.textSecondary)
            }
            .buttonStyle(.plain)
            Spacer()
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(VeinTheme.canvas)
    }
}
