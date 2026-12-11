import SwiftUI

// MARK: - Repository Switcher Popover

struct RepoSwitcherPopover: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("仓库列表")
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(0.5)
                    .foregroundColor(VeinTheme.textMuted)
                Spacer()
                Button {
                    appState.isRepoPopoverOpen = false
                    appState.openRepositoryDialog()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 10, weight: .semibold))
                        Text("打开…")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundColor(VeinTheme.accent)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Rectangle().fill(VeinTheme.hairline).frame(height: 1)

            ScrollView {
                VStack(spacing: 2) {
                    if appState.recentRepos.isEmpty {
                        Text("暂无最近打开的仓库")
                            .font(.system(size: 12))
                            .foregroundColor(VeinTheme.textMuted)
                            .padding(16)
                    } else {
                        ForEach(appState.recentRepos) { repo in
                            let isCurrent = appState.currentRepo?.path == repo.path
                            Button {
                                appState.isRepoPopoverOpen = false
                                appState.openRepository(at: repo.url)
                            } label: {
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(isCurrent ? VeinTheme.accent : Color.clear)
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
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(isCurrent ? VeinTheme.selectedRow : Color.clear)
                                .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(6)
            }
            .frame(maxHeight: 260)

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
    }

    private var filteredBranches: [BranchInfo] {
        let q = filter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return appState.branches }
        return appState.branches.filter { $0.name.lowercased().contains(q) }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top segmented + New Branch button
            HStack(spacing: 8) {
                HStack(spacing: 2) {
                    ForEach(SectionTab.allCases, id: \.self) { tab in
                        let active = section == tab
                        Button {
                            section = tab
                        } label: {
                            HStack(spacing: 4) {
                                Text(tab.rawValue)
                                    .font(.system(size: 11.2, weight: active ? .semibold : .medium))
                                if tab == .stashes && !appState.stashes.isEmpty {
                                    Text("\(appState.stashes.count)")
                                        .font(.system(size: 9.8, weight: .semibold).monospacedDigit())
                                        .foregroundColor(VeinTheme.accent)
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
                } else {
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
                }
            }
            .padding(10)

            if section == .branches {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundColor(VeinTheme.textMuted)
                    TextField("搜索分支…", text: $filter)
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
                .frame(maxHeight: 280)
            } else {
                if appState.stashes.isEmpty {
                    VStack(spacing: 6) {
                        Text("暂无贮藏")
                            .font(.system(size: 12.2, weight: .medium))
                            .foregroundColor(VeinTheme.textSecondary)
                        Text("按 ⌥⌘S 可临时贮藏当前改动")
                            .font(.system(size: 11))
                            .foregroundColor(VeinTheme.textMuted)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 36)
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
                                    Button("弹出") { appState.popStash(stash) }
                                        .buttonStyle(.plain)
                                        .font(.system(size: 10.8, weight: .medium))
                                        .foregroundColor(VeinTheme.accent)
                                    Button("删除") { appState.dropStash(stash) }
                                        .buttonStyle(.plain)
                                        .font(.system(size: 10.8, weight: .medium))
                                        .foregroundColor(VeinTheme.delText)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(VeinTheme.elevated.opacity(0.6))
                                .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                            }
                        }
                        .padding(6)
                    }
                    .frame(maxHeight: 260)
                }
            }
        }
        .frame(width: 320)
        .background(VeinTheme.sidebar)
    }
}

private struct BranchRowItem: View {
    @EnvironmentObject var appState: AppState
    let branch: BranchInfo
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: branch.isCurrent ? "checkmark" : (branch.isRemote ? "cloud" : "arrow.triangle.branch"))
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(branch.isCurrent ? VeinTheme.accent : VeinTheme.textMuted)
                .frame(width: 14)

            Text(branch.name)
                .font(.system(size: 12, weight: branch.isCurrent ? .semibold : .regular, design: .monospaced))
                .foregroundColor(branch.isCurrent ? VeinTheme.textPrimary : VeinTheme.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer()

            if !branch.isCurrent && isHovered {
                HStack(spacing: 4) {
                    Button("合并") {
                        appState.mergeBranch(branch)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.2, weight: .medium))
                    .foregroundColor(VeinTheme.textSecondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(VeinTheme.elevated)
                    .clipShape(RoundedRectangle(cornerRadius: 4))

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
                Text(branch.commitHash)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(VeinTheme.textMuted)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 30)
        .background(branch.isCurrent ? VeinTheme.selectedRow : (isHovered ? VeinTheme.hover : Color.clear))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture {
            if !branch.isCurrent {
                appState.checkoutBranch(branch)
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

// MARK: - AI 提交说明设置弹窗（OpenAI 兼容接口 + 内置 DeepSeek 预设）

struct AISettingsSheet: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var aiCommit: AICommitService

    @State private var baseURL: String = ""
    @State private var model: String = ""
    @State private var apiKey: String = ""
    @FocusState private var focusedField: Field?

    enum Field { case baseURL, model, apiKey }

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
                    Text("AI 提交说明设置")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundColor(VeinTheme.textPrimary)
                }

                Spacer()

                Button {
                    baseURL = AIConfig.defaultBaseURL
                    model = AIConfig.defaultModel
                } label: {
                    Text("填入 DeepSeek 默认")
                        .font(.system(size: 10.8, weight: .medium))
                        .foregroundColor(VeinTheme.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(VeinTheme.accent.opacity(0.13))
                        .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            Text("兼容任意 OpenAI 格式接口（如 DeepSeek、OpenAI、通义、本地 Ollama）。API Key 仅安全保存在本机 macOS 钥匙串。")
                .font(.system(size: 11.2))
                .foregroundColor(VeinTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 10) {
                fieldBlock(title: "API 地址") {
                    TextField("https://api.deepseek.com/v1", text: $baseURL)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.2, design: .monospaced))
                        .foregroundColor(VeinTheme.textPrimary)
                        .focused($focusedField, equals: .baseURL)
                }

                fieldBlock(title: "模型名称") {
                    TextField("deepseek-chat", text: $model)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.2, design: .monospaced))
                        .foregroundColor(VeinTheme.textPrimary)
                        .focused($focusedField, equals: .model)
                }

                fieldBlock(title: "API Key") {
                    SecureField("sk-…（本机 Ollama 可留空）", text: $apiKey)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.2, design: .monospaced))
                        .foregroundColor(VeinTheme.textPrimary)
                        .focused($focusedField, equals: .apiKey)
                        .onSubmit { saveAndClose() }
                }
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
                    appState.isAISettingsSheetOpen = false
                }
                .keyboardShortcut(.escape, modifiers: [])

                Button(appState.generateAIAfterSettingsSave ? "保存并生成" : "保存") {
                    saveAndClose()
                }
                .keyboardShortcut(.return, modifiers: [])
                .disabled(!canSave)
            }
            .padding(.top, 2)
        }
        .padding(18)
        .frame(width: 400)
        .background(VeinTheme.sidebar)
        .onAppear {
            baseURL = aiCommit.config.baseURL
            model = aiCommit.config.model
            apiKey = aiCommit.config.apiKey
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
        appState.generateAIAfterSettingsSave = false
        aiCommit.saveConfig(baseURL: baseURL, model: model, apiKey: apiKey)
        appState.isAISettingsSheetOpen = false
        if shouldGenerate && aiCommit.config.isConfigured {
            appState.generateAICommitMessage()
        } else {
            appState.showToast("已保存 AI 接口配置")
        }
    }
}
