import SwiftUI
import AppKit

// MARK: - 新建 Worktree 弹窗

struct NewWorktreeSheet: View {
    @EnvironmentObject var appState: AppState

    @State private var mode: WorktreeCreationContext.InitialMode = .newBranch
    @State private var newBranchName: String = ""
    @State private var baseRef: String = ""
    @State private var selectedExistingBranchID: String = ""
    @State private var detachedRef: String = ""
    @State private var parentFolder: String = ""
    @State private var folderName: String = ""
    @State private var userEditedFolderName: Bool = false
    @State private var openInNewTab: Bool = true
    @FocusState private var isBranchFieldFocused: Bool

    private var mainRepoURL: URL? {
        appState.mainWorktree?.url ?? appState.currentRepo?.url
    }

    private var dotWorktreesDirPath: String? {
        mainRepoURL?.appendingPathComponent(".worktrees", isDirectory: true).path
    }

    private var siblingDirPath: String? {
        mainRepoURL?.deletingLastPathComponent().path
    }

    private var checkedOutLocalBranchNames: Set<String> {
        Set(appState.worktrees.compactMap { wt -> String? in
            guard !wt.isBare else { return nil }
            if wt.isPrunable && !wt.isLocked { return nil }
            return wt.branchName
        })
    }

    private var availableExistingBranches: [BranchInfo] {
        appState.branches.filter { branch in
            if branch.isRemote { return true }
            return !checkedOutLocalBranchNames.contains(branch.name)
        }
    }

    private var baseRefOptions: [String] {
        var opts: [String] = []
        if let pre = appState.newWorktreeContext?.preselectedStartPoint, !pre.isEmpty {
            opts.append(pre)
        }
        for branch in appState.branches {
            if !opts.contains(branch.name) {
                opts.append(branch.name)
            }
        }
        if opts.isEmpty && !appState.status.branchName.isEmpty {
            opts.append(appState.status.branchName)
        }
        return opts
    }

    private var destinationURL: URL? {
        let dir = folderName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !parentFolder.isEmpty, !dir.isEmpty else { return nil }
        return URL(fileURLWithPath: parentFolder, isDirectory: true).appendingPathComponent(dir)
    }

    private var destinationAlreadyExists: Bool {
        guard let dest = destinationURL else { return false }
        return FileManager.default.fileExists(atPath: dest.path)
    }

    private var canSubmit: Bool {
        guard !appState.isWorktreeBusy, destinationURL != nil, !destinationAlreadyExists else { return false }
        switch mode {
        case .newBranch:
            return !newBranchName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .existingBranch:
            return availableExistingBranches.contains(where: { $0.id == selectedExistingBranchID })
        case .detached:
            return !detachedRef.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerSection
            modePickerSection
            modeFieldsSection
            destinationSection
            optionsSection
            footerSection
        }
        .padding(18)
        .frame(width: 450)
        .background(VeinTheme.sidebar)
        .onAppear { initializeForm() }
        .onChange(of: mode) { _, _ in syncSuggestedFolderNameIfNeeded() }
        .onChange(of: newBranchName) { _, _ in syncSuggestedFolderNameIfNeeded() }
        .onChange(of: selectedExistingBranchID) { _, _ in syncSuggestedFolderNameIfNeeded() }
        .onChange(of: detachedRef) { _, _ in syncSuggestedFolderNameIfNeeded() }
    }

    private var headerSection: some View {
        HStack(spacing: 7) {
            Image(systemName: "square.on.square")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundColor(VeinTheme.accent)
            Text("新建 Worktree")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(VeinTheme.textPrimary)
        }
    }

    private var modePickerSection: some View {
        Picker("", selection: $mode) {
            ForEach(WorktreeCreationContext.InitialMode.allCases) { item in
                Text(item.label).tag(item)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .disabled(appState.isWorktreeBusy)
    }

    @ViewBuilder
    private var modeFieldsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch mode {
            case .newBranch:
                VStack(alignment: .leading, spacing: 4) {
                    Text("新分支名称")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(VeinTheme.textSecondary)
                    TextField("例如 feature/worktree-support", text: $newBranchName)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.4, design: .monospaced))
                        .foregroundColor(VeinTheme.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7.5)
                        .background(VeinTheme.canvas)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(VeinTheme.hairline, lineWidth: 1))
                        .focused($isBranchFieldFocused)
                        .onSubmit { submit() }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("基于起点（分支或提交）")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(VeinTheme.textSecondary)
                    Picker("", selection: $baseRef) {
                        ForEach(baseRefOptions, id: \.self) { ref in
                            Text(ref).tag(ref)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                }

            case .existingBranch:
                VStack(alignment: .leading, spacing: 4) {
                    Text("选择未检出的本地或远程分支")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(VeinTheme.textSecondary)
                    if availableExistingBranches.isEmpty {
                        Text("所有本地分支均已在 Worktree 中检出，可切换为「新建分支」模式。")
                            .font(.system(size: 11.2))
                            .foregroundColor(VeinTheme.modText)
                            .padding(.vertical, 4)
                    } else {
                        Picker("", selection: $selectedExistingBranchID) {
                            ForEach(availableExistingBranches) { branch in
                                Text(branch.isRemote ? "\(branch.name)（远程，将自动创建本地跟踪分支）" : branch.name)
                                    .tag(branch.id)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                    }
                }

            case .detached:
                VStack(alignment: .leading, spacing: 4) {
                    Text("提交哈希、标签或分支引用")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(VeinTheme.textSecondary)
                    TextField("HEAD 或提交哈希", text: $detachedRef)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.4, design: .monospaced))
                        .foregroundColor(VeinTheme.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7.5)
                        .background(VeinTheme.canvas)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(VeinTheme.hairline, lineWidth: 1))
                        .onSubmit { submit() }
                }
            }
        }
        .disabled(appState.isWorktreeBusy)
    }

    private var destinationSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("保存位置")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(VeinTheme.textSecondary)
                Spacer()
                if let dotPath = dotWorktreesDirPath {
                    locationQuickButton(title: ".worktrees/", targetPath: dotPath)
                }
                if let sibPath = siblingDirPath {
                    locationQuickButton(title: "同级目录", targetPath: sibPath)
                }
            }

            HStack(spacing: 8) {
                Text(parentFolder.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .font(.system(size: 11.4, design: .monospaced))
                    .foregroundColor(VeinTheme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.head)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(VeinTheme.canvas)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(VeinTheme.hairline, lineWidth: 1))

                Button("选择…") {
                    pickParentFolder()
                }
                .disabled(appState.isWorktreeBusy)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("目录名称")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(VeinTheme.textSecondary)
                TextField("worktree-folder-name", text: $folderName)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.2, design: .monospaced))
                    .foregroundColor(VeinTheme.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(VeinTheme.canvas)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(VeinTheme.hairline, lineWidth: 1))
                    .onChange(of: folderName) { _, newValue in
                        let suggested = currentSuggestedDirectoryName()
                        userEditedFolderName = !newValue.isEmpty && newValue != suggested
                    }
                    .onSubmit { submit() }
            }

            if let dest = destinationURL {
                Text("最终路径：\(dest.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))")
                    .font(.system(size: 10.4, design: .monospaced))
                    .foregroundColor(destinationAlreadyExists ? VeinTheme.delText : VeinTheme.textMuted)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if destinationAlreadyExists {
                Text("目标目录已存在，请修改目录名称或更换保存位置。")
                    .font(.system(size: 10.6))
                    .foregroundColor(VeinTheme.delText)
            }
        }
        .disabled(appState.isWorktreeBusy)
    }

    private var optionsSection: some View {
        Toggle("创建后在新标签页中打开", isOn: $openInNewTab)
            .toggleStyle(.checkbox)
            .controlSize(.small)
            .font(.system(size: 11.6))
            .disabled(appState.isWorktreeBusy)
    }

    private var footerSection: some View {
        HStack {
            if appState.isWorktreeBusy {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("正在创建 Worktree…")
                        .font(.system(size: 11.2))
                        .foregroundColor(VeinTheme.textSecondary)
                }
            }
            Spacer()
            Button("取消") {
                appState.isNewWorktreeSheetOpen = false
                appState.newWorktreeContext = nil
            }
            .keyboardShortcut(.escape, modifiers: [])
            .disabled(appState.isWorktreeBusy)

            Button("创建 Worktree") {
                submit()
            }
            .keyboardShortcut(.return, modifiers: [])
            .disabled(!canSubmit)
        }
    }

    private func locationQuickButton(title: String, targetPath: String) -> some View {
        let active = parentFolder == targetPath
        return Button {
            parentFolder = targetPath
        } label: {
            Text(title)
                .font(.system(size: 10, weight: active ? .semibold : .medium))
                .foregroundColor(active ? VeinTheme.accent : VeinTheme.textSecondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(active ? VeinTheme.accent.opacity(0.14) : VeinTheme.elevated)
                .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func initializeForm() {
        let ctx = appState.newWorktreeContext
        mode = ctx?.initialMode ?? .newBranch

        if let mainURL = mainRepoURL {
            parentFolder = GitRepository.defaultWorktreeBaseDirectory(for: mainURL).url.path
        } else {
            parentFolder = NSHomeDirectory()
        }

        if let preStart = ctx?.preselectedStartPoint, !preStart.isEmpty {
            baseRef = preStart
            detachedRef = preStart
        } else {
            baseRef = appState.status.branchName.isEmpty ? (baseRefOptions.first ?? "HEAD") : appState.status.branchName
            detachedRef = appState.status.headOID.isEmpty ? "HEAD" : String(appState.status.headOID.prefix(7))
        }

        if let preBranch = ctx?.preselectedBranch,
           availableExistingBranches.contains(where: { $0.id == preBranch.id }) {
            selectedExistingBranchID = preBranch.id
        } else {
            selectedExistingBranchID = availableExistingBranches.first?.id ?? ""
        }

        syncSuggestedFolderNameIfNeeded()
        if mode == .newBranch {
            isBranchFieldFocused = true
        }
    }

    private func currentSuggestedDirectoryName() -> String {
        switch mode {
        case .newBranch:
            return GitRepository.suggestedWorktreeDirectoryName(from: newBranchName)
        case .existingBranch:
            if let branch = availableExistingBranches.first(where: { $0.id == selectedExistingBranchID }) {
                return GitRepository.suggestedWorktreeDirectoryName(from: branch.name)
            }
            return ""
        case .detached:
            let trimmed = detachedRef.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "" : GitRepository.suggestedWorktreeDirectoryName(from: "detached-\(String(trimmed.prefix(8)))")
        }
    }

    private func syncSuggestedFolderNameIfNeeded() {
        guard !userEditedFolderName else { return }
        folderName = currentSuggestedDirectoryName()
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

    private func submit() {
        guard canSubmit, let dest = destinationURL else { return }
        let addMode: WorktreeAddMode
        switch mode {
        case .newBranch:
            let name = newBranchName.trimmingCharacters(in: .whitespacesAndNewlines)
            let start = baseRef.trimmingCharacters(in: .whitespacesAndNewlines)
            addMode = .newBranch(name: name, startPoint: start.isEmpty ? nil : start)
        case .existingBranch:
            guard let branch = availableExistingBranches.first(where: { $0.id == selectedExistingBranchID }) else { return }
            if branch.isRemote {
                let localName: String
                if let slash = branch.name.firstIndex(of: "/") {
                    localName = String(branch.name[branch.name.index(after: slash)...])
                } else {
                    localName = branch.name
                }
                addMode = .existingRemoteBranch(remoteBranch: branch.name, localName: localName)
            } else {
                addMode = .existingLocalBranch(name: branch.name)
            }
        case .detached:
            addMode = .detached(commitish: detachedRef.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        appState.createWorktree(destinationURL: dest, mode: addMode, openInNewTab: openInNewTab)
    }
}

// MARK: - 移动 Worktree 弹窗

struct MoveWorktreeSheet: View {
    @EnvironmentObject var appState: AppState
    let worktree: WorktreeInfo

    @State private var parentFolder: String = ""
    @State private var folderName: String = ""

    private var destinationURL: URL? {
        let name = folderName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !parentFolder.isEmpty, !name.isEmpty else { return nil }
        return URL(fileURLWithPath: parentFolder, isDirectory: true).appendingPathComponent(name)
    }

    private var isSamePath: Bool {
        guard let dest = destinationURL else { return true }
        return GitRunner.canonicalPath(for: dest) == GitRunner.canonicalPath(for: worktree.path)
    }

    private var destinationExists: Bool {
        guard let dest = destinationURL, !isSamePath else { return false }
        return FileManager.default.fileExists(atPath: dest.path)
    }

    private var canMove: Bool {
        !appState.isWorktreeBusy && destinationURL != nil && !isSamePath && !destinationExists
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 7) {
                Image(systemName: "folder.badge.gearshape")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(VeinTheme.accent)
                Text("移动 Worktree")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(VeinTheme.textPrimary)
            }

            Text("当前路径：\(worktree.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))")
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(VeinTheme.textMuted)
                .lineLimit(2)

            VStack(alignment: .leading, spacing: 5) {
                Text("目标父目录")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(VeinTheme.textSecondary)
                HStack(spacing: 8) {
                    Text(parentFolder.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        .font(.system(size: 11.4, design: .monospaced))
                        .foregroundColor(VeinTheme.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.head)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(VeinTheme.canvas)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(VeinTheme.hairline, lineWidth: 1))

                    Button("选择…") {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = true
                        panel.canChooseFiles = false
                        panel.canCreateDirectories = true
                        panel.prompt = "选择目录"
                        if panel.runModal() == .OK, let url = panel.url {
                            parentFolder = url.path
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("目标目录名称")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(VeinTheme.textSecondary)
                TextField(worktree.directoryName, text: $folderName)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.2, design: .monospaced))
                    .foregroundColor(VeinTheme.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(VeinTheme.canvas)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(VeinTheme.hairline, lineWidth: 1))
                    .onSubmit { submit() }
            }

            if destinationExists {
                Text("目标路径已存在文件或文件夹，请更换名称或目录。")
                    .font(.system(size: 10.6))
                    .foregroundColor(VeinTheme.delText)
            }

            HStack {
                if appState.isWorktreeBusy {
                    ProgressView().controlSize(.small)
                }
                Spacer()
                Button("取消") {
                    appState.worktreePendingMove = nil
                }
                .keyboardShortcut(.escape, modifiers: [])
                .disabled(appState.isWorktreeBusy)

                Button("移动") {
                    submit()
                }
                .keyboardShortcut(.return, modifiers: [])
                .disabled(!canMove)
            }
        }
        .padding(18)
        .frame(width: 420)
        .background(VeinTheme.sidebar)
        .onAppear {
            parentFolder = worktree.url.deletingLastPathComponent().path
            folderName = worktree.directoryName
        }
    }

    private func submit() {
        guard canMove, let dest = destinationURL else { return }
        appState.executeMoveWorktree(worktree, to: dest)
    }
}
